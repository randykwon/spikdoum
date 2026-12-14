import Foundation

struct DuplexTranscript {
    struct Part { var id: UUID = UUID(); var source: String; var start: Int; var text: String }
    private var snapshots: [String: String] = [:]
    private var parts: [Part] = []
    private(set) var rendered = ""
    mutating func update(source: String, text: String) -> String {
        let old = snapshots[source] ?? ""
        guard old != text else { return rendered }
        // Most recognizer callbacks only extend the previous source snapshot.
        // Use the slower character comparison for revisions or changed grapheme boundaries.
        if text.utf8.starts(with: old.utf8),
           let boundary = String.Index(text.utf8.index(text.utf8.startIndex, offsetBy: old.utf8.count), within: text) {
            let added = String(text[boundary...])
            if parts.last?.source == source {
                parts[parts.count - 1].text += added
                rendered += added
            } else {
                let last = latestPart(for: source)
                let start = last.map { $0.start + $0.text.count } ?? 0
                parts.append(Part(source: source, start: start, text: added))
                if !rendered.isEmpty { rendered += "\n" }
                rendered += "[\(source)] \(added)"
            }
            snapshots[source] = text
            return rendered
        }
        let common = zip(old, text).prefix { $0 == $1 }.count
        parts = parts.compactMap { part in
            guard part.source == source else { return part }
            guard part.start < common else { return nil }
            var retained = part
            retained.text = String(part.text.prefix(common - part.start))
            return retained.text.isEmpty ? nil : retained
        }
        let added = String(text.dropFirst(common))
        if !added.isEmpty {
            if let last = parts.last, last.source == source, last.start + last.text.count == common {
                parts[parts.count - 1].text += added
            } else { parts.append(Part(source: source, start: common, text: added)) }
        }
        snapshots[source] = text
        rendered = parts.map { "[\($0.source)] \($0.text)" }.joined(separator: "\n")
        return rendered
    }
    func latestPart(for source: String) -> Part? {
        parts.last(where: { $0.source == source })
    }
    var lastPart: Part? {
        parts.last
    }
}
