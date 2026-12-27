import Foundation

final class UploadClient {
    static let defaultHosts = [
        "http://192.168.3.150:18000",
        "http://100.105.75.56:18000",
        "https://expense.bsctradingpty.top:9443",
    ]

    private let serviceKey: String
    private let uploaderEmail: String
    private let companyID: Int
    private let hosts: [URL]
    private let session: URLSession
    private(set) var activeHost: URL?
    private var cachedUploaderID: String?

    init(
        serviceKey: String,
        uploaderEmail: String = "sam.lu@ecsomni.com",
        companyID: Int = 1,
        hosts: [URL]? = nil
    ) {
        self.serviceKey = serviceKey
        self.uploaderEmail = uploaderEmail
        self.companyID = companyID
        self.hosts = hosts ?? UploadClient.configuredHosts()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 120
        configuration.timeoutIntervalForResource = 130
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    static func configuredHosts() -> [URL] {
        if let override = ProcessInfo.processInfo.environment["ECS_AUTO_UPLOAD_HOSTS"],
           !override.isEmpty {
            let urls = override.split(separator: ",").compactMap {
                URL(string: String($0).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if !urls.isEmpty {
                return urls
            }
        }
        return defaultHosts.compactMap(URL.init(string:))
    }

    func checkConnectivity() -> URL? {
        for host in hosts {
            guard let url = host.appendingPathComponent("rest/v1/").absoluteURL as URL? else {
                continue
            }
            do {
                let response = try request(url: url, method: "GET", timeout: 5)
                if response.status < 500 {
                    activeHost = host
                    return host
                }
            } catch {
                continue
            }
        }
        return nil
    }

    func hasDuplicate(filename: String, fileSize: Int64) -> Bool {
        guard let host = activeHost ?? checkConnectivity() else {
            return false
        }
        if let rows = try? queryInvoices(
            host: host,
            items: [
                URLQueryItem(name: "select", value: "id"),
                URLQueryItem(name: "original_filename", value: "eq.\(filename)"),
                URLQueryItem(name: "file_size", value: "eq.\(fileSize)"),
                URLQueryItem(name: "limit", value: "1"),
            ]
        ), !rows.isEmpty {
            return true
        }

        guard let invoiceNumber = firstInvoiceNumber(in: filename) else {
            return false
        }
        let rows = try? queryInvoices(
            host: host,
            items: [
                URLQueryItem(name: "select", value: "id"),
                URLQueryItem(name: "invoice_number", value: "eq.\(invoiceNumber)"),
                URLQueryItem(name: "limit", value: "1"),
            ]
        )
        return !(rows ?? []).isEmpty
    }

    func uploadInvoice(fileURL: URL, originalFilename: String, fileSize: Int64) throws {
        guard let host = activeHost ?? checkConnectivity() else {
            throw UploadFailure.network("NAS 的全部上传地址均不可达")
        }
        let now = Date()
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month], from: now)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let extensionName = fileURL.pathExtension.lowercased()
        let storagePath = String(
            format: "%d/%04d/%02d/%.0f.%@",
            companyID,
            year,
            month,
            now.timeIntervalSince1970 * 1000,
            extensionName
        )

        let fileData: Data
        do {
            fileData = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        } catch {
            throw UploadFailure.filesystem("无法读取发票文件：\(error.localizedDescription)")
        }

        var uploadURL = host.appendingPathComponent("storage/v1/object/invoices")
        for component in storagePath.split(separator: "/") {
            uploadURL.appendPathComponent(String(component))
        }
        let uploadResponse = try request(
            url: uploadURL,
            method: "POST",
            headers: [
                "Content-Type": mimeType(for: extensionName),
                "apikey": serviceKey,
                "Authorization": "Bearer \(serviceKey)",
            ],
            body: fileData,
            timeout: 120
        )
        guard (200..<300).contains(uploadResponse.status) else {
            throw UploadFailure.invalidResponse(
                "Storage 上传失败：HTTP \(uploadResponse.status) \(responseExcerpt(uploadResponse.data))"
            )
        }

        let uploadedBy: Any
        if let uploaderID = resolveUploaderID(host: host) {
            uploadedBy = uploaderID
        } else {
            uploadedBy = NSNull()
        }
        let body: [String: Any] = [
            "p_storage_path": storagePath,
            "p_original_filename": originalFilename,
            "p_file_size": fileSize,
            "p_invoice_date": "\(year)-\(String(format: "%02d", month))-01",
            "p_uploaded_by": uploadedBy,
            "p_company_id": companyID,
            "p_status": "draft",
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: body)
        let insertURL = host.appendingPathComponent("rest/v1/rpc/insert_invoice")
        let insertResponse = try request(
            url: insertURL,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "apikey": serviceKey,
                "Authorization": "Bearer \(serviceKey)",
            ],
            body: bodyData,
            timeout: 120
        )
        guard (200..<300).contains(insertResponse.status) else {
            throw UploadFailure.invalidResponse(
                "数据库写入失败：HTTP \(insertResponse.status) \(responseExcerpt(insertResponse.data))"
            )
        }
    }

    private func resolveUploaderID(host: URL) -> String? {
        if let cachedUploaderID {
            return cachedUploaderID
        }
        guard var components = URLComponents(
            url: host.appendingPathComponent("rest/v1/profiles"),
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "select", value: "id"),
            URLQueryItem(name: "email", value: "eq.\(uploaderEmail)"),
        ]
        guard let url = components.url,
              let response = try? request(url: url, method: "GET", timeout: 15, auth: true),
              (200..<300).contains(response.status),
              let rows = try? JSONSerialization.jsonObject(with: response.data) as? [[String: Any]],
              let identifier = rows.first?["id"] as? String
        else {
            return nil
        }
        cachedUploaderID = identifier
        return identifier
    }

    private func queryInvoices(host: URL, items: [URLQueryItem]) throws -> [[String: Any]] {
        guard var components = URLComponents(
            url: host.appendingPathComponent("rest/v1/invoices"),
            resolvingAgainstBaseURL: false
        ) else {
            throw UploadFailure.invalidResponse("无法构造查重地址")
        }
        components.queryItems = items
        guard let url = components.url else {
            throw UploadFailure.invalidResponse("无法构造查重地址")
        }
        let response = try request(url: url, method: "GET", timeout: 15, auth: true)
        guard (200..<300).contains(response.status) else {
            throw UploadFailure.invalidResponse("查重请求失败：HTTP \(response.status)")
        }
        return (try JSONSerialization.jsonObject(with: response.data) as? [[String: Any]]) ?? []
    }

    private func request(
        url: URL,
        method: String,
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: TimeInterval,
        auth: Bool = false
    ) throws -> HTTPResponse {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if auth {
            request.setValue(serviceKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(serviceKey)", forHTTPHeaderField: "Authorization")
        }

        let semaphore = DispatchSemaphore(value: 0)
        let box = ResponseBox()
        session.dataTask(with: request) { data, response, error in
            box.data = data
            box.response = response
            box.error = error
            semaphore.signal()
        }.resume()
        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            throw UploadFailure.network("请求超时：\(url.host ?? "unknown")")
        }
        if let error = box.error {
            throw UploadFailure.network(error.localizedDescription)
        }
        guard let http = box.response as? HTTPURLResponse else {
            throw UploadFailure.invalidResponse("服务器未返回有效 HTTP 响应")
        }
        return HTTPResponse(status: http.statusCode, data: box.data ?? Data())
    }

    private func firstInvoiceNumber(in filename: String) -> String? {
        let pattern = #"\d{20}"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(
                in: filename,
                range: NSRange(filename.startIndex..., in: filename)
              ),
              let range = Range(match.range, in: filename)
        else {
            return nil
        }
        return String(filename[range])
    }

    private func mimeType(for fileExtension: String) -> String {
        switch fileExtension {
        case "pdf": return "application/pdf"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "bmp": return "image/bmp"
        default: return "application/octet-stream"
        }
    }

    private func responseExcerpt(_ data: Data) -> String {
        String(data: data.prefix(300), encoding: .utf8) ?? ""
    }
}

private struct HTTPResponse {
    let status: Int
    let data: Data
}

private final class ResponseBox {
    var data: Data?
    var response: URLResponse?
    var error: Error?
}
