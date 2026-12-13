import Foundation
import SwiftUI

enum CueCardSpacingMode: String, CaseIterable, Identifiable, Sendable {
    case compact
    case comfortable
    case teleprompter

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return "촘촘하게"
        case .comfortable: return "보통 (권장)"
        case .teleprompter: return "프롬프터"
        }
    }

    var shortLabel: String {
        switch self {
        case .compact: return "촘촘"
        case .comfortable: return "보통"
        case .teleprompter: return "넓게"
        }
    }

    func lineSpacing(for fontSize: Double) -> CGFloat {
        switch self {
        case .compact: return max(1.5, CGFloat(fontSize) * 0.10)
        case .comfortable: return max(2.5, CGFloat(fontSize) * 0.16)
        case .teleprompter: return max(4.5, CGFloat(fontSize) * 0.26)
        }
    }

    var itemSpacing: CGFloat {
        switch self {
        case .compact: return 1
        case .comfortable: return 2
        case .teleprompter: return 5
        }
    }

    var rowVerticalPadding: CGFloat {
        switch self {
        case .compact: return 1.5
        case .comfortable: return 3
        case .teleprompter: return 5.5
        }
    }

    var cardPadding: CGFloat {
        switch self {
        case .compact: return 14
        case .comfortable: return 16
        case .teleprompter: return 20
        }
    }
}

enum CueCardLanguageFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case english
    case korean

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "전체"
        case .english: return "EN"
        case .korean: return "한"
        }
    }
}

enum CueCardScriptLanguage: String, Equatable, Sendable {
    case korean
    case english
    case neutral
}

struct CueCardMetaItem: Identifiable, Equatable, Sendable {
    var id: String
    var label: String
    var value: String
}

enum CueCardBlockKind: Equatable, Sendable {
    case sectionHeader(title: String, language: CueCardScriptLanguage)
    case cuePoint(
        numberBadge: String?,
        leadLabel: String?,
        text: String,
        language: CueCardScriptLanguage
    )
}

struct CueCardDisplayBlock: Identifiable, Equatable, Sendable {
    var id: String
    var kind: CueCardBlockKind
    var sourceLineIndex: Int? = nil

    var isCuePoint: Bool {
        if case .cuePoint = kind { return true }
        return false
    }

    var plainSpokenText: String? {
        switch kind {
        case .sectionHeader:
            return nil
        case .cuePoint(_, let lead, let text, _):
            if let lead, !lead.isEmpty { return "\(lead): \(text)" }
            return text
        }
    }
}

struct CueCardFormattedContent: Equatable, Sendable {
    var metadata: [CueCardMetaItem]
    var blocks: [CueCardDisplayBlock]
    var slidePreviewNotes: [String]
    var stageNotes: [String]
    var anticipatedQuestions: [String] = []
    var abbreviations: [String] = []
    var isBilingual: Bool
    var estimatedReadSeconds: Int

    func filteredBlocks(languageFilter: CueCardLanguageFilter) -> [CueCardDisplayBlock] {
        guard languageFilter != .all else { return blocks }

        var kept: [CueCardDisplayBlock] = []
        var pendingHeader: CueCardDisplayBlock? = nil

        func matches(_ lang: CueCardScriptLanguage) -> Bool {
            switch languageFilter {
            case .all: return true
            case .english: return lang == .english || lang == .neutral
            case .korean: return lang == .korean || lang == .neutral
            }
        }

        for block in blocks {
            switch block.kind {
            case .sectionHeader(_, let headerLang):
                // Only hold header if it isn't explicitly for the other language.
                let incompatible = (languageFilter == .english && headerLang == .korean)
                    || (languageFilter == .korean && headerLang == .english)
                pendingHeader = incompatible ? nil : block
            case .cuePoint(_, _, _, let lang):
                if matches(lang) {
                    if let header = pendingHeader {
                        kept.append(header)
                        pendingHeader = nil
                    }
                    kept.append(block)
                }
            }
        }
        return kept
    }
}

enum CueCardReadabilityFormatter {
    private static let metadataLabels: [String] = [
        "예상 배분 시간", "배분 시간", "예상 시간", "목표 시간", "발표 시간", "소요 시간",
        "estimated time", "allocated time", "target time", "duration", "time", "timing", "pace"
    ]

    private static let sectionKeywords: Set<String> = [
        "한국어", "한글", "국문", "한국어 대본", "한국어 스크립트", "한국어 발표 대본", "한국어 버전",
        "영어", "영문", "영어 대본", "영어 스크립트", "영어 발표 대본", "영어 버전",
        "english", "english script", "korean", "korean script", "script",
        "발표 대본", "대본", "스크립트", "핵심 메시지", "핵심 포인트", "핵심 요약", "요약",
        "전환", "전환 멘트", "오프닝", "클로징", "마무리", "강조", "주의", "데모", "시연",
        "opening", "transition", "key points", "key message", "takeaway", "takeaways",
        "summary", "closing", "demo", "q&a", "qa", "notes", "speaker notes"
    ]

    enum ReferenceKind: String, CaseIterable {
        case questions = "예상 질문"
        case abbreviations = "약어 설명"

        var pattern: String {
            switch self {
            case .questions:
                return #"(?:예상\s*(?:질문|질의응답|Q&A)|anticipated questions?|expected questions?|potential questions?|Q&A)(?:\s*및\s*답변)?(?:\s*\d+)?"#
            case .abbreviations:
                return #"(?:약어\s*설명|약어|abbreviations?|acronyms?)"#
            }
        }
    }

    static func referenceHeading(_ line: String) -> (ReferenceKind, String)? {
        let plain = line.replacingOccurrences(of: "**", with: "")
        for kind in ReferenceKind.allCases {
            let label = #"(?i)^(?:#{2,}\s*)?(?:\[|【)?\s*"# + kind.pattern
                + #"(?:\s*\|\s*"# + kind.pattern + #")?\s*(?:[\]】]\s*[:：]?|[:：]|$)\s*"#
            if let prefix = plain.range(of: label, options: .regularExpression) {
                return (kind, String(plain[prefix.upperBound...]))
            }
        }
        return nil
    }

    private struct ReferenceSections {
        var questions: [String] = []
        var abbreviations: [String] = []
        var active: ReferenceKind?
        var awaitingAnswer = false

        mutating func append(_ line: String, to kind: ReferenceKind) {
            switch kind {
            case .questions: questions.append(line)
            case .abbreviations: abbreviations.append(line)
            }
        }

        mutating func consume(_ line: String) -> Bool {
            if let (kind, payload) = referenceHeading(line) {
                active = payload.isEmpty ? kind : nil
                awaitingAnswer = kind == .questions && !payload.isEmpty
                if !payload.isEmpty { append(payload, to: kind) }
                return true
            }
            if awaitingAnswer {
                awaitingAnswer = false
                if line.range(of: #"(?i)^(?:\*\*)?(?:답변|예상 답변|모범 답변|A|Answer)\s*[.：:]"#, options: .regularExpression) != nil {
                    questions.append(line)
                    return true
                }
            }
            guard let kind = active else { return false }
            let heading = parseSectionHeader(line) ?? line
            if heading.components(separatedBy: "|").contains(where: {
                sectionKeywords.contains($0.trimmingCharacters(in: .whitespaces).lowercased())
            }) || line.hasPrefix("슬라이드 화면:") {
                active = nil
                return false
            }
            append(line, to: kind)
            return true
        }
    }

    static func format(_ card: PresentationCueCard) -> CueCardFormattedContent {
        var metadata: [CueCardMetaItem] = []
        var blocks: [CueCardDisplayBlock] = []
        var hasKorean = false
        var hasEnglish = false
        var activeSectionLang: CueCardScriptLanguage = .neutral

        var references = ReferenceSections()
        for (rawIdx, rawLine) in card.lines.enumerated() {
            let stripped = stripLeadingBullet(rawLine)
            guard !stripped.isEmpty else { continue }

            // 1. Metadata line (e.g. `예상 배분 시간: 0:45 (누적 0:45)`)
            if let meta = parseMetadataLine(stripped, index: rawIdx) {
                metadata.append(meta)
                continue
            }

            if references.consume(stripped) { continue }

            // 2. Section subheader line (e.g. `[English Script]`, `[한국어 대본]`, `핵심 포인트:`)
            if let headerTitle = parseSectionHeader(stripped) {
                let headerLang = detectHeaderLanguageHint(headerTitle)
                activeSectionLang = headerLang
                blocks.append(CueCardDisplayBlock(
                    id: "\(card.id)-hdr-\(rawIdx)",
                    kind: .sectionHeader(title: headerTitle, language: headerLang)
                ))
                continue
            }

            // 3. Spoken cue point (strip numbered prefix, detect inline lead label & script language)
            let (numBadge, afterNum) = extractNumberBadge(from: stripped)
            let (leadLabel, bodyText) = extractLeadLabel(from: afterNum)
            let detectedLang = detectScriptLanguage(bodyText.isEmpty ? afterNum : bodyText)
            let effectiveLang = detectedLang == .neutral ? activeSectionLang : detectedLang

            if effectiveLang == .korean { hasKorean = true }
            if effectiveLang == .english { hasEnglish = true }

            blocks.append(CueCardDisplayBlock(
                id: "\(card.id)-cue-\(rawIdx)",
                kind: .cuePoint(
                    numberBadge: numBadge,
                    leadLabel: leadLabel,
                    text: bodyText,
                    language: effectiveLang
                ),
                sourceLineIndex: rawIdx
            ))
        }

        var slidePreviewNotes: [String] = []
        var stageNotes: [String] = []
        references.active = nil
        references.awaitingAnswer = false
        for rawNote in card.nativeNotes {
            let trimmed = rawNote.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if references.consume(stripLeadingBullet(trimmed)) { continue }
            if trimmed.hasPrefix("슬라이드 화면:") {
                let payload = trimmed.dropFirst("슬라이드 화면:".count).trimmingCharacters(in: .whitespacesAndNewlines)
                if !payload.isEmpty { slidePreviewNotes.append(payload) }
            } else {
                stageNotes.append(trimmed)
            }
        }

        let estimatedSeconds = estimateReadingSeconds(blocks: blocks)

        return CueCardFormattedContent(
            metadata: metadata,
            blocks: blocks,
            slidePreviewNotes: slidePreviewNotes,
            stageNotes: stageNotes,
            anticipatedQuestions: references.questions,
            abbreviations: references.abbreviations,
            isBilingual: hasKorean && hasEnglish,
            estimatedReadSeconds: estimatedSeconds
        )
    }

    /// Strips leading markdown/PPT bullet prefixes (`- `, `• `, `● `, `▪ `, `* `), preserving `**bold**`.
    static func stripLeadingBullet(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while !s.isEmpty {
            if s.hasPrefix("**") { break }
            if let range = s.range(of: #"^(?:[-–—•●▪▫‣◦▸▹▶︎▶➤➔→*]|\[\s?\])\s+"#, options: .regularExpression) {
                s.removeSubrange(range)
                s = s.trimmingCharacters(in: .whitespaces)
            } else if s.hasPrefix("•") || s.hasPrefix("●") || s.hasPrefix("▪") || s.hasPrefix("▸") {
                s.removeFirst()
                s = s.trimmingCharacters(in: .whitespaces)
            } else {
                break
            }
        }
        return s
    }

    static func parseMetadataLine(_ line: String, index: Int) -> CueCardMetaItem? {
        let cleaned = line
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colonIdx = cleaned.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let label = String(cleaned[..<colonIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        let value = String(cleaned[cleaned.index(after: colonIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, !value.isEmpty, value.count <= 60 else { return nil }
        let lowerLabel = label.lowercased()
        if metadataLabels.contains(where: { lowerLabel == $0 || lowerLabel.contains($0) }) {
            return CueCardMetaItem(id: "meta-\(index)", label: label, value: value)
        }
        return nil
    }

    static func parseSectionHeader(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48 else { return nil }

        // `[English Script]`, `[한국어 대본]`, `【핵심 포인트】`
        if (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))
            || (trimmed.hasPrefix("【") && trimmed.hasSuffix("】")) {
            let inner = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty, !inner.contains("."), !inner.contains("?"), !inner.contains("!") {
                return inner
            }
        }

        // Bold-only short heading: `**핵심 메시지**`
        if trimmed.hasPrefix("**") && trimmed.hasSuffix("**") && trimmed.count > 4 {
            let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.contains("**"), inner.count <= 34, !inner.hasSuffix("."), !inner.hasSuffix("?"), !inner.hasSuffix("!") {
                return inner
            }
        }

        // Standalone label ending with colon: `한국어 대본:` or `English:`
        if trimmed.hasSuffix(":") || trimmed.hasSuffix("：") {
            let inner = String(trimmed.dropLast()).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty, inner.count <= 28 {
                let lower = inner.lowercased()
                if sectionKeywords.contains(lower) || inner.split(separator: " ").count <= 3 {
                    return inner
                }
            }
        }

        return nil
    }

    static func detectHeaderLanguageHint(_ header: String) -> CueCardScriptLanguage {
        let lower = header.lowercased()
        if lower.contains("english") || lower.contains("영어") || lower.contains("영문") || lower == "en" {
            return .english
        }
        if lower.contains("korean") || lower.contains("한국어") || lower.contains("한글") || lower.contains("국문") || lower == "ko" {
            return .korean
        }
        return .neutral
    }

    static func extractNumberBadge(from text: String) -> (badge: String?, remainder: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Circled numbers ①..⑩
        if let first = trimmed.first, let scalar = first.unicodeScalars.first,
           (0x2460...0x2473).contains(scalar.value) {
            let num = Int(scalar.value - 0x2460) + 1
            let rest = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return ("\(num)", rest) }
        }
        // `1. Foo` or `2) Foo`
        if let match = trimmed.range(of: #"^(\d{1,2})[\.\)]\s+"#, options: .regularExpression) {
            let prefix = String(trimmed[match])
            let digits = prefix.filter(\.isNumber)
            let rest = String(trimmed[match.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !digits.isEmpty, !rest.isEmpty {
                return (digits, rest)
            }
        }
        return (nil, trimmed)
    }

    static func extractLeadLabel(from text: String) -> (leadLabel: String?, body: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // `[핵심] 내용...` inline bracket prefix
        if trimmed.hasPrefix("["), let closeIdx = trimmed.firstIndex(of: "]") {
            let inner = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeIdx])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rest = String(trimmed[trimmed.index(after: closeIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty, inner.count <= 20, !rest.isEmpty {
                return (inner, rest)
            }
        }

        // Short `Label: Body` prefix (avoid splitting URLs like `https://` or time `10:30`)
        if let colonIdx = trimmed.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            let before = String(trimmed[..<colonIdx]).replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let afterStart = trimmed.index(after: colonIdx)
            let after = String(trimmed[afterStart...])
            let startsWithSpace = after.first?.isWhitespace == true || trimmed[colonIdx] == "："
            let body = after.trimmingCharacters(in: .whitespacesAndNewlines)
            if startsWithSpace,
               !before.isEmpty,
               before.count <= 18,
               !body.isEmpty,
               !before.lowercased().hasPrefix("http"),
               !before.allSatisfy(\.isNumber),
               !before.contains("."),
               !before.contains(",") {
                return (before, body)
            }
        }
        return (nil, trimmed)
    }

    static func detectScriptLanguage(_ text: String) -> CueCardScriptLanguage {
        var hangul = 0
        var latin = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) {
                hangul += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                latin += 1
            }
        }
        let total = hangul + latin
        guard total >= 3 else { return .neutral }
        let hangulRatio = Double(hangul) / Double(total)
        let latinRatio = Double(latin) / Double(total)
        if hangulRatio >= 0.30 { return .korean }
        if latinRatio >= 0.65 { return .english }
        return .neutral
    }

    static func estimateReadingSeconds(blocks: [CueCardDisplayBlock]) -> Int {
        var totalSeconds: Double = 0
        for block in blocks {
            guard case .cuePoint(_, _, let text, let lang) = block.kind else { continue }
            let clean = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if lang == .korean {
                let chars = clean.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
                totalSeconds += Double(chars) / 4.6 // ~275 chars/min comfortable presentation pace
            } else {
                let words = clean.split(whereSeparator: { $0.isWhitespace }).count
                totalSeconds += Double(words) / 2.2 // ~132 WPM comfortable presentation pace
            }
        }
        return Int(totalSeconds.rounded())
    }

    /// Builds a rich `AttributedString` supporting `**bold**`, `*italic*`, `` `code` ``,
    /// optional visual emphasis on key numbers/metrics (`35%`, `2.5x`, `$1.2M`, `3배`),
    /// and word-by-word underlines for spoken words matched against the presenter's speech corpus.
    static func styledAttributedText(
        _ text: String,
        fontSize: Double,
        highlightMetrics: Bool,
        accentColor: Color,
        spokenCorpus: CueCardSpeechTracker.PreparedCorpus? = nil,
        liveInterimCorpus: CueCardSpeechTracker.PreparedCorpus? = nil,
        spokenUnderlineColor: Color = .green
    ) -> AttributedString {
        var attr: AttributedString
        if let parsed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            attr = parsed
        } else {
            attr = AttributedString(text)
        }

        // Enhance markdown-bold / inline-code runs with crisp visual contrast.
        for run in attr.runs {
            let range = run.range
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.stronglyEmphasized) {
                    attr[range].foregroundColor = accentColor
                    attr[range].backgroundColor = accentColor.opacity(0.10)
                }
                if intent.contains(.code) {
                    attr[range].font = .system(size: max(12, fontSize - 1), weight: .semibold, design: .monospaced)
                    attr[range].backgroundColor = Color.secondary.opacity(0.14)
                }
            }
        }

        let plain = String(attr.characters)

        if highlightMetrics {
            let pattern = #"(?:[$₩€£]\s?\d[\d,\.]*(?:\s?[KMBkmb억만조])?|\b\d[\d,\.]*%|\b\d[\d,\.]*\s?(?:배|초|분|시간|명|건|개|억원|만원|달러)|\b\d[\d,\.]*\s?(?:x|X|ms|sec|K|M|B)\b|\bQ[1-4]\b)"#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let nsRange = NSRange(plain.startIndex..., in: plain)
                for match in regex.matches(in: plain, range: nsRange) {
                    guard let strRange = Range(match.range, in: plain),
                          let attrStart = AttributedString.Index(strRange.lowerBound, within: attr),
                          let attrEnd = AttributedString.Index(strRange.upperBound, within: attr) else {
                        continue
                    }
                    let attrRange = attrStart..<attrEnd
                    attr[attrRange].font = .system(size: fontSize, weight: .bold)
                    attr[attrRange].foregroundColor = accentColor
                    attr[attrRange].backgroundColor = accentColor.opacity(0.10)
                }
            }
        }

        if spokenCorpus != nil || liveInterimCorpus != nil {
            let spokenRanges = CueCardSpeechTracker.spokenWordRanges(
                in: plain,
                corpus: spokenCorpus,
                liveInterimCorpus: liveInterimCorpus
            )
            let underline = Text.LineStyle(pattern: .solid, color: spokenUnderlineColor)
            for strRange in spokenRanges {
                guard let attrStart = AttributedString.Index(strRange.lowerBound, within: attr),
                      let attrEnd = AttributedString.Index(strRange.upperBound, within: attr) else {
                    continue
                }
                attr[attrStart..<attrEnd].underlineStyle = underline
            }
        }

        return attr
    }

    private static let metricHighlightPattern = #"(?:[$₩€£]\s?\d[\d,\.]*(?:\s?[KMBkmb억만조])?|\b\d[\d,\.]*%|\b\d[\d,\.]*\s?(?:배|초|분|시간|명|건|개|억원|만원|달러)|\b\d[\d,\.]*\s?(?:x|X|ms|sec|K|M|B)\b|\bQ[1-4]\b)"#

    /// Extracts concise highlight summaries for upcoming slides so presenters can anticipate
    /// transitions, key metrics, and talking points ahead of time.
    static func upcomingHighlights(
        cards: [PresentationCueCard],
        after activeIndex: Int,
        limit: Int = 4,
        maxBulletsPerSlide: Int = 3,
        languageFilter: CueCardLanguageFilter = .all
    ) -> [CueCardUpcomingHighlight] {
        let start = activeIndex + 1
        guard start < cards.count, limit > 0 else { return [] }
        let end = min(cards.count, start + limit)
        var results: [CueCardUpcomingHighlight] = []

        for idx in start..<end {
            let card = cards[idx]
            let formatted = format(card)
            let filterToUse = formatted.isBilingual ? languageFilter : .all
            let blocks = formatted.filteredBlocks(languageFilter: filterToUse)
            let cuePoints = blocks.compactMap { block -> (score: Int, order: Int, text: String)? in
                guard case .cuePoint(_, let lead, let text, _) = block.kind else { return nil }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let combined = (lead.map { "\($0): \(trimmed)" } ?? trimmed)
                var score = 0
                if trimmed.contains("**") { score += 4 }
                if lead != nil { score += 3 }
                if !extractMetrics(from: trimmed).isEmpty { score += 3 }
                return (score, 0, combined)
            }

            // Always anchor on the first cue point for smooth transition context,
            // then pick the highest-signal remaining points while preserving slide order.
            var chosenIndices: [Int] = []
            if !cuePoints.isEmpty {
                chosenIndices.append(0)
                if cuePoints.count > 1 && maxBulletsPerSlide > 1 {
                    let restRanked = (1..<cuePoints.count).sorted { lhs, rhs in
                        if cuePoints[lhs].score != cuePoints[rhs].score {
                            return cuePoints[lhs].score > cuePoints[rhs].score
                        }
                        return lhs < rhs
                    }
                    chosenIndices.append(contentsOf: restRanked.prefix(maxBulletsPerSlide - 1))
                    chosenIndices.sort()
                }
            }
            let highlights = chosenIndices.map { cuePoints[$0].text }

            // Collect up to 3 unique standout metrics from this slide's highlights/body.
            var metrics: [String] = []
            var seenMetrics = Set<String>()
            for point in cuePoints {
                for m in extractMetrics(from: point.text) where seenMetrics.insert(m).inserted {
                    metrics.append(m)
                    if metrics.count >= 3 { break }
                }
                if metrics.count >= 3 { break }
            }

            results.append(CueCardUpcomingHighlight(
                id: card.id,
                cardIndex: card.index,
                offsetFromCurrent: idx - activeIndex,
                title: card.title,
                plannedMinutes: card.plannedMinutes,
                highlights: highlights,
                keyMetrics: metrics,
                stageHint: formatted.stageNotes.first,
                totalCueCount: cuePoints.count
            ))
        }
        return results
    }

    static func extractMetrics(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: metricHighlightPattern) else { return [] }
        let nsRange = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: nsRange).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]).trimmingCharacters(in: .whitespaces) }
        }
    }
}

struct CueCardUpcomingHighlight: Identifiable, Equatable, Sendable {
    var id: String
    var cardIndex: Int
    var offsetFromCurrent: Int
    var title: String
    var plannedMinutes: Double?
    var highlights: [String]
    var keyMetrics: [String]
    var stageHint: String?
    var totalCueCount: Int
}

/// Isolated leaf view that renders a single cue-card script line with real-time word-by-word underlines
/// for every word the presenter has spoken (including live streaming interim STT hypotheses),
/// without causing parent workspace views to re-render on interim caption updates.
struct CueCardSpokenLineText: View {
    @ObservedObject var liveSTT: LiveSTTDisplayStore
    let leadLabel: String?
    let text: String
    let fontSize: Double
    let lineSpacing: CGFloat
    let highlightMetrics: Bool
    let accentColor: Color
    let isMentioned: Bool
    let isActive: Bool
    let spokenCorpus: CueCardSpeechTracker.PreparedCorpus?
    let includeLiveInterim: Bool
    var selectable: Bool = true

    private var liveInterimCorpus: CueCardSpeechTracker.PreparedCorpus? {
        guard includeLiveInterim,
              spokenCorpus != nil,
              liveSTT.sourceTag != "Mac 재생음" else { return nil }
        let raw = liveSTT.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        return CueCardSpeechTracker.prepareCorpus(raw)
    }

    private var combinedAttributed: AttributedString {
        let interim = liveInterimCorpus
        let underlineColor: Color = isMentioned ? Color.green.opacity(0.65) : Color.green
        var result = AttributedString()
        if let leadLabel, !leadLabel.isEmpty {
            var prefix = AttributedString("\(leadLabel): ")
            prefix.font = .system(size: fontSize, weight: .bold)
            prefix.foregroundColor = accentColor
            if spokenCorpus != nil || interim != nil {
                let plainLead = String(prefix.characters)
                let underline = Text.LineStyle(pattern: .solid, color: underlineColor)
                for strRange in CueCardSpeechTracker.spokenWordRanges(in: plainLead, corpus: spokenCorpus, liveInterimCorpus: interim) {
                    if let start = AttributedString.Index(strRange.lowerBound, within: prefix),
                       let end = AttributedString.Index(strRange.upperBound, within: prefix) {
                        prefix[start..<end].underlineStyle = underline
                    }
                }
            }
            result.append(prefix)
        }
        result.append(CueCardReadabilityFormatter.styledAttributedText(
            text,
            fontSize: fontSize,
            highlightMetrics: highlightMetrics,
            accentColor: accentColor,
            spokenCorpus: spokenCorpus,
            liveInterimCorpus: interim,
            spokenUnderlineColor: underlineColor
        ))
        return result
    }

    var body: some View {
        let base = Text(combinedAttributed)
            .font(.system(size: fontSize, weight: isMentioned ? .regular : (isActive ? .semibold : .medium)))
            .foregroundStyle(isMentioned ? .secondary : .primary)
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

        if selectable {
            base.textSelection(.enabled)
        } else {
            base
        }
    }
}

/// Pure, non-observing leaf view for card-unit cue card lines.
/// Unlike `CueCardSpokenLineText`, this view does NOT subscribe to `LiveSTTDisplayStore`,
/// preventing 10-25 cue-card rows from rebuilding `AttributedString` on every 200ms STT interim tick.
struct CueCardStaticLineText: View {
    let leadLabel: String?
    let text: String
    let fontSize: Double
    let lineSpacing: CGFloat
    let highlightMetrics: Bool
    let accentColor: Color
    let isActive: Bool
    var selectable: Bool = true

    private var combinedAttributed: AttributedString {
        var result = AttributedString()
        if let leadLabel, !leadLabel.isEmpty {
            var prefix = AttributedString("\(leadLabel): ")
            prefix.font = .system(size: fontSize, weight: .bold)
            prefix.foregroundColor = accentColor
            result.append(prefix)
        }
        result.append(CueCardReadabilityFormatter.styledAttributedText(
            text,
            fontSize: fontSize,
            highlightMetrics: highlightMetrics,
            accentColor: accentColor
        ))
        return result
    }

    var body: some View {
        let base = Text(combinedAttributed)
            .font(.system(size: fontSize, weight: isActive ? .semibold : .medium))
            .foregroundStyle(.primary)
            .lineSpacing(lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

        if selectable {
            base.textSelection(.enabled)
        } else {
            base
        }
    }
}
