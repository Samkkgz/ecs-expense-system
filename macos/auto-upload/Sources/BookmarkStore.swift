import Foundation

struct ResolvedBookmark {
    let url: URL
    let isStale: Bool
}

enum BookmarkStore {
    private static let key = "invoiceFolderBookmark"

    static func save(_ url: URL) throws {
        let data = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(data, forKey: key)
    }

    static func resolve() throws -> ResolvedBookmark? {
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return nil
        }
        var stale = false
        let url = try URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        if stale {
            try save(url)
        }
        return ResolvedBookmark(url: url, isStale: stale)
    }
}

final class ScopedFolder {
    let url: URL
    private let stopAccess: Bool

    init(_ url: URL) {
        self.url = url
        self.stopAccess = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if stopAccess {
            url.stopAccessingSecurityScopedResource()
        }
    }
}
