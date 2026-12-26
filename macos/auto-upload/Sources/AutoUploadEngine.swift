import CryptoKit
import Foundation

final class AutoUploadEngine {
    var onStatus: ((EngineStatus) -> Void)?
    var onNotification: ((String, String) -> Void)?

    let logPath: URL

    private let queue = DispatchQueue(label: "com.ecsomni.auto-upload.engine")
    private let logger: FileLogger
    private let dataDirectory: URL
    private let databaseURL: URL
    private let hosts: [URL]
    private let credentialProvider: () -> String?
    private var timer: DispatchSourceTimer?
    private var folder: ScopedFolder?
    private var database: UploadDatabase?
    private var client: UploadClient?
    private var serviceKey: String?
    private var isPaused = false
    private var isScanning = false
    private var uploadedCount = 0
    private var lastUploadAt: Date?
    private var lastFailedRetry = Date.distantPast
    private var lastError: String?
    private let scanInterval: TimeInterval
    private let failedRetryInterval: TimeInterval

    init(
        dataDirectory: URL,
        hosts: [URL]? = nil,
        credentialProvider: @escaping () -> String?,
        scanInterval: TimeInterval = 5,
        failedRetryInterval: TimeInterval = 1800
    ) {
        self.databaseURL = dataDirectory.appendingPathComponent("uploads.sqlite3")
        self.dataDirectory = dataDirectory
        self.hosts = hosts ?? UploadClient.configuredHosts()
        self.credentialProvider = credentialProvider
        self.scanInterval = scanInterval
        self.failedRetryInterval = failedRetryInterval
        self.logger = FileLogger(directory: dataDirectory)
        self.logPath = logger.path
        self.serviceKey = credentialProvider()
    }

    func start(folderURL: URL) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopTimer()
            self.folder = ScopedFolder(folderURL)
            self.lastError = nil
            self.logger.write("开始监听：\(folderURL.path)")
            do {
                self.database = try UploadDatabase(path: self.databaseURL)
            } catch {
                self.lastError = error.localizedDescription
                self.logger.write("数据库打开失败：\(error.localizedDescription)")
            }
            self.scheduleTimer()
            self.scanOnQueue(manual: false)
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopTimer()
            self.folder = nil
            self.database = nil
            self.publish(
                phase: .needsFolder,
                summary: "未选择发票文件夹",
                detail: "从菜单栏选择需要监听的目录"
            )
        }
    }

    func reloadCredential() {
        queue.async { [weak self] in
            guard let self else { return }
            self.serviceKey = self.credentialProvider()
            self.client = nil
            if self.serviceKey?.isEmpty == false {
                self.logger.write("已从钥匙串载入服务凭据")
                self.scanOnQueue(manual: true)
            } else {
                self.publish(
                    phase: .needsCredential,
                    summary: "未配置服务凭据",
                    detail: "从菜单栏更新 ECS 服务凭据"
                )
            }
        }
    }

    func setPaused(_ paused: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.isPaused = paused
            self.logger.write(paused ? "自动上传已暂停" : "自动上传已继续")
            if paused {
                self.publish(phase: .paused, summary: "自动上传已暂停", detail: self.folder?.url.path ?? "")
            } else {
                self.scanOnQueue(manual: true)
            }
        }
    }

    func scanNow() {
        queue.async { [weak self] in
            guard let self else { return }
            guard !self.isPaused else {
                self.publish(phase: .paused, summary: "自动上传已暂停", detail: self.folder?.url.path ?? "")
                return
            }
            self.scanOnQueue(manual: true)
        }
    }

    private func scheduleTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + scanInterval,
            repeating: scanInterval,
            leeway: .milliseconds(500)
        )
        timer.setEventHandler { [weak self] in
            guard let self, !self.isPaused else { return }
            self.scanOnQueue(manual: false)
        }
        self.timer = timer
        timer.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func scanOnQueue(manual: Bool) {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        guard let folder else {
            publish(
                phase: .needsFolder,
                summary: "未选择发票文件夹",
                detail: "从菜单栏选择需要监听的目录"
            )
            return
        }
        guard let serviceKey, !serviceKey.isEmpty else {
            publish(
                phase: .needsCredential,
                summary: "未配置服务凭据",
                detail: "从菜单栏更新 ECS 服务凭据"
            )
            return
        }
        guard let database else {
            publish(phase: .error, summary: "去重数据库不可用", detail: lastError ?? "")
            return
        }

        if client == nil {
            client = UploadClient(serviceKey: serviceKey, hosts: hosts)
        }
        guard let client else { return }
        guard client.checkConnectivity() != nil else {
            lastError = "NAS 的全部上传地址均不可达"
            logger.write("扫描暂停：NAS 的全部上传地址均不可达")
            publish(phase: .error, summary: "NAS 暂不可达", detail: "将继续自动重试")
            return
        }

        lastError = nil
        publish(
            phase: .scanning,
            summary: manual ? "正在扫描发票目录…" : "正在监听发票目录",
            detail: folder.url.path
        )

        do {
            let pending = try InvoiceFiles.collectPendingFiles(in: folder.url)
            if manual || !pending.isEmpty {
                logger.write("扫描完成：待上传 \(pending.count) 个文件")
            }
            for file in pending {
                guard !isPaused else { break }
                process(file, root: folder.url, database: database, client: client)
            }
            if Date().timeIntervalSince(lastFailedRetry) >= failedRetryInterval {
                lastFailedRetry = Date()
                retryFailed(in: folder.url, database: database, client: client)
            }
            publish(
                phase: .idle,
                summary: pending.isEmpty ? "正在监听，暂无待上传发票" : "本轮扫描完成",
                detail: folder.url.path
            )
        } catch {
            lastError = error.localizedDescription
            logger.write("扫描失败：\(error.localizedDescription)")
            publish(phase: .error, summary: "发票目录读取失败", detail: error.localizedDescription)
        }
    }

    private func retryFailed(in root: URL, database: UploadDatabase, client: UploadClient) {
        guard let failedFiles = try? InvoiceFiles.collectFailedFiles(in: root), !failedFiles.isEmpty else {
            return
        }
        logger.write("开始重试 _failed：\(failedFiles.count) 个文件")
        for file in failedFiles {
            guard !isPaused else { return }
            process(file, root: root, database: database, client: client)
        }
    }

    private func process(
        _ file: URL,
        root: URL,
        database: UploadDatabase,
        client: UploadClient
    ) {
        let relativePath = InvoiceFiles.relativePath(of: file, under: root)
        do {
            let values = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            guard let fileSize = values.fileSize else { return }
            let size = Int64(fileSize)
            let modifiedAt = values.contentModificationDate?.timeIntervalSince1970 ?? 0
            if let record = try database.record(for: relativePath),
               record.size == size,
               abs(record.modifiedAt - modifiedAt) < 0.001 {
                if client.hasDuplicate(filename: file.lastPathComponent, fileSize: size) {
                    try database.upsert(record)
                    archive(file, root: root)
                    logger.write("跳过并归档：\(relativePath)")
                    return
                }
            }

            publish(phase: .uploading, summary: "等待文件写入完成", detail: relativePath)
            guard waitUntilStable(file) else {
                logger.write("文件未稳定，稍后重试：\(relativePath)")
                return
            }
            let hash = try sha256(file)

            if try database.record(forHash: hash) != nil,
               client.hasDuplicate(filename: file.lastPathComponent, fileSize: size) {
                try database.upsert(
                    UploadRecord(path: relativePath, hash: hash, size: size, modifiedAt: modifiedAt)
                )
                archive(file, root: root)
                logger.write("哈希与 NAS 均命中，归档：\(relativePath)")
                return
            }

            if client.hasDuplicate(filename: file.lastPathComponent, fileSize: size) {
                try database.upsert(
                    UploadRecord(path: relativePath, hash: hash, size: size, modifiedAt: modifiedAt)
                )
                archive(file, root: root)
                logger.write("NAS 已有记录，归档：\(relativePath)")
                return
            }

            publish(phase: .uploading, summary: "正在上传发票", detail: relativePath)
            do {
                try client.uploadInvoice(
                    fileURL: file,
                    originalFilename: file.lastPathComponent,
                    fileSize: size
                )
                let record = UploadRecord(
                    path: relativePath,
                    hash: hash,
                    size: size,
                    modifiedAt: modifiedAt
                )
                try database.upsert(record)
                archive(file, root: root)
                uploadedCount += 1
                lastUploadAt = Date()
                logger.write("上传成功：\(relativePath)")
                publish(phase: .idle, summary: "上传成功", detail: relativePath)
            } catch {
                try? database.upsert(
                    UploadRecord(path: relativePath, hash: hash, size: size, modifiedAt: modifiedAt)
                )
                move(file, root: root, to: "_failed")
                logger.write("上传失败：\(relativePath) → \(error.localizedDescription)")
                lastError = error.localizedDescription
                publish(phase: .error, summary: "上传失败，已移入 _failed", detail: relativePath)
            }
        } catch {
            lastError = error.localizedDescription
            logger.write("处理文件失败：\(relativePath) → \(error.localizedDescription)")
        }
    }

    private func waitUntilStable(_ file: URL) -> Bool {
        var previousSize: Int64 = -1
        var stableChecks = 0
        for _ in 0..<30 {
            guard !isPaused else { return false }
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 }
                .map(Int64.init) ?? -1
            if size > 0, size == previousSize {
                stableChecks += 1
                if stableChecks >= 3 {
                    return true
                }
            } else {
                stableChecks = 0
            }
            previousSize = size
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    private func sha256(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if data.isEmpty {
                break
            }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func archive(_ file: URL, root: URL) {
        if move(file, root: root, to: "_imported") == nil {
            logger.write("归档失败，文件保留在原位置：\(file.path)")
        }
    }

    @discardableResult
    private func move(_ file: URL, root: URL, to archiveDirectory: String) -> URL? {
        let relativePath = InvoiceFiles.relativePath(of: file, under: root)
        let destination = root
            .appendingPathComponent(archiveDirectory, isDirectory: true)
            .appendingPathComponent(relativePath)
        do {
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                let base = destination.deletingPathExtension()
                let ext = destination.pathExtension
                let suffix = Int(Date().timeIntervalSince1970 * 1000)
                let unique = ext.isEmpty
                    ? URL(fileURLWithPath: "\(base.path)-\(suffix)")
                    : URL(fileURLWithPath: "\(base.path)-\(suffix).\(ext)")
                try FileManager.default.moveItem(at: file, to: unique)
                return unique
            }
            try FileManager.default.moveItem(at: file, to: destination)
            return destination
        } catch {
            logger.write("移动文件失败：\(relativePath) → \(error.localizedDescription)")
            return nil
        }
    }

    private func publish(phase: EnginePhase, summary: String, detail: String) {
        let status = EngineStatus(
            phase: phase,
            summary: summary,
            detail: detail,
            uploadedCount: uploadedCount,
            lastUploadAt: lastUploadAt
        )
        writeStatus(status)
        DispatchQueue.main.async { [weak self] in
            self?.onStatus?(status)
        }
    }

    private func writeStatus(_ status: EngineStatus) {
        let phase: String
        switch status.phase {
        case .needsFolder: phase = "needsFolder"
        case .needsCredential: phase = "needsCredential"
        case .idle: phase = "idle"
        case .scanning: phase = "scanning"
        case .uploading: phase = "uploading"
        case .paused: phase = "paused"
        case .error: phase = "error"
        }
        let formatter = ISO8601DateFormatter()
        var payload: [String: Any] = [
            "phase": phase,
            "summary": status.summary,
            "detail": status.detail,
            "uploadedCount": status.uploadedCount,
            "updatedAt": formatter.string(from: Date()),
            "version": "4.21.0",
        ]
        if let lastUploadAt = status.lastUploadAt {
            payload["lastUploadAt"] = formatter.string(from: lastUploadAt)
        }
        guard let data = try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys]
        ) else {
            return
        }
        try? FileManager.default.createDirectory(
            at: dataDirectory,
            withIntermediateDirectories: true
        )
        try? data.write(to: dataDirectory.appendingPathComponent("status.json"), options: .atomic)
    }
}
