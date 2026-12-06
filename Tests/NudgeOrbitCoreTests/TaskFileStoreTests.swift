import Foundation
import Testing
@testable import NudgeOrbitCore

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

@Test func legacyJSONWithoutRelationFieldsDecodesWithNilLinks() throws {
    let (dir, file) = makeTempFileURL()
    defer { try? FileManager.default.removeItem(at: dir) }

    let id = UUID()
    let legacyJSON = """
    [
      {
        "id": "\(id.uuidString)",
        "title": "Старая задача из v1",
        "assignee": "ЮНУ",
        "project": "API",
        "status": "waiting",
        "createdAt": "2026-12-04T10:00:00Z",
        "lastUpdatedAt": "2026-12-04T10:00:00Z",
        "updates": []
      }
    ]
    """
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data(legacyJSON.utf8).write(to: file)

    let loaded = try TaskFileStore(fileURL: file).load()
    #expect(loaded.count == 1)
    #expect(loaded[0].id == id)
    #expect(loaded[0].parentTaskID == nil)
    #expect(loaded[0].previousTaskID == nil)
}

@Test func roundTripPreservesParentAndPreviousTaskIDs() throws {
    let (dir, file) = makeTempFileURL()
    defer { try? FileManager.default.removeItem(at: dir) }

    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let parentID = UUID()
    let prevID = UUID()
    let item = TaskItem(
        title: "Подзадача-продолжение",
        assignee: "ЮНУ",
        status: .inProgress,
        createdAt: base,
        parentTaskID: parentID,
        previousTaskID: prevID
    )

    let store = TaskFileStore(fileURL: file)
    try store.save([item])
    let loaded = try store.load()
    #expect(loaded == [item])
    #expect(loaded[0].parentTaskID == parentID)
    #expect(loaded[0].previousTaskID == prevID)
}
