import Foundation

public protocol TaskPersisting: Sendable {
    func load() throws -> [TaskItem]
    func save(_ tasks: [TaskItem]) throws
}

public enum TaskStoreLoadError: Error, LocalizedError, Sendable {
    case corruptData(backupURL: URL, underlying: any Error)

    public var errorDescription: String? {
        switch self {
        case .corruptData(let backupURL, let underlying):
            return "Не удалось прочитать файл задач (\(underlying.localizedDescription)). Повреждённый файл сохранён в \(backupURL.lastPathComponent)."
        }
    }
}

public final class TaskFileStore: TaskPersisting, Sendable {
    public let fileURL: URL
    private let legacySourceURL: URL?

    public init(
        fileURL: URL = TaskFileStore.defaultFileURL(),
        legacySourceURL: URL? = nil
    ) {
        self.fileURL = fileURL
        if let legacySourceURL {
            self.legacySourceURL = legacySourceURL
        } else if fileURL == Self.defaultFileURL() {
            self.legacySourceURL = Self.legacyDefaultFileURL()
        } else {
            self.legacySourceURL = nil
        }
    }

    public static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("NudgeOrbit", isDirectory: true)
            .appendingPathComponent("tasks.json")
    }

    public static func legacyDefaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("TaskRadar", isDirectory: true)
            .appendingPathComponent("tasks.json")
    }

    public static func migrateLegacyStoreIfNeeded(from legacyURL: URL, to targetURL: URL) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: targetURL.path),
              fm.fileExists(atPath: legacyURL.path),
              legacyURL.standardizedFileURL != targetURL.standardizedFileURL else {
            return
        }
        let targetDir = targetURL.deletingLastPathComponent()
        try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        try? fm.copyItem(at: legacyURL, to: targetURL)
    }

    public func load() throws -> [TaskItem] {
        let fm = FileManager.default
        if let legacySourceURL {
            Self.migrateLegacyStoreIfNeeded(from: legacySourceURL, to: fileURL)
        }
        guard fm.fileExists(atPath: fileURL.path) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        do {
            return try decoder.decode([TaskItem].self, from: data)
        } catch {
            let timestamp = Int(Date().timeIntervalSince1970)
            let backupURL = fileURL
                .deletingLastPathComponent()
                .appendingPathComponent("tasks.corrupt.\(timestamp).json")
            if fm.fileExists(atPath: backupURL.path) {
                try? fm.removeItem(at: backupURL)
            }
            try? fm.moveItem(at: fileURL, to: backupURL)
            throw TaskStoreLoadError.corruptData(backupURL: backupURL, underlying: error)
        }
    }

    public func save(_ tasks: [TaskItem]) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(tasks)
        try data.write(to: fileURL, options: .atomic)
    }
}
