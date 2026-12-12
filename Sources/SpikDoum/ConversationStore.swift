import Foundation

/// Serialized background persistence for conversations.json so JSON encoding and atomic disk writes
/// do not stall the MainActor during live capture, while coalescing bursts to the latest snapshot.
final class ConversationStore: @unchecked Sendable {
    let file: URL
    private let queue = DispatchQueue(label: "SpikDoum.ConversationStore", qos: .utility)
    private let lock = NSLock()
    typealias Completion = @Sendable (Result<Void, Error>) -> Void
    private var latest: (items: [Conversation], completion: Completion)?
    private var scheduled = false

    private var lastWrittenData: Data?

    init(file: URL) {
        self.file = file
    }

    func load() throws -> [Conversation] {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        let decoded = try JSONDecoder().decode([Conversation].self, from: data)
        lock.lock()
        lastWrittenData = data
        lock.unlock()
        return decoded
    }

    /// Copies an unreadable `conversations.json` to a timestamped `.corrupted.` backup file
    /// so user history is never permanently lost if recovery starts a fresh store.
    func backupCorruptedFile(now: Date = Date()) throws -> URL? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let stamp = formatter.string(from: now).replacingOccurrences(of: ":", with: "-")
        let backupURL = file.deletingLastPathComponent()
            .appendingPathComponent("conversations.corrupted.\(stamp).json")
        if FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.removeItem(at: backupURL)
        }
        try FileManager.default.copyItem(at: file, to: backupURL)
        return backupURL
    }

    func saveAsync(_ conversations: [Conversation], completion: @escaping Completion) {
        lock.lock()
        latest = (conversations, completion)
        let shouldSchedule = !scheduled
        scheduled = true
        lock.unlock()
        guard shouldSchedule else { return }
        queue.async { [weak self] in
            self?.drainPending()
        }
    }

    func saveSync(_ conversations: [Conversation]) throws {
        lock.lock()
        latest = nil
        lock.unlock()
        var failure: Error?
        queue.sync {
            do {
                try self.writeIfChanged(conversations)
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
    }

    func cancelAndDrain() {
        lock.lock()
        latest = nil
        lock.unlock()
        queue.sync { lastWrittenData = nil }
    }

    private func drainPending() {
        while true {
            lock.lock()
            let snapshot = latest
            latest = nil
            if snapshot == nil {
                scheduled = false
                lock.unlock()
                return
            }
            lock.unlock()
            guard let snapshot else { return }
            do {
                try writeIfChanged(snapshot.items)
                snapshot.completion(.success(()))
            } catch {
                snapshot.completion(.failure(error))
            }
        }
    }

    private func writeIfChanged(_ conversations: [Conversation]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoded = try JSONEncoder().encode(conversations)
        lock.lock()
        let unchanged = (lastWrittenData == encoded) && FileManager.default.fileExists(atPath: file.path)
        lock.unlock()
        if unchanged { return }
        try encoded.write(to: file, options: .atomic)
        lock.lock()
        lastWrittenData = encoded
        lock.unlock()
    }
}
