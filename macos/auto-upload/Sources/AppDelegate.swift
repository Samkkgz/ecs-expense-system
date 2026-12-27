import AppKit
import Darwin
import ServiceManagement
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var instanceLockDescriptor: Int32 = -1
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var statusLine: NSMenuItem!
    private var detailLine: NSMenuItem!
    private var pauseItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var openFolderItem: NSMenuItem!
    private var scanItem: NSMenuItem!
    private var engine: AutoUploadEngine!
    private var folderURL: URL?
    private var status = EngineStatus(
        phase: .needsFolder,
        summary: "未选择发票文件夹",
        detail: "",
        uploadedCount: 0,
        lastUploadAt: nil
    )
    private var isPaused = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        guard acquireSingleInstanceLock() else {
            NSApp.terminate(nil)
            return
        }
        let arguments = ProcessInfo.processInfo.arguments
        let initialSetup = arguments.contains("--initial-setup")
            || ProcessInfo.processInfo.environment["ECS_AUTO_UPLOAD_INITIAL_SETUP"] == "1"
        importBootstrapCredential()
        setupMenu()
        setupEngine()
        requestNotificationPermission()
        restoreFolder()
        configureLoginFromLaunch()

        if initialSetup, folderURL == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.chooseFolder()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "arrow.up.circle",
                accessibilityDescription: "ECS Auto Upload"
            )
            button.toolTip = "ECS Auto Upload"
        }

        menu = NSMenu()
        menu.delegate = self

        statusLine = NSMenuItem(title: "未选择发票文件夹", action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        detailLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        detailLine.isEnabled = false
        menu.addItem(detailLine)
        menu.addItem(.separator())

        let choose = NSMenuItem(
            title: "选择发票文件夹…",
            action: #selector(chooseFolder),
            keyEquivalent: ""
        )
        choose.target = self
        menu.addItem(choose)

        scanItem = NSMenuItem(
            title: "立即扫描",
            action: #selector(scanNow),
            keyEquivalent: "r"
        )
        scanItem.target = self
        menu.addItem(scanItem)

        pauseItem = NSMenuItem(
            title: "暂停自动上传",
            action: #selector(togglePause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)
        menu.addItem(.separator())

        openFolderItem = NSMenuItem(
            title: "打开发票文件夹",
            action: #selector(openFolder),
            keyEquivalent: ""
        )
        openFolderItem.target = self
        openFolderItem.isEnabled = false
        menu.addItem(openFolderItem)

        let openLog = NSMenuItem(
            title: "打开运行日志",
            action: #selector(openLog),
            keyEquivalent: ""
        )
        openLog.target = self
        menu.addItem(openLog)

        loginItem = NSMenuItem(
            title: "登录时自动启动",
            action: #selector(toggleLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        menu.addItem(loginItem)

        let credential = NSMenuItem(
            title: "更新服务凭据…",
            action: #selector(updateCredential),
            keyEquivalent: ""
        )
        credential.target = self
        menu.addItem(credential)
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "退出 ECS Auto Upload",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
        updateMenu()
    }

    private func setupEngine() {
        let support = applicationSupportDirectory()
        engine = AutoUploadEngine(
            dataDirectory: support,
            credentialProvider: KeychainStore.loadServiceKey
        )
        engine.onStatus = { [weak self] status in
            self?.status = status
            self?.isPaused = status.phase == .paused
            self?.updateMenu()
        }
        engine.onNotification = { [weak self] title, body in
            self?.sendNotification(title: title, body: body)
        }
    }

    private func restoreFolder() {
        do {
            guard let resolved = try BookmarkStore.resolve() else {
                return
            }
            folderURL = resolved.url
            engine.start(folderURL: resolved.url)
            status = EngineStatus(
                phase: .scanning,
                summary: "正在恢复监听",
                detail: resolved.url.path,
                uploadedCount: 0,
                lastUploadAt: nil
            )
            updateMenu()
        } catch {
            folderURL = nil
            status = EngineStatus(
                phase: .error,
                summary: "发票文件夹授权已失效",
                detail: "请从菜单重新选择目录",
                uploadedCount: 0,
                lastUploadAt: nil
            )
            updateMenu()
        }
    }

    @objc private func chooseFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "选择 ECS 发票文件夹"
        panel.message = "ECS Auto Upload 只会访问你在这里选择并授权的文件夹。"
        panel.prompt = "选择此文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = false
        if let folderURL {
            panel.directoryURL = folderURL
        } else {
            panel.directoryURL = URL(
                fileURLWithPath: NSHomeDirectory()
            ).appendingPathComponent("Library/CloudStorage/SynologyDrive-ECSOmni/Finance/Expenses/ECS  Expenses")
        }
        guard panel.runModal() == .OK, let selected = panel.url else {
            return
        }
        do {
            try BookmarkStore.save(selected)
            folderURL = selected
            engine.start(folderURL: selected)
            status = EngineStatus(
                phase: .scanning,
                summary: "正在扫描已授权目录",
                detail: selected.path,
                uploadedCount: 0,
                lastUploadAt: status.lastUploadAt
            )
            updateMenu()
        } catch {
            presentError(title: "无法保存文件夹授权", message: error.localizedDescription)
        }
    }

    @objc private func scanNow() {
        engine.scanNow()
    }

    @objc private func togglePause() {
        isPaused.toggle()
        engine.setPaused(isPaused)
        updateMenu()
    }

    @objc private func openFolder() {
        guard let folderURL else { return }
        NSWorkspace.shared.open(folderURL)
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(engine.logPath)
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            presentError(title: "无法修改登录启动设置", message: error.localizedDescription)
        }
        updateMenu()
    }

    @objc private func updateCredential() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "更新 ECS 服务凭据"
        alert.informativeText = "凭据只保存在这台 Mac 的钥匙串中，不会写入项目文件。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 440, height: 24))
        field.placeholderString = "Supabase service_role key"
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else {
            return
        }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            presentError(title: "凭据为空", message: "没有保存任何修改。")
            return
        }
        do {
            try KeychainStore.saveServiceKey(value)
            engine.reloadCredential()
        } catch {
            presentError(title: "无法保存凭据", message: error.localizedDescription)
        }
    }

    @objc private func quit() {
        engine.stop()
        NSApp.terminate(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateMenu()
    }

    private func updateMenu() {
        guard statusLine != nil else { return }
        statusLine.title = status.summary
        let detail = status.detail.count > 72
            ? "…" + String(status.detail.suffix(71))
            : status.detail
        detailLine.title = detail
        detailLine.isHidden = detail.isEmpty
        pauseItem.title = isPaused ? "继续自动上传" : "暂停自动上传"
        pauseItem.isEnabled = folderURL != nil
        scanItem.isEnabled = folderURL != nil && !isPaused
        openFolderItem.isEnabled = folderURL != nil
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let symbol: String
        switch status.phase {
        case .needsFolder, .needsCredential:
            symbol = "exclamationmark.circle"
        case .idle:
            symbol = "arrow.up.circle"
        case .scanning, .uploading:
            symbol = "arrow.up.circle.fill"
        case .paused:
            symbol = "pause.circle"
        case .error:
            symbol = "exclamationmark.triangle.fill"
        }
        statusItem.button?.image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: "ECS Auto Upload：\(status.summary)"
        )
        statusItem.button?.appearsDisabled = status.phase == .paused
        statusItem.button?.toolTip = "ECS Auto Upload\n\(status.summary)\n\(status.detail)"
    }

    private func importBootstrapCredential() {
        let environmentValue = ProcessInfo.processInfo.environment["ECS_BOOTSTRAP_SERVICE_KEY"]
        let bootstrapFile = applicationSupportDirectory()
            .appendingPathComponent("bootstrap-service-key")
        let fileValue = try? String(contentsOf: bootstrapFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = [environmentValue, fileValue]
            .compactMap({ $0 })
            .first(where: { !$0.isEmpty })
        else {
            return
        }
        do {
            try KeychainStore.saveServiceKey(value)
            unsetenv("ECS_BOOTSTRAP_SERVICE_KEY")
            if FileManager.default.fileExists(atPath: bootstrapFile.path) {
                try Data().write(to: bootstrapFile, options: .atomic)
                try FileManager.default.removeItem(at: bootstrapFile)
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.presentError(title: "无法导入服务凭据", message: error.localizedDescription)
            }
        }
    }

    private func configureLoginFromLaunch() {
        let registerRequested = ProcessInfo.processInfo.arguments.contains("--register-login")
            || ProcessInfo.processInfo.environment["ECS_AUTO_UPLOAD_REGISTER_LOGIN"] == "1"
        let unregisterRequested = ProcessInfo.processInfo.arguments.contains("--unregister-login")
        guard registerRequested || unregisterRequested else {
            return
        }
        unsetenv("ECS_AUTO_UPLOAD_REGISTER_LOGIN")
        unsetenv("ECS_AUTO_UPLOAD_INITIAL_SETUP")
        do {
            if registerRequested, SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            } else if unregisterRequested, SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            presentError(title: "无法修改登录启动设置", message: error.localizedDescription)
        }
        updateMenu()
    }

    private func applicationSupportDirectory() -> URL {
        FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!.appendingPathComponent("ECS Auto Upload", isDirectory: true)
    }

    private func acquireSingleInstanceLock() -> Bool {
        let directory = applicationSupportDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lockURL = directory.appendingPathComponent("app.lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0, flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if descriptor >= 0 {
                close(descriptor)
            }
            return false
        }
        instanceLockDescriptor = descriptor
        return true
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func presentError(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}
