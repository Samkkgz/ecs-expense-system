#!/bin/bash
# ============================================
# ECS 发票自动上传 — 开关控制脚本
# 用法: bash control.sh {start|stop|status|restart|log}
# ============================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN_SCRIPT="${SCRIPT_DIR}/auto_upload_invoices.py"
PID_FILE="/tmp/auto_upload_invoices.pid"
LOG_FILE="/tmp/auto_upload_invoices.log"
SCAN_HEARTBEAT_FILE="/tmp/auto_upload_invoices.scan"
WATCHDOG_LOG="/tmp/auto_upload_watchdog.log"
SUPERVISOR_LOG="/tmp/ecs_auto_upload_supervisor.log"
SUPERVISOR_PID_FILE="/tmp/ecs_auto_upload_supervisor.pid"
SUPERVISOR_LOCK_DIR="/tmp/ecs_auto_upload_supervisor.lock"
STOP_FILE="/tmp/ecs_auto_upload.stop"
LAUNCH_DOMAIN="gui/$(id -u)"
UPLOAD_LABEL="com.ecs.auto-upload"
WATCHDOG_LABEL="com.ecs.auto-upload-watchdog"
INSTALL_DIR="$HOME/Library/Application Support/ECS-AutoUpload"
UPLOAD_INSTALLED="$INSTALL_DIR/auto_upload_invoices.py"
UPLOAD_DB="$INSTALL_DIR/_upload_log.db"
WATCHDOG_INSTALLED="$INSTALL_DIR/watchdog.py"
LOGIN_ITEM_APP="$HOME/Applications/ECS Auto Upload.app"
PYTHON_BIN="/Library/Developer/CommandLineTools/Library/Frameworks/Python3.framework/Versions/3.9/Resources/Python.app/Contents/MacOS/Python"
NATIVE_APP_LOG="$HOME/Library/Containers/com.ecsomni.auto-upload/Data/Library/Application Support/ECS Auto Upload/auto-upload.log"

# 颜色
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

check_pid() {
    if [ -f "$PID_FILE" ]; then
        local pid=$(cat "$PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            echo "$pid"
            return 0
        fi
        rm -f "$PID_FILE"
    fi
    return 1
}

check_supervisor() {
    if [ -f "$SUPERVISOR_PID_FILE" ]; then
        local pid=$(cat "$SUPERVISOR_PID_FILE")
        if kill -0 "$pid" 2>/dev/null; then
            echo "$pid"
            return 0
        fi
        rm -f "$SUPERVISOR_PID_FILE"
    fi
    return 1
}

is_native_app() {
    [ -f "$LOGIN_ITEM_APP/Contents/Info.plist" ] && \
        /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' \
            "$LOGIN_ITEM_APP/Contents/Info.plist" 2>/dev/null | grep -qx 'com.ecsomni.auto-upload'
}

case "${1:-status}" in
    start)
        if is_native_app; then
            open -gj "$LOGIN_ITEM_APP"
            echo -e "${GREEN}✅ 已启动原生菜单栏 App${NC}"
            exit 0
        fi
        if check_pid >/dev/null && check_supervisor >/dev/null; then
            echo -e "${YELLOW}⚠ 已在运行中 (上传 PID: $(cat "$PID_FILE"), 监管 PID: $(cat "$SUPERVISOR_PID_FILE"))${NC}"
            exit 0
        fi
        if [ ! -d "$LOGIN_ITEM_APP" ]; then
            echo -e "${RED}❌ 登录启动器未安装，请先执行: bash $0 enable-auto${NC}"
            exit 1
        fi
        rm -f "$STOP_FILE"
        rm -rf "$SUPERVISOR_LOCK_DIR"
        echo -e "${GREEN}▶ 通过 ECS Auto Upload.app 启动自动上传...${NC}"
        open -gj "$LOGIN_ITEM_APP"
        for _ in {1..60}; do
            if check_pid >/dev/null && check_supervisor >/dev/null; then
                break
            fi
            sleep 0.5
        done
        if check_pid >/dev/null; then
            echo -e "${GREEN}✅ 已启动 (上传 PID: $(cat "$PID_FILE"), 监管 PID: $(cat "$SUPERVISOR_PID_FILE" 2>/dev/null || echo '?'))${NC}"
        else
            echo -e "${RED}❌ 启动失败，请检查: tail -30 $SUPERVISOR_LOG${NC}"
            exit 1
        fi
        ;;
    stop)
        if is_native_app; then
            pkill -TERM -x ECSAutoUpload 2>/dev/null || true
            echo -e "${GREEN}✅ 已退出原生菜单栏 App${NC}"
            exit 0
        fi
        touch "$STOP_FILE"
        _supervisor_pid=$(cat "$SUPERVISOR_PID_FILE" 2>/dev/null)
        if [ -n "$_supervisor_pid" ] && kill -0 "$_supervisor_pid" 2>/dev/null; then
            echo -e "${YELLOW}⏹ 停止监管进程 (PID: $_supervisor_pid)...${NC}"
            kill -TERM "$_supervisor_pid" 2>/dev/null
            for _ in {1..20}; do
                kill -0 "$_supervisor_pid" 2>/dev/null || break
                sleep 0.25
            done
            kill -KILL "$_supervisor_pid" 2>/dev/null || true
        fi
        _pid=$(cat "$PID_FILE" 2>/dev/null)
        if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
            echo -e "${YELLOW}⏹ 停止 ECS 发票自动上传 (PID: $_pid)...${NC}"
            kill "$_pid" 2>/dev/null
            sleep 1
            if kill -0 "$_pid" 2>/dev/null; then
                kill -9 "$_pid" 2>/dev/null
            fi
            rm -f "$PID_FILE"
            echo -e "${GREEN}✅ 已停止${NC}"
        else
            rm -f "$PID_FILE"
        fi
        rm -f "$SUPERVISOR_PID_FILE"
        rm -rf "$SUPERVISOR_LOCK_DIR"
        echo -e "${GREEN}✅ 已停止${NC}"
        ;;
    status)
        if is_native_app; then
            if pgrep -x ECSAutoUpload >/dev/null; then
                echo -e "${GREEN}✅ 原生菜单栏 App 运行中 (PID: $(pgrep -x ECSAutoUpload | head -1))${NC}"
            else
                echo -e "${YELLOW}⚠ 原生菜单栏 App 未运行${NC}"
            fi
            echo "   权限模式: 用户选择的发票文件夹 + App Sandbox（不需要完全磁盘访问）"
            echo "   日志: $NATIVE_APP_LOG"
            echo "   控制: 点击菜单栏 ECS Auto Upload 图标"
            exit 0
        fi
        _supervisor_pid=$(cat "$SUPERVISOR_PID_FILE" 2>/dev/null)
        _pid=$(cat "$PID_FILE" 2>/dev/null)
        if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
            echo -e "${GREEN}✅ 运行中 (PID: $_pid)${NC}"
            echo "   日志: $LOG_FILE"
            echo "   停止: bash $0 stop"
        else
            echo -e "${YELLOW}⚠ 未运行${NC}"
            echo "   启动: bash $0 start"
        fi
        if [ -n "$_supervisor_pid" ] && kill -0 "$_supervisor_pid" 2>/dev/null; then
            echo "   监管进程: 运行中 (PID: $_supervisor_pid)"
        else
            echo -e "${RED}   监管进程: 未运行${NC}"
        fi
        if [ -d "$LOGIN_ITEM_APP" ]; then
            echo "   登录启动器: 已安装"
        else
            echo -e "${RED}   登录启动器: 未安装（执行 auto-on 修复）${NC}"
        fi
        if [ -f "$SCAN_HEARTBEAT_FILE" ]; then
            _scan_ts=$(stat -f %m "$SCAN_HEARTBEAT_FILE" 2>/dev/null || echo 0)
            _scan_age=$(( $(date +%s) - _scan_ts ))
            if [ "$_scan_age" -gt 600 ]; then
                echo -e "${RED}⚠ 扫描心跳: ${_scan_age}s 未更新（>600s，异常）${NC}"
            else
                echo -e "${GREEN}   扫描心跳: ${_scan_age}s 前更新${NC}"
            fi
        else
            echo -e "${RED}⚠ 扫描心跳: 文件不存在${NC}"
        fi
        _last_scan_error=$(awk '/ECS 发票自动上传监听/{buf=""} {buf=buf $0 "\n"} END{printf "%s", buf}' "$LOG_FILE" 2>/dev/null | grep '目录扫描失败' | tail -1)
        if [ -n "$_last_scan_error" ]; then
            echo -e "${YELLOW}   本次启动以来扫描错误: $_last_scan_error${NC}"
        fi
        echo "   监管日志: tail -20 $SUPERVISOR_LOG"
        ;;
    restart)
        bash "$0" stop
        sleep 1
        bash "$0" start
        ;;
    watchdog)
        python3 "$SCRIPT_DIR/watchdog.py"
        ;;
    log)
        if is_native_app; then
            if [ -f "$NATIVE_APP_LOG" ]; then
                tail -f "$NATIVE_APP_LOG"
            else
                echo -e "${YELLOW}⚠ 原生 App 日志尚不存在${NC}"
            fi
            exit 0
        fi
        if [ -f "$LOG_FILE" ]; then
            tail -f "$LOG_FILE"
        else
            echo -e "${YELLOW}⚠ 日志文件不存在${NC}"
        fi
        ;;
    enable-auto)
        if is_native_app; then
            open -gj "$LOGIN_ITEM_APP"
            echo -e "${GREEN}原生 App 已管理登录启动：${NC}打开菜单栏图标，确认勾选“登录时自动启动”。"
            exit 0
        fi
        PLIST_DST="$HOME/Library/LaunchAgents/com.ecs.auto-upload.plist"
        WATCHDOG_PLIST_DST="$HOME/Library/LaunchAgents/com.ecs.auto-upload-watchdog.plist"
        mkdir -p "$HOME/Library/LaunchAgents" "$INSTALL_DIR"
        # 看门狗必须放在 Synology Drive 同步目录之外，否则同步锁会导致
        # launchd 无法读取脚本（历史故障：Operation not permitted）。
        cp "$MAIN_SCRIPT" "$UPLOAD_INSTALLED"
        chmod 755 "$UPLOAD_INSTALLED"
        if [ ! -f "$UPLOAD_DB" ]; then
            cp "$SCRIPT_DIR/_upload_log.db" "$UPLOAD_DB"
        fi
        cp "$SCRIPT_DIR/watchdog.py" "$WATCHDOG_INSTALLED"
        chmod 755 "$WATCHDOG_INSTALLED"
        rm -f "$INSTALL_DIR/run-upload.sh" "$INSTALL_DIR/run-watchdog.sh" "$INSTALL_DIR/bootstrap-auto-upload.sh"
        touch "$STOP_FILE"
        _supervisor_pid=$(cat "$SUPERVISOR_PID_FILE" 2>/dev/null)
        if [ -n "$_supervisor_pid" ] && kill -0 "$_supervisor_pid" 2>/dev/null; then
            kill -TERM "$_supervisor_pid" 2>/dev/null
            sleep 2
        fi
        launchctl bootout "${LAUNCH_DOMAIN}/${UPLOAD_LABEL}" 2>/dev/null || true
        launchctl bootout "${LAUNCH_DOMAIN}/${WATCHDOG_LABEL}" 2>/dev/null || true
        rm -f "$PLIST_DST" "$WATCHDOG_PLIST_DST" "$SUPERVISOR_PID_FILE"
        rm -rf "$SUPERVISOR_LOCK_DIR"
        bash "$SCRIPT_DIR/install-login-item.sh" || exit 1
        rm -f "$STOP_FILE"
        open -gj "$LOGIN_ITEM_APP"
        for _ in {1..60}; do
            if check_pid >/dev/null && check_supervisor >/dev/null; then
                break
            fi
            sleep 0.5
        done
        if check_pid >/dev/null && check_supervisor >/dev/null; then
            echo -e "${GREEN}✅ 已设置登录时自启动（App 监管 + 上传进程均运行）${NC}"
            echo "   取消: bash $0 disable-auto"
        else
            echo -e "${RED}❌ 登录启动器加载校验失败${NC}"
            tail -30 "$SUPERVISOR_LOG" 2>/dev/null || true
            exit 1
        fi
        ;;
    disable-auto)
        if is_native_app; then
            echo -e "${YELLOW}请在菜单栏 ECS Auto Upload 菜单中取消勾选“登录时自动启动”。${NC}"
            exit 1
        fi
        bash "$0" stop
        PLIST_DST="$HOME/Library/LaunchAgents/com.ecs.auto-upload.plist"
        WATCHDOG_PLIST_DST="$HOME/Library/LaunchAgents/com.ecs.auto-upload-watchdog.plist"
        launchctl bootout "${LAUNCH_DOMAIN}/${UPLOAD_LABEL}" 2>/dev/null || true
        launchctl bootout "${LAUNCH_DOMAIN}/${WATCHDOG_LABEL}" 2>/dev/null || true
        rm -f "$PLIST_DST" "$WATCHDOG_PLIST_DST"
        bash "$SCRIPT_DIR/install-login-item.sh" --remove || exit 1
        rm -f "$STOP_FILE"
        echo -e "${GREEN}✅ 已取消登录时自启动（含监管进程）${NC}"
        ;;
    *)
        echo "ECS 发票自动上传 — 控制脚本"
        echo ""
        echo "用法: bash $0 {command}"
        echo ""
        echo "命令:"
        echo "  start         启动（后台运行）"
        echo "  stop          停止"
        echo "  status        查看运行状态"
        echo "  restart       重启"
        echo "  watchdog      手动执行一次看门狗检查"
        echo "  log           实时查看日志 (Ctrl+C 退出)"
        echo "  enable-auto   设置 Mac 登录时自启动"
        echo "  disable-auto  取消登录时自启动"
        ;;
esac
