import Foundation

enum CuePointCoverageStatus: String, Equatable, Sendable {
    case unmentioned
    case partial
    case mentioned
}

struct CuePointCoverageResult: Equatable, Sendable {
    var cueKey: String
    var status: CuePointCoverageStatus
    var matchedKeywordCount: Int
    var totalKeywordCount: Int
    var isManualOverride: Bool
    var matchedAt: Date?

    var progressRatio: Double {
        guard totalKeywordCount > 0 else { return status == .mentioned ? 1.0 : 0.0 }
        return min(1.0, Double(matchedKeywordCount) / Double(totalKeywordCount))
    }
}

struct CueCardCoverageSummary: Equatable, Sendable {
    var cardCueKey: String = ""
    var totalPoints: Int
    var mentionedCount: Int
    var partialCount: Int
    var unmentionedCount: Int
    var byBlockID: [String: CuePointCoverageResult]
    var cardStatus: CuePointCoverageStatus = .unmentioned
    var isCardManualOverride: Bool = false
    var cardMatchedAt: Date? = nil

    var remainingCount: Int {
        unmentionedCount + partialCount
    }

    var isFullyCovered: Bool {
        totalPoints > 0 && unmentionedCount == 0 && partialCount == 0
    }

    /// Card-unit mentioned flag used by cue cards, HUD, and flow map.
    var isCardMentioned: Bool {
        cardStatus == .mentioned
    }

    var completionRatio: Double {
        guard totalPoints > 0 else { return 0 }
        return Double(mentionedCount) / Double(totalPoints)
    }

    /// Card-unit visual progress ratio (1.0 when card is marked mentioned, 0.0 when unmentioned).
    var cardProgressRatio: Double {
        switch cardStatus {
        case .mentioned:
            return 1.0
        case .unmentioned:
            return 0.0
        case .partial:
            guard totalPoints > 0 else { return 0.5 }
            let weighted = (Double(mentionedCount) + 0.5 * Double(partialCount)) / Double(totalPoints)
            return min(0.95, max(0.15, weighted))
        }
    }

    /// Filters display blocks to keep only unmentioned/in-progress points and their relevant section headers.
    func unmentionedBlocks(from blocks: [CueCardDisplayBlock]) -> [CueCardDisplayBlock] {
        var kept: [CueCardDisplayBlock] = []
        var pendingHeader: CueCardDisplayBlock? = nil
        for block in blocks {
            switch block.kind {
            case .sectionHeader:
                pendingHeader = block
            case .cuePoint:
                let status = byBlockID[block.id]?.status ?? .unmentioned
                if status != .mentioned {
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

/// Real-time multilingual matcher that listens to the presenter's speech (plus live translations)
/// and tracks which presentation cue-card points have been mentioned vs. still unmentioned.
enum CueCardSpeechTracker {
    private static let englishStopwords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "from", "have", "has", "had",
        "will", "would", "could", "should", "can", "may", "might", "must",
        "you", "your", "yours", "our", "ours", "their", "theirs", "they", "them",
        "she", "her", "his", "him", "its", "are", "was", "were", "been", "being",
        "into", "onto", "about", "over", "under", "through", "between", "after", "before",
        "here", "there", "where", "when", "what", "which", "who", "whom", "how", "why",
        "just", "very", "also", "too", "only", "even", "still", "more", "most", "some",
        "any", "all", "each", "every", "both", "many", "much", "such", "than", "then",
        "not", "but", "yet", "nor", "because", "while", "during", "until", "since",
        "let", "lets", "now", "today", "really", "actually", "basically", "well",
        "going", "gonna", "wanna", "want", "need", "like", "make", "made", "take", "took",
        "show", "look", "see", "talk", "tell", "say", "said", "walk", "move", "next",
        "thank", "thanks", "everyone", "everybody", "please", "okay", "right", "yeah"
    ]

    private static let shortEnglishFunctionWords: Set<String> = [
        "a", "an", "am", "as", "at", "be", "by", "do", "go", "he", "i",
        "if", "in", "is", "it", "me", "my", "no", "of", "on", "or", "so",
        "to", "up", "us", "we"
    ]

    private static let koreanStopwords: Set<String> = [
        "그리고", "그래서", "하지만", "그러나", "또한", "게다가", "따라서", "즉",
        "이번", "오늘", "지금", "현재", "여기", "저기", "우리", "저희", "여러분",
        "매우", "정말", "아주", "가장", "더욱", "크게", "많이", "함께", "직접", "바로",
        "통해", "대한", "위해", "관한", "따른", "있는", "없는", "하는", "되는", "같은",
        "이런", "저런", "그런", "어떤", "모든", "각각", "부분", "경우", "정도", "내용",
        "말씀", "설명", "발표", "다음", "먼저", "마지막", "감사", "합니다", "입니다", "있습니다"
    ]

    /// Common Korean trailing particles / polite endings sorted longest-first for suffix stripping.
    private static let koreanSuffixes: [String] = [
        "였습니다", "했습니다", "하겠습니다", "되었습니다", "있습니다", "없습니다", "드립니다", "보겠습니다",
        "입니다", "합니다", "됩니다", "합니다", "였어요", "했어요", "됐어요", "있어요", "없어요", "드려요",
        "에서는", "으로는", "에서도", "으로도", "까지는", "부터는", "에게는", "한테는", "이라는", "라고는",
        "에서", "으로", "까지", "부터", "에게", "한테", "보다", "처럼", "만큼", "하고", "하여", "해서",
        "하는", "되는", "했던", "됐던", "이면", "라면", "이나", "거나", "지만", "는데", "으며", "면서",
        "은", "는", "이", "가", "을", "를", "의", "에", "로", "와", "과", "도", "만", "께", "야", "요"
    ]

    private static let spokenNumberWords: [(String, String)] = [
        ("ninety", "90"), ("eighty", "80"), ("seventy", "70"), ("sixty", "60"),
        ("fifty", "50"), ("forty", "40"), ("thirty", "30"), ("twenty", "20"),
        ("nineteen", "19"), ("eighteen", "18"), ("seventeen", "17"), ("sixteen", "16"),
        ("fifteen", "15"), ("fourteen", "14"), ("thirteen", "13"), ("twelve", "12"), ("eleven", "11"),
        ("ten", "10"), ("nine", "9"), ("eight", "8"), ("seven", "7"), ("six", "6"),
        ("five", "5"), ("four", "4"), ("three", "3"), ("two", "2"), ("one", "1"), ("zero", "0")
    ]

    /// Stable card-unit key for card-level mentioned tracking and manual toggle overrides.
    static func cardCueKey(cardID: String) -> String {
        "\(cardID)::__card__"
    }

    static func cardCueKey(for card: PresentationCueCard) -> String {
        cardCueKey(cardID: card.id)
    }

    /// Stable content key for a cue point within a card so overrides/history survive minor edits.
    static func cueKey(cardID: String, block: CueCardDisplayBlock) -> String {
        let raw = block.plainSpokenText ?? block.id
        let normalized = raw
            .lowercased()
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let fp = PresentationSession.notesFingerprint(normalized)
        return "\(cardID)::\(fp)"
    }

    /// Collects only the presenter's spoken corpus (mic / untagged spans + live interim + presenter translations),
    /// deliberately excluding `[Mac 재생음]` audience speech so audience remarks never falsely check off presenter cues.
    static func presenterSpokenCorpus(
        transcript: String,
        spans: [TranscriptSpan]?,
        translations: [TranslationEntry]?,
        liveInterim: String? = nil
    ) -> String {
        var parts: [String] = []

        if let spans, !spans.isEmpty {
            for span in spans {
                let trimmed = span.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if trimmed.hasPrefix("[Mac 재생음]") { continue }
                let cleaned = TranslationPolicy.displayText(strippingSourceTag: trimmed)
                if !cleaned.isEmpty { parts.append(cleaned) }
            }
        } else if !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = transcript.components(separatedBy: .newlines)
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("[Mac 재생음]") else { continue }
                parts.append(TranslationPolicy.displayText(strippingSourceTag: trimmed))
            }
        }

        if let interim = liveInterim?.trimmingCharacters(in: .whitespacesAndNewlines),
           !interim.isEmpty,
           !interim.hasPrefix("[Mac 재생음]") {
            parts.append(TranslationPolicy.displayText(strippingSourceTag: interim))
        }

        if let translations {
            for entry in translations {
                if TranslationPolicy.sourceTag(of: entry.source) == "Mac 재생음" { continue }
                let translated = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
                if !translated.isEmpty { parts.append(translated) }
            }
        }

        return parts.joined(separator: " ")
    }

    struct PreparedCorpus: Sendable {
        let wordSet: Set<String>
        let stemmedEnglishSet: Set<String>
        let koreanStems: Set<String>
        let compactLower: String
        let isEmpty: Bool
    }

    static func prepareCorpus(_ rawText: String) -> PreparedCorpus {
        let normalized = normalizeNumbers(rawText.lowercased())
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return PreparedCorpus(wordSet: [], stemmedEnglishSet: [], koreanStems: [], compactLower: "", isEmpty: true)
        }

        var wordSet = Set<String>()
        var stemmedEnglish = Set<String>()
        var koreanStems = Set<String>()

        for token in rawTokens(from: normalized) {
            wordSet.insert(token)
            if containsHangul(token) {
                let stem = stripKoreanSuffix(token)
                if stem.count >= 2 { koreanStems.insert(stem) }
                if token.count >= 2 { koreanStems.insert(token) }
            } else if token.allSatisfy({ $0.isASCII && $0.isLetter }) {
                let stem = stemEnglish(token)
                if stem.count >= 3 { stemmedEnglish.insert(stem) }
            }
        }

        let compact = String(normalized.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == "%"
        })

        return PreparedCorpus(
            wordSet: wordSet,
            stemmedEnglishSet: stemmedEnglish,
            koreanStems: koreanStems,
            compactLower: compact,
            isEmpty: compact.isEmpty
        )
    }

    /// Evaluates coverage for every cue point on a formatted card.
    static func evaluate(
        card: PresentationCueCard,
        formatted: CueCardFormattedContent? = nil,
        corpus: PreparedCorpus,
        autoMentioned: [String: Date],
        manualOverrides: [String: Bool]
    ) -> CueCardCoverageSummary {
        let content = formatted ?? CueCardReadabilityFormatter.format(card)
        var byBlockID: [String: CuePointCoverageResult] = [:]
        var total = 0
        var mentioned = 0
        var partial = 0
        var unmentioned = 0

        for block in content.blocks where block.isCuePoint {
            total += 1
            let key = cueKey(cardID: card.id, block: block)
            let result = evaluateCueBlock(
                block: block,
                cueKey: key,
                corpus: corpus,
                persistedMatchedAt: autoMentioned[key],
                manualOverride: manualOverrides[key]
            )
            byBlockID[block.id] = result
            switch result.status {
            case .mentioned: mentioned += 1
            case .partial: partial += 1
            case .unmentioned: unmentioned += 1
            }
        }

        let cardKey = cardCueKey(cardID: card.id)
        let cardEval = evaluateCardStatus(
            card: card,
            formatted: content,
            byBlockID: byBlockID,
            totalPoints: total,
            mentionedCount: mentioned,
            partialCount: partial,
            corpus: corpus,
            persistedCardMatchedAt: autoMentioned[cardKey],
            manualCardOverride: manualOverrides[cardKey]
        )

        return CueCardCoverageSummary(
            cardCueKey: cardKey,
            totalPoints: total,
            mentionedCount: mentioned,
            partialCount: partial,
            unmentionedCount: unmentioned,
            byBlockID: byBlockID,
            cardStatus: cardEval.status,
            isCardManualOverride: cardEval.isManualOverride,
            cardMatchedAt: cardEval.matchedAt
        )
    }

    /// Scans all cards in a presentation session and returns newly auto-detected cue keys (both point & card-unit keys).
    static func detectNewlyMentionedCueKeys(
        cards: [PresentationCueCard],
        corpus: PreparedCorpus,
        existingAutoMentioned: [String: Date],
        manualOverrides: [String: Bool],
        at date: Date = Date()
    ) -> [String: Date] {
        guard !corpus.isEmpty else { return [:] }
        var newlyMatched: [String: Date] = [:]

        for card in cards {
            let content = CueCardReadabilityFormatter.format(card)
            var byBlockID: [String: CuePointCoverageResult] = [:]
            var total = 0
            var mentioned = 0
            var partial = 0

            for block in content.blocks where block.isCuePoint {
                total += 1
                let key = cueKey(cardID: card.id, block: block)
                let result = evaluateCueBlock(
                    block: block,
                    cueKey: key,
                    corpus: corpus,
                    persistedMatchedAt: existingAutoMentioned[key],
                    manualOverride: manualOverrides[key]
                )
                byBlockID[block.id] = result
                switch result.status {
                case .mentioned:
                    mentioned += 1
                    if manualOverrides[key] == nil && existingAutoMentioned[key] == nil {
                        newlyMatched[key] = date
                    }
                case .partial:
                    partial += 1
                case .unmentioned:
                    break
                }
            }

            let cardKey = cardCueKey(cardID: card.id)
            if manualOverrides[cardKey] == nil && existingAutoMentioned[cardKey] == nil {
                let cardEval = evaluateCardStatus(
                    card: card,
                    formatted: content,
                    byBlockID: byBlockID,
                    totalPoints: total,
                    mentionedCount: mentioned,
                    partialCount: partial,
                    corpus: corpus,
                    persistedCardMatchedAt: nil,
                    manualCardOverride: nil
                )
                if cardEval.status == .mentioned {
                    newlyMatched[cardKey] = date
                }
            }
        }
        return newlyMatched
    }

    private static func evaluateCardStatus(
        card: PresentationCueCard,
        formatted: CueCardFormattedContent,
        byBlockID: [String: CuePointCoverageResult],
        totalPoints: Int,
        mentionedCount: Int,
        partialCount: Int,
        corpus: PreparedCorpus,
        persistedCardMatchedAt: Date?,
        manualCardOverride: Bool?
    ) -> (status: CuePointCoverageStatus, isManualOverride: Bool, matchedAt: Date?) {
        if let manualCardOverride {
            return (
                status: manualCardOverride ? .mentioned : .unmentioned,
                isManualOverride: true,
                matchedAt: manualCardOverride ? (persistedCardMatchedAt ?? Date()) : nil
            )
        }

        if let persistedCardMatchedAt {
            return (status: .mentioned, isManualOverride: false, matchedAt: persistedCardMatchedAt)
        }

        if totalPoints == 0 {
            guard !corpus.isEmpty else { return (.unmentioned, false, nil) }
            let titleKeywords = extractCueKeywords(from: card.title)
            guard titleKeywords.count >= 2 else { return (.unmentioned, false, nil) }
            let matched = titleKeywords.filter { isKeywordMatched($0, in: corpus) }.count
            let ratio = Double(matched) / Double(titleKeywords.count)
            if matched >= 2 && ratio >= 0.65 {
                return (.mentioned, false, Date())
            }
            if matched >= 1 {
                return (.partial, false, nil)
            }
            return (.unmentioned, false, nil)
        }

        // All cue points covered -> card mentioned
        if mentionedCount == totalPoints && partialCount == 0 {
            return (.mentioned, false, Date())
        }

        // Bilingual card: finishing all cue points in either language counts as mentioning the card.
        if formatted.isBilingual {
            let englishBlocks = formatted.blocks.filter {
                if case .cuePoint(_, _, _, let lang) = $0.kind { return lang == .english }
                return false
            }
            let koreanBlocks = formatted.blocks.filter {
                if case .cuePoint(_, _, _, let lang) = $0.kind { return lang == .korean }
                return false
            }
            let allEnglishMentioned = !englishBlocks.isEmpty && englishBlocks.allSatisfy { byBlockID[$0.id]?.status == .mentioned }
            let allKoreanMentioned = !koreanBlocks.isEmpty && koreanBlocks.allSatisfy { byBlockID[$0.id]?.status == .mentioned }
            if allEnglishMentioned || allKoreanMentioned {
                return (.mentioned, false, Date())
            }
        }

        // Card-level threshold: once the presenter has covered the majority of the card's cue points (>= 65% weighted)
        let weightedRatio = (Double(mentionedCount) + 0.5 * Double(partialCount)) / Double(totalPoints)
        if totalPoints >= 2 && mentionedCount >= 1 && weightedRatio >= 0.65 {
            return (.mentioned, false, Date())
        }

        if mentionedCount > 0 || partialCount > 0 {
            return (.partial, false, nil)
        }

        return (.unmentioned, false, nil)
    }

    static func evaluateCueBlock(
        block: CueCardDisplayBlock,
        cueKey: String,
        corpus: PreparedCorpus,
        persistedMatchedAt: Date?,
        manualOverride: Bool?
    ) -> CuePointCoverageResult {
        let keywords = extractCueKeywords(from: block.plainSpokenText ?? "")

        if let manualOverride {
            return CuePointCoverageResult(
                cueKey: cueKey,
                status: manualOverride ? .mentioned : .unmentioned,
                matchedKeywordCount: manualOverride ? keywords.count : 0,
                totalKeywordCount: keywords.count,
                isManualOverride: true,
                matchedAt: manualOverride ? (persistedMatchedAt ?? Date()) : nil
            )
        }

        if let persistedMatchedAt {
            return CuePointCoverageResult(
                cueKey: cueKey,
                status: .mentioned,
                matchedKeywordCount: keywords.count,
                totalKeywordCount: keywords.count,
                isManualOverride: false,
                matchedAt: persistedMatchedAt
            )
        }

        guard !corpus.isEmpty, !keywords.isEmpty else {
            return CuePointCoverageResult(
                cueKey: cueKey,
                status: .unmentioned,
                matchedKeywordCount: 0,
                totalKeywordCount: keywords.count,
                isManualOverride: false,
                matchedAt: nil
            )
        }

        var matched = 0
        for kw in keywords {
            if isKeywordMatched(kw, in: corpus) {
                matched += 1
            }
        }

        let total = keywords.count
        let ratio = Double(matched) / Double(total)

        // Direct compact phrase match catches short exact quotes cleanly.
        let compactCue = String(
            normalizeNumbers((block.plainSpokenText ?? "").lowercased())
                .unicodeScalars
                .filter { CharacterSet.alphanumerics.contains($0) || $0 == "%" }
        )
        let exactPhraseMatch = compactCue.count >= 10 && corpus.compactLower.contains(compactCue)

        let isMentioned: Bool
        if exactPhraseMatch {
            isMentioned = true
        } else if total <= 2 {
            isMentioned = matched == total
        } else if total <= 4 {
            isMentioned = matched >= 2 && ratio >= 0.50
        } else {
            isMentioned = (matched >= 3 && ratio >= 0.45) || matched >= 5
        }

        let status: CuePointCoverageStatus
        if isMentioned {
            status = .mentioned
        } else if matched >= 1 && (ratio >= 0.25 || matched >= 2) {
            status = .partial
        } else {
            status = .unmentioned
        }

        return CuePointCoverageResult(
            cueKey: cueKey,
            status: status,
            matchedKeywordCount: matched,
            totalKeywordCount: total,
            isManualOverride: false,
            matchedAt: isMentioned ? Date() : nil
        )
    }

    // MARK: - Keyword Extraction & Matching Helpers

    struct CueKeyword: Equatable, Sendable {
        let normalized: String
        let isHangul: Bool
        let isNumeric: Bool
    }

    static func extractCueKeywords(from text: String) -> [CueKeyword] {
        let cleaned = normalizeNumbers(
            text.lowercased()
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "`", with: "")
        )
        var seen = Set<String>()
        var result: [CueKeyword] = []

        for token in rawTokens(from: cleaned) {
            let hasDigit = token.contains(where: \.isNumber)
            let isHangul = containsHangul(token)

            if hasDigit {
                let norm = token.replacingOccurrences(of: ",", with: "")
                guard norm.count >= 2 || norm.hasSuffix("%") else { continue }
                if seen.insert(norm).inserted {
                    result.append(CueKeyword(normalized: norm, isHangul: false, isNumeric: true))
                }
                continue
            }

            if isHangul {
                let stem = stripKoreanSuffix(token)
                guard stem.count >= 2, !koreanStopwords.contains(stem), !koreanStopwords.contains(token) else { continue }
                if seen.insert(stem).inserted {
                    result.append(CueKeyword(normalized: stem, isHangul: true, isNumeric: false))
                }
            } else {
                guard token.count >= 3, !englishStopwords.contains(token) else { continue }
                let stem = stemEnglish(token)
                guard stem.count >= 3, !englishStopwords.contains(stem) else { continue }
                if seen.insert(stem).inserted {
                    result.append(CueKeyword(normalized: stem, isHangul: false, isNumeric: false))
                }
            }
        }
        return result
    }

    private static func isKeywordMatched(_ kw: CueKeyword, in corpus: PreparedCorpus) -> Bool {
        if kw.isNumeric {
            if corpus.wordSet.contains(kw.normalized) || corpus.compactLower.contains(kw.normalized) {
                return true
            }
            // Match bare digits if `%` was spoken without symbol or vice versa (`35%` <-> `35`)
            let digitsOnly = kw.normalized.trimmingCharacters(in: CharacterSet(charactersIn: "%"))
            if digitsOnly.count >= 2 && corpus.wordSet.contains(digitsOnly) {
                return true
            }
            return false
        }

        if kw.isHangul {
            if corpus.koreanStems.contains(kw.normalized) { return true }
            if kw.normalized.count >= 2 && corpus.compactLower.contains(kw.normalized) {
                return true
            }
            return false
        }

        // English keyword match: exact word, stem match, or strong shared prefix (>= 5 chars, e.g. `reduct` / `reduc`)
        if corpus.wordSet.contains(kw.normalized) || corpus.stemmedEnglishSet.contains(kw.normalized) {
            return true
        }
        if kw.normalized.count >= 5 {
            let prefix = String(kw.normalized.prefix(5))
            if corpus.stemmedEnglishSet.contains(where: { $0.hasPrefix(prefix) }) {
                return true
            }
        }
        return false
    }

    // MARK: - Word-Level Spoken Highlighting

    struct SpokenWordToken {
        let range: Range<String.Index>
        let raw: String
    }

    /// Returns exact `Range<String.Index>` spans inside `plainText` for every word the presenter has spoken.
    /// Content words (metrics, Korean stems, English words/acronyms) underline immediately when spoken;
    /// common function words / stopwords underline only when spoken AND adjacent to a matched content word
    /// so unrelated slides never show noisy underlines on stray words like "the", "a", or "우리".
    static func spokenWordRanges(
        in plainText: String,
        corpus: PreparedCorpus?,
        liveInterimCorpus: PreparedCorpus? = nil
    ) -> [Range<String.Index>] {
        let activeCorpora = [corpus, liveInterimCorpus].compactMap { $0 }.filter { !$0.isEmpty }
        guard !activeCorpora.isEmpty, !plainText.isEmpty else { return [] }

        let tokens = wordTokensWithRanges(in: plainText)
        guard !tokens.isEmpty else { return [] }

        var contentMatched = [Bool](repeating: false, count: tokens.count)
        var stopwordSpoken = [Bool](repeating: false, count: tokens.count)

        for (idx, token) in tokens.enumerated() {
            let eval = evaluateWordToken(token.raw, in: activeCorpora)
            if eval.isStopword {
                stopwordSpoken[idx] = eval.matched
            } else {
                contentMatched[idx] = eval.matched
            }
        }

        var ranges: [Range<String.Index>] = []
        ranges.reserveCapacity(tokens.count)
        for idx in tokens.indices {
            if contentMatched[idx] {
                ranges.append(tokens[idx].range)
            } else if stopwordSpoken[idx] {
                let prevMatched = idx > 0 && contentMatched[idx - 1]
                let nextMatched = idx + 1 < tokens.count && contentMatched[idx + 1]
                if prevMatched || nextMatched {
                    ranges.append(tokens[idx].range)
                }
            }
        }
        return ranges
    }

    private static func evaluateWordToken(_ raw: String, in corpora: [PreparedCorpus]) -> (matched: Bool, isStopword: Bool) {
        let currencyTrimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "$₩€£"))
        let lower = normalizeNumbers(currencyTrimmed.lowercased())
        guard !lower.isEmpty else { return (false, true) }

        let hasDigit = lower.contains(where: \.isNumber)
        if hasDigit {
            let norm = lower.replacingOccurrences(of: ",", with: "")
            let kw = CueKeyword(normalized: norm, isHangul: false, isNumeric: true)
            let matched = corpora.contains { c in
                isKeywordMatched(kw, in: c) || c.wordSet.contains(norm)
            }
            return (matched, false)
        }

        if containsHangul(lower) {
            let stem = stripKoreanSuffix(lower)
            let isStop = lower.count < 2 || koreanStopwords.contains(lower) || koreanStopwords.contains(stem)
            if isStop {
                let matched = corpora.contains { c in
                    c.wordSet.contains(lower) || (stem.count >= 2 && c.koreanStems.contains(stem))
                }
                return (matched, true)
            }
            let kw = CueKeyword(normalized: stem, isHangul: true, isNumeric: false)
            let matched = corpora.contains { c in
                c.wordSet.contains(lower)
                    || isKeywordMatched(kw, in: c)
                    || (lower.count >= 2 && c.compactLower.contains(lower))
            }
            return (matched, false)
        }

        // Handle contractions (`I'll`, `don't`, `we're`) cleanly
        let cleanLatin = lower.replacingOccurrences(of: "’", with: "'")
        let basePart = cleanLatin.split(separator: "'").first.map(String.init) ?? cleanLatin
        let isUppercaseAcronym = currencyTrimmed.count == 2
            && currencyTrimmed == currencyTrimmed.uppercased()
            && currencyTrimmed.allSatisfy(\.isLetter)
        let isStop = shortEnglishFunctionWords.contains(cleanLatin)
            || shortEnglishFunctionWords.contains(basePart)
            || englishStopwords.contains(cleanLatin)
            || (cleanLatin.count < 3 && !isUppercaseAcronym)

        if isStop {
            let matched = corpora.contains { c in
                c.wordSet.contains(cleanLatin) || (!basePart.isEmpty && c.wordSet.contains(basePart))
            }
            return (matched, true)
        }

        let lettersOnly = basePart.filter { $0.isASCII && $0.isLetter }
        let stem = lettersOnly.count >= 3 ? stemEnglish(lettersOnly) : cleanLatin
        let kw = CueKeyword(normalized: stem, isHangul: false, isNumeric: false)
        let matched = corpora.contains { c in
            c.wordSet.contains(cleanLatin)
                || c.wordSet.contains(basePart)
                || (stem.count >= 3 && isKeywordMatched(kw, in: c))
        }
        return (matched, false)
    }

    private static func wordTokensWithRanges(in text: String) -> [SpokenWordToken] {
        var result: [SpokenWordToken] = []
        var idx = text.startIndex
        let end = text.endIndex

        func isCurrencyPrefix(_ ch: Character, nextIdx: String.Index) -> Bool {
            guard ch == "$" || ch == "₩" || ch == "€" || ch == "£", nextIdx < end else { return false }
            return text[nextIdx].isNumber
        }

        while idx < end {
            let ch = text[idx]
            let nextIdx = text.index(after: idx)
            if ch.isLetter || ch.isNumber || isCurrencyPrefix(ch, nextIdx: nextIdx) {
                let start = idx
                var cur = nextIdx
                while cur < end {
                    let c = text[cur]
                    let afterCur = text.index(after: cur)
                    if c.isLetter || c.isNumber || c == "%" {
                        cur = afterCur
                    } else if (c == "," || c == "."),
                              cur > start,
                              text[text.index(before: cur)].isNumber,
                              afterCur < end,
                              text[afterCur].isNumber {
                        cur = afterCur
                    } else if (c == "'" || c == "’"),
                              cur > start,
                              text[text.index(before: cur)].isLetter,
                              afterCur < end,
                              text[afterCur].isLetter {
                        cur = afterCur
                    } else {
                        break
                    }
                }
                result.append(SpokenWordToken(range: start..<cur, raw: String(text[start..<cur])))
                idx = cur
            } else {
                idx = nextIdx
            }
        }
        return result
    }

    static func normalizeNumbers(_ input: String) -> String {
        var s = input
            .replacingOccurrences(of: "퍼센트", with: "%")
            .replacingOccurrences(of: "프로", with: "%")
            .replacingOccurrences(of: " percent", with: "%")
            .replacingOccurrences(of: " per cent", with: "%")

        // Combine compound tens + ones (`thirty-five` / `thirty five` -> `35`)
        let tens: [(String, Int)] = [
            ("ninety", 90), ("eighty", 80), ("seventy", 70), ("sixty", 60),
            ("fifty", 50), ("forty", 40), ("thirty", 30), ("twenty", 20)
        ]
        let ones: [(String, Int)] = [
            ("nine", 9), ("eight", 8), ("seven", 7), ("six", 6),
            ("five", 5), ("four", 4), ("three", 3), ("two", 2), ("one", 1)
        ]
        for (tWord, tVal) in tens {
            guard s.contains(tWord) else { continue }
            for (oWord, oVal) in ones {
                let hyphen = "\(tWord)-\(oWord)"
                let spaced = "\(tWord) \(oWord)"
                let combined = "\(tVal + oVal)"
                if s.contains(hyphen) { s = s.replacingOccurrences(of: hyphen, with: combined) }
                if s.contains(spaced) { s = s.replacingOccurrences(of: spaced, with: combined) }
            }
        }
        for (word, digit) in spokenNumberWords {
            guard s.contains(word) else { continue }
            s = s.replacingOccurrences(
                of: "\\b\(word)\\b",
                with: digit,
                options: .regularExpression
            )
        }
        s = s.replacingOccurrences(of: #"(\d)\s+%"#, with: "$1%", options: .regularExpression)
        return s
    }

    private static func rawTokens(from text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "%" {
                current.unicodeScalars.append(scalar)
            } else if scalar == "," && !current.isEmpty && current.last?.isNumber == true {
                // Keep numeric commas until stripped later
                current.unicodeScalars.append(scalar)
            } else {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private static func containsHangul(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0xAC00...0xD7AF).contains($0.value) }
    }

    private static func stripKoreanSuffix(_ token: String) -> String {
        var result = token
        for suffix in koreanSuffixes {
            if result.hasSuffix(suffix) && result.count - suffix.count >= 2 {
                result = String(result.dropLast(suffix.count))
                break
            }
        }
        return result
    }

    private static func stemEnglish(_ word: String) -> String {
        var w = word
        if w.count >= 6 && w.hasSuffix("tion") {
            return String(w.dropLast(4))
        }
        if w.count >= 6 && w.hasSuffix("ment") {
            return String(w.dropLast(4))
        }
        if w.count >= 6 && w.hasSuffix("ing") {
            w = String(w.dropLast(3))
            if w.count >= 4 && w.last == w.dropLast().last { w.removeLast() }
            return w
        }
        if w.count >= 5 && w.hasSuffix("ied") {
            return String(w.dropLast(3)) + "y"
        }
        if w.count >= 5 && w.hasSuffix("ies") {
            return String(w.dropLast(3)) + "y"
        }
        if w.count >= 5 && w.hasSuffix("ed") {
            return String(w.dropLast(2))
        }
        if w.count >= 5 && w.hasSuffix("es") {
            return String(w.dropLast(2))
        }
        if w.count >= 4 && w.hasSuffix("s") && !w.hasSuffix("ss") && !w.hasSuffix("us") {
            return String(w.dropLast())
        }
        return w
    }
}
