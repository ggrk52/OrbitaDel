import Foundation

public protocol TaskPersisting: Sendable {
    func load() throws -> [TaskItem]
    func save(_ tasks: [TaskItem]) throws
}

public enum TaskStoreLoadError: Error, LocalizedError, Sendable {
    case corruptData(backupURL: URL, underlying: any Error)
    case unsafeStoragePath(path: String)
    case fileTooLarge(sizeBytes: Int, maxBytes: Int)

    public var errorDescription: String? {
        switch self {
        case .corruptData(let backupURL, let underlying):
            return "Не удалось прочитать файл задач (\(underlying.localizedDescription)). Повреждённый файл сохранён в \(backupURL.lastPathComponent)."
        case .unsafeStoragePath(let path):
            return "Обнаружен небезопасный путь хранилища (символическая ссылка): \(path)"
        case .fileTooLarge(let sizeBytes, let maxBytes):
            return "Файл задач превышает допустимый размер (\(sizeBytes) байт > \(maxBytes) байт)."
        }
    }
}

public final class TaskFileStore: TaskPersisting, Sendable {
    public static let maxTaskFileSizeBytes = 16 * 1024 * 1024
    private static let privateDirPermissions = 0o700
    private static let privateFilePermissions = 0o600

    public let fileURL: URL
    private let legacySourceURLs: [URL]

    public init(
        fileURL: URL = TaskFileStore.defaultFileURL(),
        legacySourceURL: URL? = nil
    ) {
        self.fileURL = fileURL
        if let legacySourceURL {
            self.legacySourceURLs = [legacySourceURL]
        } else if fileURL == Self.defaultFileURL() {
            self.legacySourceURLs = Self.legacyDefaultFileURLs()
        } else {
            self.legacySourceURLs = []
        }
    }

    public static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("OrbitaDel", isDirectory: true)
            .appendingPathComponent("tasks.json")
    }

    public static func legacyDefaultFileURLs() -> [URL] {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return [
            appSupport.appendingPathComponent("NudgeOrbit", isDirectory: true).appendingPathComponent("tasks.json"),
            appSupport.appendingPathComponent("TaskRadar", isDirectory: true).appendingPathComponent("tasks.json")
        ]
    }

    public static func migrateLegacyStoreIfNeeded(from legacyURLs: [URL], to targetURL: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: targetURL.path),
              !isSymbolicLink(targetURL),
              !isSymbolicLink(targetURL.deletingLastPathComponent()) else {
            return
        }
        for legacyURL in legacyURLs {
            guard fm.fileExists(atPath: legacyURL.path),
                  !isSymbolicLink(legacyURL),
                  !isSymbolicLink(legacyURL.deletingLastPathComponent()),
                  legacyURL.standardizedFileURL != targetURL.standardizedFileURL else {
                continue
            }
            let fileSize = (try? fm.attributesOfItem(atPath: legacyURL.path)[.size] as? NSNumber)?.intValue ?? 0
            guard fileSize <= maxTaskFileSizeBytes else { continue }
            let targetDir = targetURL.deletingLastPathComponent()
            try? ensurePrivateDirectory(at: targetDir, using: fm)
            if (try? fm.copyItem(at: legacyURL, to: targetURL)) != nil {
                try? fm.setAttributes([.posixPermissions: privateFilePermissions], ofItemAtPath: targetURL.path)
                return
            }
        }
    }

    public func load() throws -> [TaskItem] {
        let fm = FileManager.default
        if !legacySourceURLs.isEmpty {
            Self.migrateLegacyStoreIfNeeded(from: legacySourceURLs, to: fileURL)
        }
        let dir = fileURL.deletingLastPathComponent()
        if Self.isSymbolicLink(dir) {
            throw TaskStoreLoadError.unsafeStoragePath(path: dir.path)
        }
        if Self.isSymbolicLink(fileURL) {
            throw TaskStoreLoadError.unsafeStoragePath(path: fileURL.path)
        }
        guard fm.fileExists(atPath: fileURL.path) else {
            return []
        }

        try? Self.ensurePrivateDirectory(at: dir, using: fm)
        try? fm.setAttributes([.posixPermissions: Self.privateFilePermissions], ofItemAtPath: fileURL.path)

        if let sizeValue = (try? fm.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.intValue,
           sizeValue > Self.maxTaskFileSizeBytes {
            throw TaskStoreLoadError.fileTooLarge(sizeBytes: sizeValue, maxBytes: Self.maxTaskFileSizeBytes)
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        do {
            return try decoder.decode([TaskItem].self, from: data)
        } catch {
            let timestamp = Int(Date().timeIntervalSince1970)
            let backupURL = Self.uniqueBackupURL(in: dir, timestamp: timestamp, fileManager: fm)
            if !Self.isSymbolicLink(backupURL) {
                try? fm.moveItem(at: fileURL, to: backupURL)
                if fm.fileExists(atPath: backupURL.path) {
                    try? fm.setAttributes([.posixPermissions: Self.privateFilePermissions], ofItemAtPath: backupURL.path)
                }
            }
            throw TaskStoreLoadError.corruptData(backupURL: backupURL, underlying: error)
        }
    }

    public func save(_ tasks: [TaskItem]) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        if Self.isSymbolicLink(dir) {
            throw TaskStoreLoadError.unsafeStoragePath(path: dir.path)
        }
        if Self.isSymbolicLink(fileURL) {
            throw TaskStoreLoadError.unsafeStoragePath(path: fileURL.path)
        }
        try Self.ensurePrivateDirectory(at: dir, using: fm)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(tasks)
        try data.write(to: fileURL, options: .atomic)
        try fm.setAttributes([.posixPermissions: Self.privateFilePermissions], ofItemAtPath: fileURL.path)
    }

    private static func ensurePrivateDirectory(at dir: URL, using fm: FileManager) throws {
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: privateDirPermissions]
            )
        }
        try fm.setAttributes([.posixPermissions: privateDirPermissions], ofItemAtPath: dir.path)
    }

    private static func isSymbolicLink(_ url: URL) -> Bool {
        var st = stat()
        if lstat(url.path, &st) == 0 {
            return (st.st_mode & S_IFMT) == S_IFLNK
        }
        return false
    }

    private static func uniqueBackupURL(in dir: URL, timestamp: Int, fileManager fm: FileManager) -> URL {
        let primary = dir.appendingPathComponent("tasks.corrupt.\(timestamp).json")
        if !fm.fileExists(atPath: primary.path) && !isSymbolicLink(primary) {
            return primary
        }
        return dir.appendingPathComponent("tasks.corrupt.\(timestamp)-\(UUID().uuidString.prefix(8)).json")
    }
}
