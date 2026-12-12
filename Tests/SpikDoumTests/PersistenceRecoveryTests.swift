import Foundation
import Testing
@testable import SpikDoum

@Test @MainActor func indexFailureKeepsPreviousDocumentsAndFiles() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let bank = KnowledgeBankStore(baseDirectory: root)
    let note = try bank.addTextNote(title: "Original", text: "before").document
    let index = root.appendingPathComponent("index.json")
    let backup = root.appendingPathComponent("previous.json")
    try fm.moveItem(at: index, to: backup)
    try fm.createDirectory(at: index, withIntermediateDirectories: false)
    let incoming = root.appendingPathComponent("incoming.txt")
    try Data("incoming".utf8).write(to: incoming)
    do {
        _ = try await bank.addFile(from: incoming)
        Issue.record("Unexpected import success")
    } catch { #expect(bank.lastError != nil) }
    #expect(throws: (any Error).self) { try bank.addTextNote(title: "New", text: "after") }
    bank.updateText(id: note.id, newText: "changed")
    #expect(!bank.delete(note.id))
    #expect(bank.documents.map(\.id) == [note.id])
    for dir in ["Texts", "Files"] {
        #expect(try fm.contentsOfDirectory(atPath: root.appendingPathComponent(dir).path).count == 1)
    }
    try fm.removeItem(at: index)
    try fm.moveItem(at: backup, to: index)
    #expect(KnowledgeBankStore(baseDirectory: root).readText(for: note.id) == "before")
    let imported = try await bank.addFile(from: incoming)
    #expect(bank.readText(for: imported.document.id) == "incoming")
    #expect(bank.lastError == nil)
}

@Test func asyncFailureAndRetryReportDiskOutcome() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data().write(to: root)
    let store = ConversationStore(file: root.appendingPathComponent("history.json"))
    let item = Conversation(title: "retry")
    func write() async -> Bool {
        await withCheckedContinuation { continuation in
            store.saveAsync([item]) { result in
                switch result {
                case .success: continuation.resume(returning: true)
                case .failure: continuation.resume(returning: false)
                }
            }
        }
    }
    #expect(await !write())
    try FileManager.default.removeItem(at: root)
    #expect(await write())
    #expect(try store.load().first?.id == item.id)
}

@Test func recoveryBackupAndMediaPurgeCanBeRetried() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appendingPathComponent("conversations.json")
    let backup = root.appendingPathComponent("conversations.corrupted.test.json")
    let item = Conversation(), kept = Conversation()
    try JSONEncoder().encode([item, kept]).write(to: backup)
    let media = RecordingStorage.recordingsRoot(nextTo: file)
    try Data().write(to: media)
    let failures = try ConversationLifecycle.persistRemoval(ids: [item.id], remaining: [kept], file: file)
    #expect(failures == [item.id])
    #expect(try ConversationStore(file: backup).load().map(\.id) == [kept.id])
    try fm.removeItem(at: media)
    let folder = RecordingStorage.conversationFolder(for: item.id, root: media)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data().write(to: folder.appendingPathComponent("recording.m4a"))
    #expect(ConversationLifecycle.removeMedia(ids: failures, file: file).isEmpty)
    #expect(!fm.fileExists(atPath: folder.path))
}

@Test func longHistorySaveCost() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConversationStore(file: root.appendingPathComponent("history.json"))
    let transcript = String(repeating: "오늘 회의에서 논의한 일정과 다음 작업입니다.\n", count: 1500)
    for count in [1, 100] {
        var items = (0..<count).map { Conversation(title: "Meeting \($0)", transcript: transcript) }
        try store.saveSync(items)
        items[0].transcript += "추가 발화"
        let elapsed = try ContinuousClock().measure { try store.saveSync(items) }
        let bytes = try Data(contentsOf: store.file).count
        print("history benchmark: \(count) conversations, \(bytes) bytes, \(elapsed)")
        let restored = try store.load()
        #expect(restored.count == count)
        #expect(restored.first?.transcript == items[0].transcript)
    }
}

@Test @MainActor func cancelledAndOversizeImportsLeaveNoDocuments() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let bank = KnowledgeBankStore(baseDirectory: root)
    let url = root.appendingPathComponent("input.txt")
    try Data("test".utf8).write(to: url)
    let task = Task { try await bank.addFile(from: url) }
    task.cancel()
    do {
        _ = try await task.value
        Issue.record("Cancelled import was published")
    } catch is CancellationError {}
    let handle = try FileHandle(forWritingTo: url)
    try handle.truncate(atOffset: 101 * 1024 * 1024)
    try handle.close()
    do {
        _ = try await bank.addFile(from: url)
        Issue.record("Oversize file was accepted")
    } catch is CloudFailure {}
    #expect(bank.documents.isEmpty)
    #expect(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("Files").path).isEmpty)
}
