import Foundation
import Testing
@testable import OrbitaDelCore

@Test func extractURLsRejectsDangerousSchemesAndUserinfoSpoofing() {
    let input = """
    Валидные: https://example.com/task/42 http://sub.domain.org:8080/check?a=1
    Опасные схемы: file:///etc/passwd javascript:alert(1) smb://files.local/share tel:+79991234567
    Спуфинг userinfo: https://trusted.company.com@evil.example/login
    """

    let urls = TaskSummaryBuilder.extractURLs(from: input)
    #expect(urls.map(\.absoluteString) == [
        "https://example.com/task/42",
        "http://sub.domain.org:8080/check?a=1"
    ])
}

@Test func extractURLsCapsCountAndMassiveInputSafely() {
    let repeatedLinks = (0..<35).map { "https://example.com/item/\($0)" }.joined(separator: " ")
    let massivePrefix = String(repeating: "a ", count: 5_000)
    let urls = TaskSummaryBuilder.extractURLs(from: repeatedLinks)
    #expect(urls.count == 20)

    let capped = TaskSummaryBuilder.extractURLs(from: massivePrefix + "https://example.com/late")
    #expect(capped.isEmpty)
}

@Test func fileStoreEnforcesPrivatePOSIXPermissionsAndRefusesSymlinks() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("OrbitaDelSecurity-\(UUID().uuidString)", isDirectory: true)
    let storeDir = root.appendingPathComponent("Store", isDirectory: true)
    let targetFile = storeDir.appendingPathComponent("tasks.json")
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let store = TaskFileStore(fileURL: targetFile)
    try store.save([TaskItem(title: "Секретная задача", assignee: "Анна", project: "Sec")])

    let dirPerms = (try fm.attributesOfItem(atPath: storeDir.path)[.posixPermissions] as? NSNumber)?.intValue
    let filePerms = (try fm.attributesOfItem(atPath: targetFile.path)[.posixPermissions] as? NSNumber)?.intValue
    #expect(dirPerms == 0o700)
    #expect(filePerms == 0o600)

    let decoyTarget = root.appendingPathComponent("decoy.json")
    try Data("[]".utf8).write(to: decoyTarget)
    try fm.removeItem(at: targetFile)
    try fm.createSymbolicLink(at: targetFile, withDestinationURL: decoyTarget)

    do {
        _ = try store.load()
        Issue.record("Expected symlink refusal on load()")
    } catch let error as TaskStoreLoadError {
        if case .unsafeStoragePath = error {
            #expect(true)
        } else {
            Issue.record("Unexpected error: \(error)")
        }
    }

    do {
        try store.save([])
        Issue.record("Expected symlink refusal on save()")
    } catch let error as TaskStoreLoadError {
        if case .unsafeStoragePath = error {
            #expect(true)
        } else {
            Issue.record("Unexpected error: \(error)")
        }
    }
}

@Test func fileStoreSkipsSymlinkDuringLegacyMigration() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("OrbitaDelLegacySym-\(UUID().uuidString)", isDirectory: true)
    let legacyDir = root.appendingPathComponent("Legacy", isDirectory: true)
    let targetDir = root.appendingPathComponent("Target", isDirectory: true)
    try fm.createDirectory(at: legacyDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    let outsideSecret = root.appendingPathComponent("secret.json")
    let payload = try JSONEncoder().encode([TaskItem(title: "Утечка", assignee: "X", project: "Y")])
    try payload.write(to: outsideSecret)

    let legacySymlink = legacyDir.appendingPathComponent("tasks.json")
    try fm.createSymbolicLink(at: legacySymlink, withDestinationURL: outsideSecret)

    let targetFile = targetDir.appendingPathComponent("tasks.json")
    let store = TaskFileStore(fileURL: targetFile, legacySourceURL: legacySymlink)
    let loaded = try store.load()

    #expect(loaded.isEmpty)
    #expect(!fm.fileExists(atPath: targetFile.path))
}

@Test @MainActor func visibleTreeRowsRecoversFromMalformedParentCycleWithoutHidingTasks() async {
    let idA = UUID()
    let idB = UUID()
    let cyclicA = TaskItem(id: idA, title: "Цикл A", assignee: "Анна", parentTaskID: idB)
    let cyclicB = TaskItem(id: idB, title: "Цикл B", assignee: "Борис", parentTaskID: idA)

    let client = MockNotificationCenterClient()
    let scheduler = NotificationScheduler(client: client)
    let store = TaskStore(
        persistence: InMemoryPersistence(stored: [cyclicA, cyclicB]),
        scheduler: scheduler
    )
    await store.loadAndReconcile()

    let rows = store.visibleTreeRows(collapsedParentIDs: [])
    #expect(rows.count == 2)
    #expect(Set(rows.map(\.id)) == Set([idA, idB]))
}
