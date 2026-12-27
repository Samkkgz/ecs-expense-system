import Foundation

enum UploadFailure: LocalizedError {
    case credential(String)
    case database(String)
    case filesystem(String)
    case network(String)
    case invalidResponse(String)
    case noInvoiceFolder

    var errorDescription: String? {
        switch self {
        case .credential(let message),
             .database(let message),
             .filesystem(let message),
             .network(let message),
             .invalidResponse(let message):
            return message
        case .noInvoiceFolder:
            return "尚未选择发票文件夹"
        }
    }
}

enum EnginePhase: Equatable {
    case needsFolder
    case needsCredential
    case idle
    case scanning
    case uploading
    case paused
    case error
}

struct EngineStatus: Equatable {
    let phase: EnginePhase
    let summary: String
    let detail: String
    let uploadedCount: Int
    let lastUploadAt: Date?
}

final class FileLogger {
    let path: URL
    private let queue = DispatchQueue(label: "com.ecsomni.auto-upload.log")
    private let formatter: DateFormatter

    init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        path = directory.appendingPathComponent("auto-upload.log")
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if !FileManager.default.fileExists(atPath: path.path) {
            FileManager.default.createFile(atPath: path.path, contents: nil)
        }
    }

    func write(_ message: String) {
        queue.sync {
            let line = "\(formatter.string(from: Date())) \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            do {
                let handle = try FileHandle(forWritingTo: path)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                // A failed log write must never stop invoice processing.
            }
        }
    }
}

enum InvoiceFiles {
    static let supportedExtensions: Set<String> = [
        "pdf", "png", "jpg", "jpeg", "bmp",
    ]

    static func isSupported(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), !name.hasPrefix("~$") else {
            return false
        }
        return supportedExtensions.contains(url.pathExtension.lowercased())
    }

    static func isExcludedDirectory(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return name.hasPrefix(".") || name.hasPrefix("_")
    }

    static func collectPendingFiles(in root: URL) throws -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
        var result: [URL] = []
        var enumerationError: Error?

        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles],
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else {
            throw UploadFailure.filesystem("无法读取发票目录：\(root.path)")
        }

        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            if values.isDirectory == true {
                if isExcludedDirectory(url) {
                    enumerator.skipDescendants()
                }
                continue
            }
            if values.isRegularFile == true, isSupported(url) {
                result.append(url)
            }
        }
        if let enumerationError {
            throw enumerationError
        }
        return result.sorted { $0.path < $1.path }
    }

    static func collectFailedFiles(in root: URL) throws -> [URL] {
        let failed = root.appendingPathComponent("_failed", isDirectory: true)
        guard FileManager.default.fileExists(atPath: failed.path) else {
            return []
        }
        return try collectPendingFiles(in: failed)
    }

    static func relativePath(of file: URL, under root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let filePath = file.standardizedFileURL.path
        guard filePath.hasPrefix(rootPath) else {
            return file.lastPathComponent
        }
        return String(filePath.dropFirst(rootPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
