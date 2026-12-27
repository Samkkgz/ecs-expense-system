import Foundation

enum TestFailure: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message): return message
        }
    }
}

func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw TestFailure.failed(message)
    }
}

func jsonState(port: Int) throws -> [String: Any] {
    let url = URL(string: "http://127.0.0.1:\(port)/__state")!
    let data = try Data(contentsOf: url)
    return try JSONSerialization.jsonObject(with: data) as! [String: Any]
}

@main
struct TestRunner {
    static func main() throws {
        let fileManager = FileManager.default
        let sandbox = fileManager.temporaryDirectory
            .appendingPathComponent("ecs-auto-upload-tests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: sandbox) }

        let databaseURL = sandbox.appendingPathComponent("test.sqlite3")
        let database = try UploadDatabase(path: databaseURL)
        let record = UploadRecord(
            path: "Nov/invoice.pdf",
            hash: "abc123",
            size: 1234,
            modifiedAt: 100.5
        )
        try database.upsert(record)
        let byPath = try database.record(for: "Nov/invoice.pdf")
        let byHash = try database.record(forHash: "abc123")
        try require(byPath?.hash == "abc123", "数据库按路径读取失败")
        try require(byHash?.path == "Nov/invoice.pdf", "数据库按哈希读取失败")
        try require(InvoiceFiles.isSupported(URL(fileURLWithPath: "a.PDF")), "PDF 扩展名识别失败")
        try require(!InvoiceFiles.isSupported(URL(fileURLWithPath: "~$invoice.pdf")), "Office 临时文件未过滤")
        try require(
            InvoiceFiles.relativePath(
                of: URL(fileURLWithPath: "/tmp/root/Nov/a.pdf"),
                under: URL(fileURLWithPath: "/tmp/root")
            ) == "Nov/a.pdf",
            "相对路径计算失败"
        )

        let port = Int.random(in: 28000...38000)
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = [
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .appendingPathComponent("mock_server.py").path,
            String(port),
        ]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try server.run()
        defer {
            if server.isRunning {
                server.terminate()
                server.waitUntilExit()
            }
        }

        let health = URL(string: "http://127.0.0.1:\(port)/rest/v1/")!
        var ready = false
        for _ in 0..<40 {
            if (try? Data(contentsOf: health)) != nil {
                ready = true
                break
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        try require(ready, "本地模拟服务未启动")

        let client = UploadClient(
            serviceKey: "test-service-key",
            hosts: [URL(string: "http://127.0.0.1:\(port)")!]
        )
        try require(client.checkConnectivity() != nil, "上传客户端连接探测失败")
        try require(
            client.hasDuplicate(
                filename: "26117000001150356644_demo.pdf",
                fileSize: 10
            ),
            "20 位发票号查重失败"
        )

        let root = sandbox.appendingPathComponent("invoice-root", isDirectory: true)
        let month = root.appendingPathComponent("Nov 2026", isDirectory: true)
        try fileManager.createDirectory(at: month, withIntermediateDirectories: true)
        try fileManager.createDirectory(
            at: root.appendingPathComponent("_imported", isDirectory: true),
            withIntermediateDirectories: true
        )
        let invoice = month.appendingPathComponent("native-test.pdf")
        try Data("%PDF-native-test".utf8).write(to: invoice)
        try Data("ignored".utf8).write(to: month.appendingPathComponent("notes.txt"))
        try Data("ignored".utf8).write(
            to: root.appendingPathComponent("_imported/already.pdf")
        )

        let engineData = sandbox.appendingPathComponent("engine-data", isDirectory: true)
        let engine = AutoUploadEngine(
            dataDirectory: engineData,
            hosts: [URL(string: "http://127.0.0.1:\(port)")!],
            credentialProvider: { "test-service-key" },
            scanInterval: 0.2,
            failedRetryInterval: 0.2
        )
        engine.start(folderURL: root)

        let archived = root.appendingPathComponent("_imported/Nov 2026/native-test.pdf")
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, !fileManager.fileExists(atPath: archived.path) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        engine.stop()
        try require(fileManager.fileExists(atPath: archived.path), "原生引擎未归档已上传发票")
        try require(!fileManager.fileExists(atPath: invoice.path), "待上传原件仍留在原目录")
        try require(
            fileManager.fileExists(atPath: month.appendingPathComponent("notes.txt").path),
            "非发票文件被错误处理"
        )

        let state = try jsonState(port: port)
        let uploads = state["uploads"] as! [[String: Any]]
        let rpc = state["rpc"] as! [[String: Any]]
        try require(uploads.count == 1, "Storage 应收到 1 次上传，实际 \(uploads.count)")
        try require(rpc.count == 1, "RPC 应收到 1 次插入，实际 \(rpc.count)")
        try require(rpc[0]["p_original_filename"] as? String == "native-test.pdf", "上传文件名不一致")
        try require(rpc[0]["p_status"] as? String == "draft", "默认状态不一致")
        try require(uploads[0]["has_apikey"] as? Bool == true, "上传请求缺少服务凭据")

        let duplicate = month.appendingPathComponent("native-test.pdf")
        try Data("%PDF-native-test".utf8).write(to: duplicate)
        engine.start(folderURL: root)
        let duplicateArchive = root.appendingPathComponent(
            "_imported/Nov 2026/native-test-"
        )
        let duplicateDeadline = Date().addingTimeInterval(12)
        var duplicateArchived = false
        while Date() < duplicateDeadline {
            if let imported = try? fileManager.contentsOfDirectory(
                at: root.appendingPathComponent("_imported/Nov 2026"),
                includingPropertiesForKeys: nil
            ), imported.contains(where: { $0.lastPathComponent.hasPrefix(duplicateArchive.lastPathComponent) }) {
                duplicateArchived = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        engine.stop()
        try require(duplicateArchived, "NAS 已存在的重复发票未归档")
        let finalState = try jsonState(port: port)
        try require((finalState["rpc"] as! [[String: Any]]).count == 1, "重复发票被再次插入")
        print("native auto-upload tests passed")
    }
}
