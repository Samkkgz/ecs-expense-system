import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

struct UploadRecord {
    let path: String
    let hash: String
    let size: Int64
    let modifiedAt: Double
}

final class UploadDatabase {
    private var db: OpaquePointer?

    init(path: URL) throws {
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard sqlite3_open(path.path, &db) == SQLITE_OK else {
            throw databaseError("无法打开去重数据库")
        }
        try execute(
            """
            CREATE TABLE IF NOT EXISTS uploads (
                file_path TEXT PRIMARY KEY,
                file_hash TEXT NOT NULL,
                file_size INTEGER DEFAULT 0,
                modified_at REAL DEFAULT 0,
                uploaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
            )
            """
        )
        try execute("CREATE INDEX IF NOT EXISTS idx_uploads_hash ON uploads(file_hash)")
    }

    deinit {
        sqlite3_close(db)
    }

    func record(for path: String) throws -> UploadRecord? {
        let sql = "SELECT file_hash, file_size, modified_at FROM uploads WHERE file_path = ?"
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(path, to: 1, statement: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }
        return UploadRecord(
            path: path,
            hash: columnText(statement, 0),
            size: sqlite3_column_int64(statement, 1),
            modifiedAt: sqlite3_column_double(statement, 2)
        )
    }

    func record(forHash hash: String) throws -> UploadRecord? {
        let sql = """
            SELECT file_path, file_size, modified_at
            FROM uploads
            WHERE file_hash = ?
            LIMIT 1
            """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(hash, to: 1, statement: statement)
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }
        let path = columnText(statement, 0)
        return UploadRecord(
            path: path,
            hash: hash,
            size: sqlite3_column_int64(statement, 1),
            modifiedAt: sqlite3_column_double(statement, 2)
        )
    }

    func upsert(_ record: UploadRecord) throws {
        let sql = """
            INSERT INTO uploads (file_path, file_hash, file_size, modified_at, uploaded_at)
            VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
            ON CONFLICT(file_path) DO UPDATE SET
                file_hash = excluded.file_hash,
                file_size = excluded.file_size,
                modified_at = excluded.modified_at,
                uploaded_at = CURRENT_TIMESTAMP
            """
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        bind(record.path, to: 1, statement: statement)
        bind(record.hash, to: 2, statement: statement)
        sqlite3_bind_int64(statement, 3, record.size)
        sqlite3_bind_double(statement, 4, record.modifiedAt)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw databaseError("无法更新去重数据库")
        }
    }

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &errorMessage) == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "未知错误"
            sqlite3_free(errorMessage)
            throw UploadFailure.database(message)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw databaseError("无法准备数据库语句")
        }
        return statement
    }

    private func bind(_ value: String, to index: Int32, statement: OpaquePointer?) {
        sqlite3_bind_text(statement, index, value, -1, sqliteTransient)
    }

    private func columnText(_ statement: OpaquePointer?, _ index: Int32) -> String {
        guard let value = sqlite3_column_text(statement, index) else {
            return ""
        }
        return String(cString: value)
    }

    private func databaseError(_ prefix: String) -> UploadFailure {
        let detail = db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "未知错误"
        return .database("\(prefix)：\(detail)")
    }
}
