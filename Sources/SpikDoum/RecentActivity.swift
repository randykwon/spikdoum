import Foundation

struct TranscriptSpan: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var start: Int
    var text: String
    var end: Int { start + text.count }
}
enum RecentActivity {
    static func update(old: String, new: String, spans: [TranscriptSpan], at date: Date) -> [TranscriptSpan] {
        guard old != new else { return spans }
        // O(1) append fast-path (95%+ of live STT updates): avoids O(N) character zip & rebuilding all spans.
        if !old.isEmpty && new.hasPrefix(old) {
            let oldCount = old.count
            let appended = String(new.dropFirst(oldCount))
            guard !appended.isEmpty else { return spans }
            var kept = spans
            if let last = kept.last, last.end == oldCount, date.timeIntervalSince(last.date) <= 8, last.text.count + appended.count <= 220 {
                kept[kept.count - 1].text += appended
                kept[kept.count - 1].date = date
            } else {
                kept.append(TranscriptSpan(date: date, start: oldCount, text: appended))
            }
            return kept
        }
        let common = zip(old, new).prefix { $0 == $1 }.count
        var kept = spans.compactMap { span -> TranscriptSpan? in
            guard span.start < common else { return nil }
            var copy = span
            copy.text = String(span.text.prefix(common - span.start))
            return copy.text.isEmpty ? nil : copy
        }
        let appended = String(new.dropFirst(common))
        if !appended.isEmpty {
            if let last = kept.last, last.end == common, date.timeIntervalSince(last.date) <= 8, last.text.count + appended.count <= 220 {
                kept[kept.count - 1].text += appended
                kept[kept.count - 1].date = date
            } else { kept.append(TranscriptSpan(date: date, start: common, text: appended)) }
        }
        return kept
    }
    // Each translation used to scan every span and re-validate the whole transcript
    // prefix even when no row was selected. Walk sorted source ranges once per refresh.
    static func visibleTranslations(in conversation: Conversation, cutoff: Date?, selectedID: UUID?) -> [TranslationEntry] {
        let entries = conversation.translations ?? []
        guard let cutoff else { return entries }
        let spans = conversation.transcriptSpans ?? []
        let selected = selectedID.flatMap { id in spans.first { $0.id == id } }
        var cursor = 0
        var previousEnd = 0
        return entries.filter { entry in
            guard let start = entry.sourceStart, let end = entry.sourceEnd else {
                return (entry.date ?? .distantPast) >= cutoff
            }
            if end < previousEnd { cursor = 0 }
            previousEnd = end
            while cursor < spans.count && spans[cursor].start < end { cursor += 1 }
            let date = cursor > 0 && spans[cursor - 1].end > start ? spans[cursor - 1].date : entry.date
            if (date ?? .distantPast) >= cutoff { return true }
            guard let selected, selected.start < end, selected.end > start else { return false }
            return ConversationLinks.spans(for: entry, in: conversation).contains { $0.id == selected.id }
        }
    }

    static func sourceDate(for entry: TranslationEntry, spans: [TranscriptSpan]) -> Date? {
        guard let start = entry.sourceStart, let end = entry.sourceEnd else { return entry.date }
        return spans.last { $0.start < end && $0.end > start }?.date ?? entry.date
    }
}
