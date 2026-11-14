#!/bin/zsh
# 由已获完全磁盘访问权限的 ECS Auto Upload.app 托管运行。

set -u

LOG_FILE="/tmp/ecs_auto_upload_supervisor.log"
SUPERVISOR_PID_FILE="/tmp/ecs_auto_upload_supervisor.pid"
LOCK_DIR="/tmp/ecs_auto_upload_supervisor.lock"
STOP_FILE="/tmp/ecs_auto_upload.stop"
UPLOADER_PID_FILE="/tmp/auto_upload_invoices.pid"
HEARTBEAT_FILE="/tmp/auto_upload_invoices.heartbeat"
SCAN_HEARTBEAT_FILE="/tmp/auto_upload_invoices.scan"
INSTALL_DIR="$HOME/Library/Application Support/ECS-AutoUpload"
UPLOAD_INSTALLED="$INSTALL_DIR/auto_upload_invoices.py"
UPLOAD_DB="$INSTALL_DIR/_upload_log.db"
PYTHON_BIN="/Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python"
STALE_SECONDS="${ECS_UPLOAD_STALE_SECONDS:-300}"
SCAN_STALE_SECONDS="${ECS_UPLOAD_SCAN_STALE_SECONDS:-600}"
STARTUP_GRACE_SECONDS="${ECS_UPLOAD_STARTUP_GRACE_SECONDS:-120}"

log() {
    printf '%s [supervisor] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" >> "$LOG_FILE"
}

file_age() {
    local path="$1"
    local mtime
    mtime=$(stat -f %m "$path" 2>/dev/null) || {
        echo 999999
        return
    }
    echo $(( $(date +%s) - mtime ))
}

if [ -f "$STOP_FILE" ]; then
    log "检测到停止标记，退出"
    exit 0
fi

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    existing_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    if [ -n "$existing_pid" ] && kill -0 "$existing_pid" 2>/dev/null; then
        log "监管进程已运行 (PID: $existing_pid)，本次启动退出"
        exit 0
    fi
    rm -rf "$LOCK_DIR"
    mkdir "$LOCK_DIR" || exit 1
fi

echo $$ > "$SUPERVISOR_PID_FILE"
echo $$ > "$LOCK_DIR/pid"
child_pid=""

cleanup() {
    if [ -n "$child_pid" ] && kill -0 "$child_pid" 2>/dev/null; then
        kill -TERM "$child_pid" 2>/dev/null || true
        sleep 1
        kill -KILL "$child_pid" 2>/dev/null || true
    fi
    rm -f "$SUPERVISOR_PID_FILE"
    rm -rf "$LOCK_DIR"
}

trap cleanup EXIT INT TERM
log "监管启动 (PID: $$)"

while true; do
    if [ -f "$STOP_FILE" ]; then
        log "收到停止标记，退出监管"
        break
    fi

    ECS_UPLOAD_DB_PATH="$UPLOAD_DB" "$PYTHON_BIN" "$UPLOAD_INSTALLED" &
    child_pid=$!
    child_started=$(date +%s)
    log "上传进程启动 (PID: $child_pid)"

    while kill -0 "$child_pid" 2>/dev/null; do
        sleep 15
        if [ -f "$STOP_FILE" ]; then
            log "收到停止标记，终止上传进程"
            kill -TERM "$child_pid" 2>/dev/null || true
            break
        fi

        now=$(date +%s)
        pid_age=$(( now - child_started ))
        if [ "$pid_age" -lt "$STARTUP_GRACE_SECONDS" ]; then
            continue
        fi

        heartbeat_age=$(file_age "$HEARTBEAT_FILE")
        scan_age=$(file_age "$SCAN_HEARTBEAT_FILE")
        if [ "$heartbeat_age" -gt "$STALE_SECONDS" ] \
            || [ "$scan_age" -gt "$SCAN_STALE_SECONDS" ]; then
            log "检测到上传进程假死 (心跳: ${heartbeat_age}s, 扫描: ${scan_age}s)，执行重启"
            kill -TERM "$child_pid" 2>/dev/null || true
            for _ in {1..10}; do
                kill -0 "$child_pid" 2>/dev/null || break
                sleep 1
            done
            kill -KILL "$child_pid" 2>/dev/null || true
            break
        fi
    done

    wait "$child_pid" 2>/dev/null
    exit_code=$?
    child_pid=""
    log "上传进程退出 (exit $exit_code)"

    [ -f "$STOP_FILE" ] && break
    sleep 30
done

log "监管退出"
