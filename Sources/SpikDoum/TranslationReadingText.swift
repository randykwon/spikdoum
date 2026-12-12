import SwiftUI
import NaturalLanguage

enum TranslationReading {
    static func repeatsSource(_ source: String, translation: String?) -> Bool {
        guard let translation, !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return source.split(whereSeparator: { $0.isWhitespace }) == translation.split(whereSeparator: { $0.isWhitespace })
    }

    /// Display-only breaks keep source offsets, copy and export independent of the layout.
    static func formatted(_ text: String) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.contains(where: { "가"..."힣" ~= $0 }), clean.contains(where: { ".!?。！？".contains($0) }) else { return clean }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.setLanguage(.korean)
        return clean.components(separatedBy: .newlines).map { line in
            tokenizer.string = line
            let sentences = tokenizer.tokens(for: line.startIndex..<line.endIndex).map {
                String(line[$0]).trimmingCharacters(in: .whitespaces)
            }
            return sentences.count > 1 ? sentences.joined(separator: "\n") : line
        }.joined(separator: "\n")
    }
}

struct TranslationReadingText: View {
    let text: String
    let size: CGFloat
    var compact = false
    var weight: Font.Weight = .medium

    var body: some View {
        Text(verbatim: TranslationReading.formatted(text))
            .font(.system(size: size, weight: weight))
            .lineSpacing(max(4, size * (compact ? 0.24 : 0.34)))
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}
