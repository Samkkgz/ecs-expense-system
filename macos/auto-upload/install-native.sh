#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT="$ROOT"
SOURCE_APP="$ROOT/macos/auto-upload/build/ECS Auto Upload.app"
DEST_APP="$HOME/Applications/ECS Auto Upload.app"
LEGACY_SUPPORT="$HOME/Library/Application Support/ECS-AutoUpload"
LEGACY_APP="$HOME/Applications/ECS Auto Upload.app"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$HOME/Library/Application Support/ECS-AutoUpload-backups/$STAMP"
OLD_BUNDLE_ID="com.ecs.auto-upload-bootstrap"

if [ ! -d "$SOURCE_APP" ]; then
    echo "请先构建原生 App：bash macos/auto-upload/build.sh" >&2
    exit 1
fi

codesign --verify --deep --strict "$SOURCE_APP"
plutil -lint "$SOURCE_APP/Contents/Info.plist" >/dev/null

umask 077
mkdir -p "$BACKUP"
chmod 700 "$HOME/Library/Application Support/ECS-AutoUpload-backups" "$BACKUP"

if [ -d "$LEGACY_SUPPORT" ]; then
    tar -czf "$BACKUP/legacy-support.tar.gz" \
        -C "$(dirname "$LEGACY_SUPPORT")" "$(basename "$LEGACY_SUPPORT")"
fi
if [ -d "$LEGACY_APP" ]; then
    ditto "$LEGACY_APP" "$BACKUP/ECS Auto Upload (legacy).app"
fi
for plist in \
    "$HOME/Library/LaunchAgents/com.ecs.auto-upload.plist" \
    "$HOME/Library/LaunchAgents/com.ecs.auto-upload-watchdog.plist"; do
    if [ -f "$plist" ]; then
        cp "$plist" "$BACKUP/"
    fi
done

if [ -x "$PROJECT/nas/scripts/control.sh" ]; then
    bash "$PROJECT/nas/scripts/control.sh" disable-auto >/dev/null 2>&1 || true
    bash "$PROJECT/nas/scripts/control.sh" stop >/dev/null 2>&1 || true
fi

for label in com.ecs.auto-upload com.ecs.auto-upload-watchdog; do
    launchctl bootout "gui/$(id -u)/$label" >/dev/null 2>&1 || true
done
for pid_file in /tmp/auto_upload_invoices.pid /tmp/ecs_auto_upload_supervisor.pid; do
    if [ -f "$pid_file" ]; then
        old_pid="$(cat "$pid_file" 2>/dev/null || true)"
        if [ -n "$old_pid" ] && kill -0 "$old_pid" >/dev/null 2>&1; then
            kill -TERM "$old_pid" >/dev/null 2>&1 || true
        fi
    fi
done
sleep 1

# Remove only stale ECS login-item records before registering the sandboxed app.
osascript <<'APPLESCRIPT' >/dev/null 2>&1 || true
tell application "System Events"
  repeat 4 times
    try
      delete (first login item whose name is "ECS Auto Upload")
    end try
  end repeat
end tell
APPLESCRIPT

SERVICE_KEY=""
LEGACY_SCRIPT="$LEGACY_SUPPORT/auto_upload_invoices.py"
if [ -f "$LEGACY_SCRIPT" ]; then
    SERVICE_KEY="$(
        /usr/bin/python3 - "$LEGACY_SCRIPT" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text(encoding="utf-8")
match = re.search(r"SERVICE_KEY\s*=\s*\((.*?)\)", source, re.S)
if not match:
    raise SystemExit(1)
parts = re.findall(r'"([^"]+)"', match.group(1))
if not parts:
    raise SystemExit(1)
print("".join(parts), end="")
PY
    )"
fi

if [ -d "$DEST_APP" ]; then
    mv "$DEST_APP" "$BACKUP/ECS Auto Upload (legacy path).app"
fi
if [ -d "$LEGACY_SUPPORT" ]; then
    mv "$LEGACY_SUPPORT" "$BACKUP/ECS-AutoUpload (legacy support)"
fi
rm -f \
    "$HOME/Library/LaunchAgents/com.ecs.auto-upload.plist" \
    "$HOME/Library/LaunchAgents/com.ecs.auto-upload-watchdog.plist"
touch /tmp/ecs_auto_upload.stop

ditto "$SOURCE_APP" "$DEST_APP"
codesign --verify --deep --strict "$DEST_APP"

# Remove the legacy AppleScript wrapper's privacy grants. The replacement is
# sandboxed and never requests Full Disk Access or Automation.
/usr/bin/tccutil reset All "$OLD_BUNDLE_ID" >/dev/null 2>&1 || true

if [ -n "$SERVICE_KEY" ]; then
    /usr/bin/security delete-generic-password \
        -a 'service-role-key' \
        -s 'com.ecsomni.auto-upload.service-key' >/dev/null 2>&1 || true
    CONTAINER_SUPPORT="$HOME/Library/Containers/com.ecsomni.auto-upload/Data/Library/Application Support/ECS Auto Upload"
    mkdir -p "$CONTAINER_SUPPORT"
    chmod 700 "$HOME/Library/Containers/com.ecsomni.auto-upload/Data/Library/Application Support" "$CONTAINER_SUPPORT"
    (
        umask 077
        printf '%s' "$SERVICE_KEY" > "$CONTAINER_SUPPORT/bootstrap-service-key"
    )
    unset SERVICE_KEY
    open "$DEST_APP" --args --initial-setup --register-login
else
    echo "未找到旧服务凭据，请在菜单栏选择“更新服务凭据…”。"
    open "$DEST_APP" --args --initial-setup --register-login
fi

echo "安装完成：$DEST_APP"
echo "旧客户端备份：$BACKUP"
echo "旧版完全磁盘访问授权已重置；新 App 仅请求所选文件夹权限。"
