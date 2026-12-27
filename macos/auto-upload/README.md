# ECS Auto Upload for macOS

Native menu bar uploader for ECS invoices.

## Permission model

- App Sandbox is enabled.
- The app can read and write only the invoice folder selected in the system folder picker.
- A security-scoped bookmark preserves access to that folder across launches.
- Network access is limited to outbound client connections needed to upload invoices.
- The app does not request Full Disk Access, Automation, Accessibility, or Screen Recording.
- The backend service key is stored in the macOS Keychain.

## Build and test

```bash
bash macos/auto-upload/run-tests.sh
bash macos/auto-upload/build.sh
```

The built app is written to `macos/auto-upload/build/ECS Auto Upload.app`.

## Install

```bash
bash macos/auto-upload/install-native.sh
```

The installer stops and archives the legacy AppleScript/Python uploader, replaces it with the
native app, migrates the service credential into Keychain, resets the old app's Full Disk Access
grant, and starts the folder-selection flow.
