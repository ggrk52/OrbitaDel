import Foundation
import Testing
@testable import TaskRadarCore

private func makeTempFileURL() -> (dir: URL, file: URL) {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("TaskRadarTests-\(UUID().uuidString)", isDirectory: true)
    return (dir, dir.appendingPathComponent("tasks.json"))
}

@Test func loadWhenFileDoesNotExistReturnsEmpty() throws {
    let (dir, file) = makeTempFileURL()
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = TaskFileStore(fileURL: file)
    let tasks = try store.load()
    #expect(tasks.isEmpty)
}

@Test func roundTripSaveAndLoadPreservesTasksAndDates() throws {
    let (dir, file) = makeTempFileURL()
    defer { try? FileManager.default.removeItem(at: dir) }

    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let entry = TaskUpdateEntry(
        timestamp: base.addingTimeInterval(600),
        kind: .pinged,
        summary: "Написал ЮНУ в ТГ"
    )
    let item = TaskItem(
        title: "Разобраться с ЮНУ по отправке заказов",
        assignee: "ЮНУ",
        project: "API",
        status: .waiting,
        createdAt: base,
        lastUpdatedAt: base.addingTimeInterval(600),
        lastNotifiedAt: base.addingTimeInterval(15_000),
        updates: [entry]
    )

    let store = TaskFileStore(fileURL: file)
    try store.save([item])
    let loaded = try store.load()
    #expect(loaded == [item])
}

@Test func corruptJSONCreatesBackupAndThrows() throws {
    let (dir, file) = makeTempFileURL()
    defer { try? FileManager.default.removeItem(at: dir) }

    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("{not-valid-json".utf8).write(to: file)

    let store = TaskFileStore(fileURL: file)
    var caughtBackupURL: URL?

    do {
        _ = try store.load()
        Issue.record("Expected TaskStoreLoadError.corruptData to be thrown")
    } catch let TaskStoreLoadError.corruptData(backupURL, _) {
        caughtBackupURL = backupURL
    }

    let backupURL = try #require(caughtBackupURL)
    #expect(FileManager.default.fileExists(atPath: backupURL.path))
    #expect(backupURL.deletingLastPathComponent() == dir)
    let backupContent = try String(contentsOf: backupURL, encoding: .utf8)
    #expect(backupContent == "{not-valid-json")
}
