import Foundation
import Combine

enum DictionarySituation: String, CaseIterable, Identifiable, Codable, Sendable {
    case openingClosing
    case audioConnection
    case screenShare
    case qaResponse
    case statusPacing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openingClosing: return "인사·마무리"
        case .audioConnection: return "연결·끊김"
        case .screenShare: return "화면·자료 공유"
        case .qaResponse: return "질문·응대"
        case .statusPacing: return "진행·속도"
        }
    }

    var icon: String {
        switch self {
        case .openingClosing: return "hand.wave.fill"
        case .audioConnection: return "wifi.exclamationmark"
        case .screenShare: return "rectangle.on.rectangle"
        case .qaResponse: return "questionmark.bubble.fill"
        case .statusPacing: return "gauge.with.dots.needle.67percent"
        }
    }

    var signpostCategory: SignpostCategory {
        switch self {
        case .openingClosing: return .opening
        case .audioConnection: return .demo
        case .screenShare: return .visuals
        case .qaResponse: return .qa
        case .statusPacing: return .timeControl
        }
    }
}

struct PresentationDictionaryRelatedExpression: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var term: String
    var meaning: String
    var examples: [String]

    init(id: String = UUID().uuidString, term: String, meaning: String, examples: [String] = []) {
        self.id = id
        self.term = term
        self.meaning = meaning
        self.examples = examples
    }
}

struct PresentationDictionaryEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var number: Int?
    var term: String
    var shortChip: String
    var meaning: String
    var usageNote: String
    var situation: DictionarySituation
    var examples: [String]
    var related: [PresentationDictionaryRelatedExpression]
    var tags: [String]
    var sourceTitle: String?
    var sourceURL: String?
    var isCustom: Bool

    init(
        id: String = UUID().uuidString,
        number: Int? = nil,
        term: String,
        shortChip: String? = nil,
        meaning: String,
        usageNote: String,
        situation: DictionarySituation,
        examples: [String],
        related: [PresentationDictionaryRelatedExpression] = [],
        tags: [String] = [],
        sourceTitle: String? = nil,
        sourceURL: String? = nil,
        isCustom: Bool = false
    ) {
        self.id = id
        self.number = number
        self.term = term
        self.shortChip = shortChip ?? term
        self.meaning = meaning
        self.usageNote = usageNote
        self.situation = situation
        self.examples = examples
        self.related = related
        self.tags = tags
        self.sourceTitle = sourceTitle
        self.sourceURL = sourceURL
        self.isCustom = isCustom
    }
}

enum PresentationDictionaryCatalog {
    static let sourceTitle = "화상 미팅, 세미나에서 가장 자주 쓰이는 핵심 동사 11개 · 구슬쌤"
    static let sourceURL = "https://www.youtube.com/watch?v=ELalTf4vpWo"

    static let builtInEntries: [PresentationDictionaryEntry] = [
        PresentationDictionaryEntry(
            id: "builtin-verb-01-join",
            number: 1,
            term: "join",
            shortChip: "join",
            meaning: "함께하다, 합류하다",
            usageNote: "화상 미팅이나 세미나 시작·마무리 감사 인사에 자주 쓰임",
            situation: .openingClosing,
            examples: [
                "I wanna start by thanking everyone for joining us today.",
                "Thank you, everyone, for joining the call today.",
                "Thank you for joining us. (시작/끝 모두 활용 가능)",
                "Thank you again for joining our call today.",
                "Thank you so much for joining us and have a good one."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-left-out",
                    term: "left out",
                    meaning: "빠뜨리다, 소외시키다"
                )
            ],
            tags: ["합류", "시작", "오프닝", "감사", "인사", "마무리", "초대", "통화", "call", "thank", "welcome"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-02-lose",
            number: 2,
            term: "lose",
            shortChip: "lose",
            meaning: "(연결이 끊겨) 잘 못 듣다, 연결이 끊기다",
            usageNote: "통신 문제로 목소리가 안 들리거나 화면에서 상대가 잘 안 보일 때 사용",
            situation: .audioConnection,
            examples: [
                "Did we lose Sarah?",
                "I think we lost Sarah.",
                "We're losing you, Julia.",
                "You're back, Sean. I'm sorry, we lost you there for a little bit.",
                "Yeah, I was assuming the answer wasn't that good, so you just cut me off.",
                "I would never do that."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-cut-off",
                    term: "cut off",
                    meaning: "의도적으로 중단·차단하거나 대화 도중 말이 끊길 때"
                ),
                PresentationDictionaryRelatedExpression(
                    id: "rel-cut-out",
                    term: "cut out",
                    meaning: "주로 기술적 문제로 대화 중 말이 뚝뚝 끊길 때",
                    examples: [
                        "You cut out at the end. Could you repeat the last part?",
                        "You cut out at the very end."
                    ]
                ),
                PresentationDictionaryRelatedExpression(
                    id: "rel-that-adv",
                    term: "that (부사)",
                    meaning: "그리, 그다지 (예: not that good = 별로일 때)"
                )
            ],
            tags: ["끊김", "연결", "안 들림", "목소리", "통신", "네트워크", "오디오", "음성", "다시 말씀", "lost", "losing", "repeat", "audio"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-03-pull-up",
            number: 3,
            term: "pull up",
            shortChip: "pull up",
            meaning: "(컴퓨터 화면 등에서 보기 쉽도록) 꺼내다",
            usageNote: "슬라이드, 통계 자료, 고객 정보 등 화면 자료를 찾아 띄울 때 사용",
            situation: .screenShare,
            examples: [
                "Let me pull up a slide that I was hoping to use for this.",
                "Thank you so much for that introduction. Let me pull up a slide that I was hoping to use for this, real quick.",
                "Let me just pull up your information here.",
                "Let me pull up some stats on this.",
                "I can pull up the stats.",
                "I am going to jump out of here and go pull up the documents, so bear with me just one second.",
                "I'm gonna pull up the Q and A. Everybody bear with me."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-stats",
                    term: "stats = statistics",
                    meaning: "통계 자료"
                ),
                PresentationDictionaryRelatedExpression(
                    id: "rel-visual-aid",
                    term: "visual aid",
                    meaning: "시각 자료 (그래프, 그림, 영상 등)"
                ),
                PresentationDictionaryRelatedExpression(
                    id: "rel-bear-with-me",
                    term: "bear with me",
                    meaning: "자료를 여는 동안 잠시만 기다려 달라고 정중히 양해를 구할 때"
                )
            ],
            tags: ["슬라이드", "띄우다", "화면", "자료", "문서", "통계", "잠시만", "기다려", "slide", "document", "screen", "wait"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-04-put-on-the-spot",
            number: 4,
            term: "put [사람] on the spot",
            shortChip: "on the spot",
            meaning: "(곤란한 질문·요청으로) ~를 당황하게 하다",
            usageNote: "갑작스러운 질문이나 요청으로 상대가 주목받으며 난처하거나 부담스러워하는 상황",
            situation: .qaResponse,
            examples: [
                "Seul, what was your biggest takeaway? / Let me quickly pull up my notes.",
                "I put you on the spot there.",
                "Sorry, did I put you on the spot?",
                "I didn't mean to put you on the spot or anything.",
                "You've really put me on the spot here.",
                "God, you've put me on the spot here."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-takeaway",
                    term: "takeaway",
                    meaning: "회의나 세미나에서 가져가는 핵심 포인트, 배운 점"
                )
            ],
            tags: ["당황", "난처", "갑작스러운", "질문", "부담", "지목", "핵심 포인트", "spot", "notes", "awkward"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-05-give-an-update",
            number: 5,
            term: "give an update on ~",
            shortChip: "give an update",
            meaning: "~에 대한 최신 현황을 알려주다",
            usageNote: "프로젝트나 특정 사안의 최근 경과를 묻거나 공유할 때 사용",
            situation: .statusPacing,
            examples: [
                "Could you give us an update on ~?",
                "I just wanna give you an update on our numbers."
            ],
            related: [],
            tags: ["현황", "업데이트", "경과", "진행 상황", "보고", "수치", "numbers", "status", "progress"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-06-look-into",
            number: 6,
            term: "look into",
            shortChip: "look into",
            meaning: "~를 자세히 조사하다",
            usageNote: "문제나 상황의 사실관계를 꼼꼼히 알아보고 파악할 때 사용",
            situation: .qaResponse,
            examples: [
                "Let me look into that and get back to you.",
                "I'll look into it and get back to you ASAP."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-get-back-to",
                    term: "get back to [사람]",
                    meaning: "회답을 목적으로 나중에 다시 연락하다"
                )
            ],
            tags: ["조사", "확인", "알아보다", "파악", "후속", "회신", "나중에 연락", "ASAP", "investigate", "follow up"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-07-look-up",
            number: 7,
            term: "look up",
            shortChip: "look up",
            meaning: "(자료·컴퓨터 등에서) 정보를 찾아보다",
            usageNote: "책, 목록, 시스템, 인터넷 검색 등으로 특정 정보를 찾을 때 사용",
            situation: .qaResponse,
            examples: [
                "Let me look it up and get back to you.",
                "I'll look it up, and I'll get back to you.",
                "I looked it up online."
            ],
            related: [],
            tags: ["찾아보다", "검색", "조회", "정보", "확인", "온라인", "search", "check", "online"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-08-circle-back",
            number: 8,
            term: "circle back",
            shortChip: "circle back",
            meaning: "나중에 다시 얘기하다, 주제로 돌아오다",
            usageNote: "지금 다루면 흐름이 끊길 수 있는 안건을 나중이나 회의 막바지로 미룰 때 사용",
            situation: .qaResponse,
            examples: [
                "Let's move on and (we can) circle back at the end.",
                "I'll have to circle back with you on it. It's a good question."
            ],
            related: [],
            tags: ["나중에", "다시", "돌아오다", "미루다", "안건", "흐름", "move on", "later", "revisit", "parking lot"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-09-make-it-quick",
            number: 9,
            term: "make it quick",
            shortChip: "make it quick",
            meaning: "빨리 하다, 서둘러 끝내다",
            usageNote: "바쁜 일정 속에서 짧고 빠르게 요점만 말하겠다고 할 때 사용",
            situation: .statusPacing,
            examples: [
                "I know everyone's busy so I'll make it quick.",
                "I'll make this quick."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-run-through",
                    term: "run through",
                    meaning: "남은 슬라이드나 내용을 빠르게 훑어보다",
                    examples: [
                        "Let's run through the last slides pretty quickly.",
                        "So, let's just quickly run through the rest of these."
                    ]
                )
            ],
            tags: ["빨리", "짧게", "서둘러", "시간 부족", "요점", "훑어보다", "슬라이드", "busy", "fast", "brief", "quick"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-10-wrap-up",
            number: 10,
            term: "wrap up",
            shortChip: "wrap up",
            meaning: "마무리하다",
            usageNote: "미팅이나 발표를 깔끔하게 끝맺을 때 쓰는 대표 표현",
            situation: .openingClosing,
            examples: [
                "With that, let's go ahead and wrap up.",
                "I don't see any more questions. So with that, we'll go ahead and wrap up.",
                "That's it for today.",
                "This is it for today.",
                "That's it for today. Thank you, everybody, for joining us. Have a great weekend."
            ],
            related: [
                PresentationDictionaryRelatedExpression(
                    id: "rel-with-that",
                    term: "with that",
                    meaning: "그럼 바로, 그러고는 바로"
                ),
                PresentationDictionaryRelatedExpression(
                    id: "rel-last-but-not-least",
                    term: "Last, but not least",
                    meaning: "마지막으로, 하지만 앞선 내용만큼 중요한 것은"
                )
            ],
            tags: ["마무리", "끝", "종료", "클로징", "질문 없으면", "주말", "closing", "finish", "end", "weekend"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        ),
        PresentationDictionaryEntry(
            id: "builtin-verb-11-share",
            number: 11,
            term: "share",
            shortChip: "share",
            meaning: "공유하다",
            usageNote: "의견이나 정보를 나누거나, 채팅창 등으로 자료·링크를 공유할 때 사용",
            situation: .screenShare,
            examples: [
                "And there are a few items I'd like to share.",
                "I'd like to share ~",
                "Can you share the link in the chat?",
                "We'll share the link in the chat.",
                "We will share the link to the page in the chat now."
            ],
            related: [],
            tags: ["공유", "링크", "채팅", "채팅창", "자료", "의견", "link", "chat", "items", "page"],
            sourceTitle: sourceTitle,
            sourceURL: sourceURL
        )
    ]
}

enum PresentationDictionarySearch {
    /// Scores and filters dictionary entries across headwords, Korean meanings, usage notes,
    /// core example sentences, related expressions, and quick tags.
    static func filter(
        entries: [PresentationDictionaryEntry],
        query: String,
        situation: DictionarySituation? = nil,
        favoritesOnly: Bool = false,
        favoriteIDs: Set<String> = []
    ) -> [PresentationDictionaryEntry] {
        let base = entries.filter { entry in
            if favoritesOnly && !favoriteIDs.contains(entry.id) { return false }
            if let situation, entry.situation != situation { return false }
            return true
        }
        let tokens = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else {
            // Keep pinned favorites first when browsing all entries.
            return base.sorted { lhs, rhs in
                let lFav = favoriteIDs.contains(lhs.id)
                let rFav = favoriteIDs.contains(rhs.id)
                if lFav != rFav { return lFav }
                if lhs.isCustom != rhs.isCustom { return lhs.isCustom }
                return (lhs.number ?? Int.max) < (rhs.number ?? Int.max)
            }
        }

        let scored: [(entry: PresentationDictionaryEntry, score: Int)] = base.compactMap { entry in
            var totalScore = 0
            let termLower = entry.term.lowercased()
            let meaningLower = entry.meaning.lowercased()
            let usageLower = entry.usageNote.lowercased()
            let tagsLower = entry.tags.map { $0.lowercased() }
            let examplesLower = entry.examples.map { $0.lowercased() }
            let relTermsLower = entry.related.map { $0.term.lowercased() }
            let relDetailsLower = entry.related.map {
                ($0.meaning + " " + $0.examples.joined(separator: " ")).lowercased()
            }

            for token in tokens {
                var tokenScore = 0
                if termLower == token { tokenScore = max(tokenScore, 120) }
                else if termLower.hasPrefix(token) { tokenScore = max(tokenScore, 100) }
                else if termLower.contains(token) { tokenScore = max(tokenScore, 85) }

                if relTermsLower.contains(where: { $0 == token || $0.hasPrefix(token) }) {
                    tokenScore = max(tokenScore, 80)
                } else if relTermsLower.contains(where: { $0.contains(token) }) {
                    tokenScore = max(tokenScore, 70)
                }

                if meaningLower.contains(token) { tokenScore = max(tokenScore, 65) }
                if tagsLower.contains(where: { $0.contains(token) }) { tokenScore = max(tokenScore, 60) }
                if usageLower.contains(token) { tokenScore = max(tokenScore, 50) }
                if relDetailsLower.contains(where: { $0.contains(token) }) { tokenScore = max(tokenScore, 45) }
                if examplesLower.contains(where: { $0.contains(token) }) { tokenScore = max(tokenScore, 40) }

                guard tokenScore > 0 else { return nil }
                totalScore += tokenScore
            }

            if favoriteIDs.contains(entry.id) { totalScore += 10 }
            return (entry, totalScore)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return (lhs.entry.number ?? Int.max) < (rhs.entry.number ?? Int.max)
            }
            .map(\.entry)
    }

    /// Strips trailing Korean parenthetical usage hints (e.g. `(시작/끝 모두 활용 가능)`) when copying a speakable English sentence.
    static func speakableText(from example: String) -> String {
        let pattern = #"\s*\([^)]*[가-힣][^)]*\)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return example.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let range = NSRange(example.startIndex..., in: example)
        return regex.stringByReplacingMatches(in: example, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
final class PresentationDictionaryStore: ObservableObject {
    private static let favoritesKey = "presentationDictionaryFavoritesV1"
    private static let customEntriesKey = "presentationDictionaryCustomEntriesV1"

    @Published private(set) var favoriteIDs: Set<String> = []
    @Published private(set) var customEntries: [PresentationDictionaryEntry] = []

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let savedFavs = defaults.stringArray(forKey: Self.favoritesKey) {
            favoriteIDs = Set(savedFavs)
        }
        if let data = defaults.data(forKey: Self.customEntriesKey),
           let loaded = try? JSONDecoder().decode([PresentationDictionaryEntry].self, from: data) {
            customEntries = loaded
        }
    }

    var allEntries: [PresentationDictionaryEntry] {
        customEntries + PresentationDictionaryCatalog.builtInEntries
    }

    func isFavorite(_ id: String) -> Bool {
        favoriteIDs.contains(id)
    }

    func toggleFavorite(_ id: String) {
        if favoriteIDs.contains(id) {
            favoriteIDs.remove(id)
        } else {
            favoriteIDs.insert(id)
        }
        defaults.set(Array(favoriteIDs).sorted(), forKey: Self.favoritesKey)
    }

    func addCustomEntry(
        term: String,
        meaning: String,
        usageNote: String,
        situation: DictionarySituation,
        examplesText: String,
        relatedText: String
    ) {
        let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMeaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTerm.isEmpty else { return }

        let examples = examplesText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
            .filter { !$0.isEmpty }

        let related: [PresentationDictionaryRelatedExpression] = relatedText
            .components(separatedBy: .newlines)
            .compactMap { rawLine in
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty else { return nil }
                let cleaned = line.hasPrefix("- ") ? String(line.dropFirst(2)) : line
                if let colon = cleaned.firstIndex(of: ":") {
                    let rTerm = String(cleaned[..<colon]).trimmingCharacters(in: .whitespaces)
                    let rMean = String(cleaned[cleaned.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    guard !rTerm.isEmpty else { return nil }
                    return PresentationDictionaryRelatedExpression(term: rTerm, meaning: rMean)
                }
                return PresentationDictionaryRelatedExpression(term: cleaned, meaning: "")
            }

        let entry = PresentationDictionaryEntry(
            id: "custom-\(UUID().uuidString)",
            term: cleanTerm,
            meaning: cleanMeaning.isEmpty ? "사용자 추가 표현" : cleanMeaning,
            usageNote: usageNote.trimmingCharacters(in: .whitespacesAndNewlines),
            situation: situation,
            examples: examples,
            related: related,
            tags: [cleanTerm, cleanMeaning],
            isCustom: true
        )
        customEntries.insert(entry, at: 0)
        persistCustomEntries()
    }

    func removeCustomEntry(_ id: String) {
        customEntries.removeAll { $0.id == id }
        favoriteIDs.remove(id)
        defaults.set(Array(favoriteIDs).sorted(), forKey: Self.favoritesKey)
        persistCustomEntries()
    }

    private func persistCustomEntries() {
        if let data = try? JSONEncoder().encode(customEntries) {
            defaults.set(data, forKey: Self.customEntriesKey)
        }
    }
}
