#!/bin/bash
# 安装一个后台运行的 macOS 登录项 App，由它在每次登录时加载 ECS 服务。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_DIR="$HOME/Library/Application Support/ECS-AutoUpload"
SUPERVISOR_SCRIPT="$INSTALL_DIR/supervise-auto-upload.sh"
APP_PATH="$HOME/Applications/ECS Auto Upload.app"
LOGIN_ITEM_NAME="ECS Auto Upload"

if [ -f "$APP_PATH/Contents/Info.plist" ] && \
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Contents/Info.plist" 2>/dev/null | \
        grep -qx 'com.ecsomni.auto-upload'; then
    echo "拒绝安装旧版权限模型：当前为原生沙盒 App，请在菜单栏管理登录启动。" >&2
    exit 1
fi

if [ "${1:-}" = "--remove" ]; then
    cat > /tmp/ecs-remove-login-item.applescript << 'APPLESCRIPT'
on run argv
    set appPath to item 1 of argv
    tell application "System Events"
        repeat with loginItemRef in login items
            try
                if path of loginItemRef is appPath then
                    delete loginItemRef
                    exit repeat
                end if
            end try
        end repeat
    end tell
end run
APPLESCRIPT
    osascript /tmp/ecs-remove-login-item.applescript "$APP_PATH"
    rm -f /tmp/ecs-remove-login-item.applescript
    rm -rf "$APP_PATH" "$INSTALL_DIR/supervise-auto-upload.sh"
    echo "✅ 登录项已移除: $APP_PATH"
    exit 0
fi

mkdir -p "$INSTALL_DIR" "$HOME/Applications"
cp "$SCRIPT_DIR/supervise-auto-upload.sh" "$SUPERVISOR_SCRIPT"
chmod 755 "$SUPERVISOR_SCRIPT"

TMP_DIR="$(mktemp -d /private/tmp/ecs-login-item.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/main.applescript" << APPLESCRIPT
on run
    do shell script quoted form of "/bin/zsh" & " " & quoted form of "$SUPERVISOR_SCRIPT"
end run
APPLESCRIPT

if [ -d "$APP_PATH" ]; then
    mv "$APP_PATH" "$TMP_DIR/previous-app.app"
fi

osacompile -o "$APP_PATH" "$TMP_DIR/main.applescript"
plutil -replace CFBundleIdentifier -string "com.ecs.auto-upload-bootstrap" "$APP_PATH/Contents/Info.plist"
plutil -replace CFBundleName -string "$LOGIN_ITEM_NAME" "$APP_PATH/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "$LOGIN_ITEM_NAME" "$APP_PATH/Contents/Info.plist"
plutil -replace LSUIElement -bool true "$APP_PATH/Contents/Info.plist"
codesign --force --deep --sign - "$APP_PATH" >/dev/null

cat > "$TMP_DIR/add-login-item.applescript" << 'APPLESCRIPT'
on run argv
    set appPath to item 1 of argv
    set itemName to item 2 of argv
    tell application "System Events"
        set existingItem to missing value
        repeat with loginItemRef in login items
            try
                if path of loginItemRef is appPath then
                    set existingItem to loginItemRef
                    exit repeat
                end if
            end try
        end repeat
        if existingItem is missing value then
            make login item at end with properties {name:itemName, path:appPath, hidden:true}
        end if
    end tell
end run
APPLESCRIPT

osascript "$TMP_DIR/add-login-item.applescript" "$APP_PATH" "$LOGIN_ITEM_NAME"
echo "✅ 登录项已安装: $APP_PATH"
