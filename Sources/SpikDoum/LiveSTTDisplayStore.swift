import SwiftUI

/// Dedicated ultra-lightweight observable store for live uncommitted STT hypotheses.
/// A recently finalized STT utterance kept in `LiveSTTDisplayStore`'s rolling buffer
/// so recognized sentences stay readable for 15-30+ seconds instead of vanishing on the next word.
struct LiveSTTRecentUtterance: Identifiable, Equatable, Sendable {
    let id: UUID
    var text: String
    let sourceTag: String?
    var committedAt: Date

    init(id: UUID = UUID(), text: String, sourceTag: String?, committedAt: Date = Date()) {
        self.id = id
        self.text = text
        self.sourceTag = sourceTag
        self.committedAt = committedAt
    }
}

/// Updating this store redraws ONLY the live caption row (<0.2ms) instead of invalidating
/// `ContentView`, the sidebar, `ConversationBlocks`, `SummaryScriptPanel`, or triggering disk saves.
@MainActor
final class LiveSTTDisplayStore: ObservableObject {
    static let maxRecentUtterances = 8

    @Published private(set) var text: String = ""
    @Published private(set) var sourceTag: String? = nil
    @Published private(set) var lastCommittedText: String = ""
    @Published private(set) var lastCommittedSourceTag: String? = nil
    @Published private(set) var recentUtterances: [LiveSTTRecentUtterance] = []
    @Published private(set) var updatedAt: Date = .distantPast
    private var perSource: [String: String] = [:]
    private var lastCommitAt: Date = .distantPast

    /// Returns the active interim text for a specific source tag (e.g. `"Mac 재생음"`), or nil.
    func interimText(forSourceTag tag: String?) -> String? {
        let key = tag ?? "_default"
        guard let value = perSource[key], !value.isEmpty else { return nil }
        return value
    }

    /// Returns recent finalized utterances optionally filtered to a single source tag.
    func recentLines(sourceTag filterTag: String? = nil, limit: Int = 4) -> [LiveSTTRecentUtterance] {
        let filtered: [LiveSTTRecentUtterance]
        if let filterTag {
            filtered = recentUtterances.filter { $0.sourceTag == filterTag }
        } else {
            filtered = recentUtterances
        }
        guard filtered.count > limit else { return filtered }
        return Array(filtered.suffix(limit))
    }

    /// Continuous live caption text that seamlessly retains the latest committed sentence between
    /// consecutive STT chunks so the live STT window never flashes empty or reverts to an idle placeholder.
    var displayText: String {
        if !text.isEmpty {
            if !lastCommittedText.isEmpty,
               sourceTag == lastCommittedSourceTag,
               Date().timeIntervalSince(lastCommitAt) <= 5.0,
               !Self.endsWithSentencePunctuation(lastCommittedText),
               lastCommittedText.count + 1 + text.count <= 240,
               !text.lowercased().hasPrefix(lastCommittedText.lowercased()) {
                return "\(lastCommittedText) \(text)"
            }
            return text
        }
        return lastCommittedText
    }

    var displaySourceTag: String? {
        !text.isEmpty ? sourceTag : lastCommittedSourceTag
    }

    var hasDisplayText: Bool {
        !displayText.isEmpty
    }

    static func latestUtterance(from fullText: String) -> String {
        // Inspect the tail only. Ignore trailing blank lines and source-only labels.
        var end = fullText.endIndex
        while end > fullText.startIndex {
            let newline = fullText[..<end].lastIndex(where: { $0.isNewline })
            let start = newline.map { fullText.index(after: $0) } ?? fullText.startIndex
            let line = TranslationPolicy.displayText(strippingSourceTag: String(fullText[start..<end]))
            if !line.isEmpty {
                return String(line.suffix(240)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let newline else { break }
            end = newline
        }
        return ""
    }

    private static func endsWithSentencePunctuation(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.last else { return false }
        return CharacterSet(charactersIn: ".!?。！？").contains(last)
    }

    func update(text raw: String, sourceTag: String?) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = sourceTag ?? "_default"
        if cleaned.isEmpty {
            perSource.removeValue(forKey: key)
        } else {
            perSource[key] = cleaned
        }
        let nextText: String
        let nextTag: String?
        if !cleaned.isEmpty {
            nextText = cleaned
            nextTag = sourceTag
        } else if let remaining = perSource.first {
            nextText = remaining.value
            nextTag = remaining.key == "_default" ? nil : remaining.key
        } else {
            nextText = ""
            nextTag = nil
        }
        if self.text != nextText || self.sourceTag != nextTag {
            if self.text != nextText { self.text = nextText }
            if self.sourceTag != nextTag { self.sourceTag = nextTag }
            self.updatedAt = Date()
        }
    }

    /// Atomically commits a finalized chunk while clearing the interim hypothesis for that source.
    /// Keeps the rolling sentence visible without any blank/placeholder frame between chunks.
    func commit(text raw: String, sourceTag: String?) {
        let cleaned = TranslationPolicy.displayText(strippingSourceTag: raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let key = sourceTag ?? "_default"
        perSource.removeValue(forKey: key)

        let nextInterimText: String
        let nextInterimTag: String?
        if let remaining = perSource.first {
            nextInterimText = remaining.value
            nextInterimTag = remaining.key == "_default" ? nil : remaining.key
        } else {
            nextInterimText = ""
            nextInterimTag = nil
        }

        let now = Date()
        var nextCommitted = lastCommittedText
        var nextCommittedTag = lastCommittedSourceTag
        var nextRecent = recentUtterances
        if !cleaned.isEmpty {
            let canAppend = !lastCommittedText.isEmpty
                && lastCommittedSourceTag == sourceTag
                && now.timeIntervalSince(lastCommitAt) <= 5.0
                && !Self.endsWithSentencePunctuation(lastCommittedText)
                && lastCommittedText.count + 1 + cleaned.count <= 240
                && !cleaned.lowercased().hasPrefix(lastCommittedText.lowercased())
            nextCommitted = canAppend ? "\(lastCommittedText) \(cleaned)" : cleaned
            nextCommittedTag = sourceTag
            lastCommitAt = now

            if let lastIdx = nextRecent.indices.last,
               nextRecent[lastIdx].sourceTag == sourceTag {
                let prev = nextRecent[lastIdx]
                let prevLower = prev.text.lowercased()
                let cleanLower = cleaned.lowercased()
                let canMergeIntoRecent = now.timeIntervalSince(prev.committedAt) <= 5.0
                    && !Self.endsWithSentencePunctuation(prev.text)
                    && prev.text.count + 1 + cleaned.count <= 240
                    && !cleanLower.hasPrefix(prevLower)
                if prevLower == cleanLower {
                    nextRecent[lastIdx].committedAt = now
                } else if cleanLower.hasPrefix(prevLower) && cleaned.count > prev.text.count {
                    nextRecent[lastIdx].text = cleaned
                    nextRecent[lastIdx].committedAt = now
                } else if canMergeIntoRecent {
                    nextRecent[lastIdx].text = "\(prev.text) \(cleaned)"
                    nextRecent[lastIdx].committedAt = now
                } else {
                    nextRecent.append(LiveSTTRecentUtterance(text: cleaned, sourceTag: sourceTag, committedAt: now))
                }
            } else {
                nextRecent.append(LiveSTTRecentUtterance(text: cleaned, sourceTag: sourceTag, committedAt: now))
            }
            if nextRecent.count > Self.maxRecentUtterances {
                nextRecent.removeFirst(nextRecent.count - Self.maxRecentUtterances)
            }
        }

        if self.text != nextInterimText
            || self.sourceTag != nextInterimTag
            || self.lastCommittedText != nextCommitted
            || self.lastCommittedSourceTag != nextCommittedTag
            || self.recentUtterances != nextRecent {
            if self.text != nextInterimText { self.text = nextInterimText }
            if self.sourceTag != nextInterimTag { self.sourceTag = nextInterimTag }
            if self.lastCommittedText != nextCommitted { self.lastCommittedText = nextCommitted }
            if self.lastCommittedSourceTag != nextCommittedTag { self.lastCommittedSourceTag = nextCommittedTag }
            if self.recentUtterances != nextRecent { self.recentUtterances = nextRecent }
            self.updatedAt = now
        }
    }

    func clear(sourceTag: String? = nil) {
        if let sourceTag {
            update(text: "", sourceTag: sourceTag)
            return
        }
        perSource.removeAll()
        lastCommitAt = .distantPast
        if !text.isEmpty
            || self.sourceTag != nil
            || !lastCommittedText.isEmpty
            || lastCommittedSourceTag != nil
            || !recentUtterances.isEmpty {
            text = ""
            self.sourceTag = nil
            lastCommittedText = ""
            lastCommittedSourceTag = nil
            recentUtterances = []
            updatedAt = .distantPast
        }
    }
}
