import Foundation
import AVFoundation
import Testing
@testable import SpikDoum

@Test func corruptedStoreBackupPreservesOriginalBytes() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spikdoum-store-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let file = dir.appendingPathComponent("conversations.json")
    let corruptedPayload = Data("{\"corrupted\": true".utf8)
    try corruptedPayload.write(to: file)

    let store = ConversationStore(file: file)
    #expect(throws: (any Error).self) {
        _ = try store.load()
    }
    let backup = try #require(try store.backupCorruptedFile(now: Date(timeIntervalSince1970: 1_700_000_000)))
    #expect(backup.lastPathComponent.hasPrefix("conversations.corrupted."))
    #expect(backup.pathExtension == "json")
    #expect(try Data(contentsOf: backup) == corruptedPayload)
}

@Test func storeSkipsRedundantWritesAndPersistsChanges() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spikdoum-store-skip-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let file = dir.appendingPathComponent("conversations.json")
    let store = ConversationStore(file: file)
    var item = Conversation(title: "Initial")
    try store.saveSync([item])
    let loaded = try store.load()
    #expect(loaded.count == 1)
    #expect(loaded[0].title == "Initial")

    // Saving identical content should succeed without corrupting or altering the file.
    try store.saveSync(loaded)
    #expect(try store.load().first?.title == "Initial")

    // Updating content should write the new version.
    item.title = "Updated"
    try store.saveSync([item])
    #expect(try store.load().first?.title == "Updated")
}

@Test func secretStoreNormalizesWhitespace() {
    #expect(SecretStore.normalizedValue("  sk-test-123 \n") == "sk-test-123")
    #expect(SecretStore.normalizedValue("   \t\n  ").isEmpty)
}

@Test func audioBufferUtilitiesCopyAndConvertToMonoSafely() throws {
    let sourceFormat = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 1, interleaved: false))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 480))
    buffer.frameLength = 480
    let channel = try #require(buffer.floatChannelData?[0])
    for i in 0..<480 {
        channel[i] = i == 0 ? Float.nan : (i == 1 ? 2.5 : Float(sin(Double(i) * 0.1) * 0.5))
    }

    let copied = try #require(AudioBufferUtilities.copy(buffer))
    #expect(copied.frameLength == buffer.frameLength)
    channel[10] = -0.99
    #expect(copied.floatChannelData?[0][10] != -0.99)

    let targetFormat = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false))
    var cached: (format: AVAudioFormat, converter: AVAudioConverter)? = nil
    let mono = try #require(AudioBufferUtilities.convertToMonoFloat(copied, targetFormat: targetFormat, cached: &cached))
    #expect(!mono.isEmpty)
    #expect(mono.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
}

@Test func dualSourceAudioRecorderMixesAndFinalizesValidClip() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spikdoum-rec-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let recorder = ConversationAudioRecorder()
    let convoID = UUID()
    try recorder.start(conversationID: convoID, recordingsRoot: dir, dualSource: true, sourceSummary: "마이크 + Mac 재생음")

    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false))
    for _ in 0..<10 {
        let micBuf = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2400))
        let sysBuf = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2400))
        micBuf.frameLength = 2400
        sysBuf.frameLength = 2400
        for i in 0..<2400 {
            micBuf.floatChannelData?[0][i] = Float(sin(Double(i) * 0.05) * 0.3)
            sysBuf.floatChannelData?[0][i] = Float(cos(Double(i) * 0.03) * 0.25)
        }
        recorder.append(micBuf, source: .mic)
        recorder.append(sysBuf, source: .system)
    }

    let clip = try #require(recorder.stopAndFinalize())
    #expect(clip.duration >= 0.9)
    let clipURL = RecordingStorage.clipURL(conversationID: convoID, filename: clip.filename, root: dir)
    #expect(FileManager.default.fileExists(atPath: clipURL.path))
}

@Test @MainActor func customModelAsyncImportCopiesAndRegistersModel() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spikdoum-import-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let sourceModel = dir.appendingPathComponent("custom-whisper.bin")
    try Data(repeating: 0xAB, count: 4096).write(to: sourceModel)

    let suiteName = "spikdoum.test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let manager = ManagedModelManager(root: dir.appendingPathComponent("models"), runtimeRoot: dir, defaults: defaults)
    defer { manager.shutdown() }

    let imported = try await manager.importCustomModelAsync(from: sourceModel, role: .stt)
    #expect(!manager.importingCustomModel)
    #expect(manager.installed.contains(imported.id))
    #expect(imported.isCustom)
}

@Test func expandedLocalizationKeysExistAcrossAllLanguages() {
    let keys = [
        "menu.muteMic",
        "menu.simpleFastMode",
        "menu.perspectives",
        "perspective.presentation",
        "settings.section.managed",
        "settings.saveKeys",
        "settings.testLLM",
        "tray.idleHint"
    ]
    for key in keys {
        for lang in [ResolvedUILanguage.ko, .en, .ja, .zhHans] {
            let value = L10n.t(key, lang: lang)
            #expect(!value.isEmpty)
            #expect(value != key)
        }
    }
}
