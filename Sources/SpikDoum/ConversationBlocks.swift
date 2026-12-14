import Foundation

struct ConversationBlock: Identifiable {
    var id: String
    var ordinal: Int
    var start: Int
    var end: Int
    var text: String
    var date: Date?
    var spans: [TranscriptSpan]
    var translation: TranslationEntry?
    var advice: [Advice] = []
}

/// Only retain one conversation's derived rows. Live partials, meter changes and
/// the timeline clock do not change the source material for these rows.
@MainActor
final class ConversationBlockCache {
    private struct Key: Equatable {
        let id: UUID
        let transcript: String
        let spans: [TranscriptSpan]?
        let translations: [TranslationEntry]?
        let advice: [Advice]
    }
    private var key: Key?
    private var rows: [ConversationBlock] = []

    func blocks(for conversation: Conversation) -> [ConversationBlock] {
        let input = Key(id: conversation.id, transcript: conversation.transcript,
                        spans: conversation.transcriptSpans, translations: conversation.translations,
                        advice: conversation.advice)
        if key != input {
            rows = ConversationBlocks.make(conversation)
            key = input
        }
        return rows
    }
}

enum ConversationBlocks {
    /// Keep the latest complete pair visible while newer speech is still being recognized.
    static func pinned(_ blocks: [ConversationBlock], count: Int, preferTranslation: Bool) -> [ConversationBlock] {
        if preferTranslation {
            let completed = blocks.lazy.reversed().filter { $0.translation != nil }.prefix(count)
            if !completed.isEmpty { return Array(completed) }
        }
        return Array(blocks.suffix(count).reversed())
    }

    /// The displayed original uses exactly the same character range as its translation.
    static func make(_ conversation: Conversation) -> [ConversationBlock] {
        make(conversation, captionLimit: nil)
    }

    static func recentCaptions(_ conversation: Conversation) -> [ConversationBlock] {
        make(conversation, captionLimit: 12)
    }

    private static func make(_ conversation: Conversation, captionLimit: Int?) -> [ConversationBlock] {
        let transcript = conversation.transcript
        let kept = TranslationPolicy.retained(transcript: transcript, entries: conversation.translations ?? [])
        let translations = kept.entries.suffix(captionLimit ?? kept.entries.count)
        let spans = conversation.transcriptSpans ?? []
        var blocks: [ConversationBlock] = []
        var cursor = translations.first?.sourceStart ?? 0
        var firstSpan = 0
        for entry in translations {
            guard let end = entry.sourceEnd else { continue }
            var linked: [TranscriptSpan] = []
            if captionLimit == nil {
                // Both lists use ascending transcript offsets. A single span may
                // cover multiple translations, so advance only past finished spans.
                while firstSpan < spans.count && spans[firstSpan].end <= cursor { firstSpan += 1 }
                var i = firstSpan
                while i < spans.count && spans[i].start < end {
                    linked.append(spans[i])
                    i += 1
                }
            }
            blocks.append(ConversationBlock(id: "translation:\(entry.id)", ordinal: blocks.count + 1, start: cursor, end: end,
                                           text: entry.source, date: linked.last?.date,
                                           spans: linked, translation: entry))
            cursor = end
        }
        var stringIndex = kept.index
        var stringCursor = kept.cursor
        func slice(from start: Int, to end: Int) -> String {
            guard start >= stringCursor, end >= start,
                  let s = transcript.index(stringIndex, offsetBy: start - stringCursor, limitedBy: transcript.endIndex),
                  let e = transcript.index(s, offsetBy: end - start, limitedBy: transcript.endIndex) else {
                return String(transcript.dropFirst(start).prefix(max(0, end - start)))
            }
            stringIndex = e
            stringCursor = end
            return String(transcript[s..<e])
        }
        for span in spans.dropFirst(firstSpan) where span.end > cursor {
            if span.start > cursor {
                blocks.append(ConversationBlock(id: "gap:\(cursor)", ordinal: blocks.count + 1, start: cursor, end: span.start,
                                               text: slice(from: cursor, to: span.start), date: nil, spans: []))
            }
            let start = max(cursor, span.start)
            let text = slice(from: start, to: span.end)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            blocks.append(ConversationBlock(id: "span:\(span.id)", ordinal: blocks.count + 1, start: start, end: span.end,
                                           text: text, date: span.date, spans: [span]))
            cursor = span.end
        }
        let totalCount = stringCursor + transcript[stringIndex...].count
        if cursor < totalCount {
            let text = slice(from: cursor, to: totalCount)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(ConversationBlock(id: "gap:\(cursor)", ordinal: blocks.count + 1, start: cursor, end: totalCount,
                                               text: text, date: nil, spans: []))
            }
        }
        if let captionLimit {
            var recent = Array(blocks.suffix(captionLimit).reversed())
            if !recent.contains(where: { $0.translation != nil }),
               let completed = blocks.last(where: { $0.translation != nil }) {
                recent = [completed] + recent.prefix(captionLimit - 1)
            }
            return recent
        }
        for advice in conversation.advice {
            guard !ConversationLinks.spans(for: advice, in: conversation).isEmpty,
                  let end = advice.sourceEnd ?? advice.sourceSnapshot?.count,
                  let index = blocks.firstIndex(where: { $0.start < end && $0.end >= end }) else { continue }
            blocks[index].advice.append(advice)
        }
        return blocks
    }
}
