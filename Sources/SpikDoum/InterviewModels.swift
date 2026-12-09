import Foundation
import SwiftUI
import NaturalLanguage

enum InterviewType: String, CaseIterable, Identifiable, Codable, Sendable {
    case general
    case technical
    case behavioral
    case executive
    case english

    var id: String { rawValue }

    var label: String {
        switch self {
        case .general: return "종합 · 컬처핏"
        case .technical: return "기술 · 설계"
        case .behavioral: return "경험 · STAR"
        case .executive: return "리더십 · 임원"
        case .english: return "영어 면접"
        }
    }

    var icon: String {
        switch self {
        case .general: return "person.crop.circle.badge.checkmark"
        case .technical: return "cpu.fill"
        case .behavioral: return "star.bubble.fill"
        case .executive: return "chart.bar.doc.horizontal.fill"
        case .english: return "globe"
        }
    }

    var tintColor: Color {
        switch self {
        case .general: return .orange
        case .technical: return .indigo
        case .behavioral: return .teal
        case .executive: return .purple
        case .english: return .blue
        }
    }

    var promptDirective: String {
        switch self {
        case .general:
            return "General & culture-fit interview: give a clear, authentic, well-structured answer showing role fit, ownership, and collaboration."
        case .technical:
            return "Technical & system-design interview: lead with architectural trade-offs, concrete scalability/reliability numbers, root-cause reasoning, and clear engineering judgment."
        case .behavioral:
            return "Behavioral STAR interview: structure tightly as Situation/Task -> Action (what I personally drove) -> measurable Result, avoiding vague 'we' generalities."
        case .executive:
            return "Executive & leadership interview: lead with BLUF business impact, strategic alignment, org/stakeholder leadership, and measurable ROI."
        case .english:
            return "English job interview: provide crisp, natural, confident native-sounding English phrasing suitable for speaking aloud immediately, plus a Korean quick-check headline."
        }
    }
}

enum InterviewQuestionCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case intro
    case behavioral
    case technical
    case motivation
    case challenge
    case closing
    case general

    var id: String { rawValue }

    var label: String {
        switch self {
        case .intro: return "자기소개"
        case .behavioral: return "경험 · STAR"
        case .technical: return "기술 · 설계"
        case .motivation: return "지원동기 · 핏"
        case .challenge: return "갈등 · 약점"
        case .closing: return "역질문 · 마무리"
        case .general: return "일반 질문"
        }
    }

    var icon: String {
        switch self {
        case .intro: return "hand.wave.fill"
        case .behavioral: return "star.fill"
        case .technical: return "wrench.and.screwdriver.fill"
        case .motivation: return "target"
        case .challenge: return "shield.lefthalf.filled"
        case .closing: return "questionmark.bubble.fill"
        case .general: return "bubble.left.fill"
        }
    }

    var color: Color {
        switch self {
        case .intro: return .blue
        case .behavioral: return .teal
        case .technical: return .indigo
        case .motivation: return .orange
        case .challenge: return .pink
        case .closing: return .green
        case .general: return .secondary
        }
    }
}

enum InterviewAnswerLengthMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case concise30s
    case standard90s
    case englishReply

    var id: String { rawValue }

    var label: String {
        switch self {
        case .concise30s: return "30초 핵심"
        case .standard90s: return "90초 STAR"
        case .englishReply: return "영어 답변"
        }
    }

    var directive: String {
        switch self {
        case .concise30s:
            return "Keep it ultra-concise (30-second spoken answer): 1 crisp conclusion sentence + 2-3 short punchy talking points."
        case .standard90s:
            return "Target a 60–90 second spoken answer: 1 clear conclusion sentence + 3-4 structured STAR/evidence bullets."
        case .englishReply:
            return "Prioritize a polished, natural spoken English answer script (3-5 sentences ready to read aloud) alongside a concise Korean headline and talking points."
        }
    }
}

struct InterviewStoryCard: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var category: InterviewQuestionCategory
    var situation: String
    var action: String
    var result: String
    var keyMetrics: String = ""
    var tags: [String] = []
    var usedInInterview: Bool = false

    var combinedSearchText: String {
        ([title, situation, action, result, keyMetrics] + tags).joined(separator: " ")
    }

    var promptSummary: String {
        var parts: [String] = ["[\(title)] (\(category.label))"]
        if !keyMetrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("핵심 수치: \(keyMetrics)")
        }
        if !situation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("배경: \(situation)")
        }
        if !action.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("행동: \(action)")
        }
        if !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("결과: \(result)")
        }
        return parts.joined(separator: " | ")
    }

    static let starterCards: [InterviewStoryCard] = [
        InterviewStoryCard(
            title: "1분 자기소개 · 핵심 강점",
            category: .intro,
            situation: "현재 직무 경력과 가장 자신 있는 전문 영역 2~3가지를 한 문장으로 정의",
            action: "대표 프로젝트에서 직접 설계·주도한 문제 해결 방식과 협업 강점 요약",
            result: "지원 포지션에서 입사 후 바로 기여할 수 있는 핵심 가치로 마무리",
            keyMetrics: "핵심 경력 연차 · 대표 성과 수치",
            tags: ["자기소개", "강점", "intro", "background", "summary"]
        ),
        InterviewStoryCard(
            title: "대표 프로젝트 성과 (STAR)",
            category: .behavioral,
            situation: "비즈니스/시스템의 핵심 병목이나 높은 난이도의 과제 발생",
            action: "원인 분석 후 우선순위를 세워 아키텍처/프로세스를 직접 개선하고 팀을 정렬",
            result: "지연시간·비용·매출 등 정량적 지표를 개선하고 재사용 가능한 표준으로 정착",
            keyMetrics: "성능/비용 개선 % · 리드타임 단축",
            tags: ["성과", "프로젝트", "성능개선", "주도", "project", "impact", "achievement"]
        ),
        InterviewStoryCard(
            title: "갈등·실패 극복 및 트레이드오프",
            category: .challenge,
            situation: "일정·품질·이해관계자 의견 충돌 또는 예상치 못한 장애/실패 상황",
            action: "감정 대신 데이터와 공통 목표로 소통하고 단기 대응 + 근본 재발 방지책 실행",
            result: "신뢰 회복 및 재발 방지 프로세스 구축, 이후 유사 이슈 제로 유지",
            keyMetrics: "복구 시간 · 재발률 0%",
            tags: ["갈등", "실패", "약점", "장애", "협업", "conflict", "failure", "challenge"]
        ),
        InterviewStoryCard(
            title: "지원 동기 · 회사/팀 핏",
            category: .motivation,
            situation: "지원 회사·제품의 방향성과 현재 시장 기회에 공감한 구체적 계기",
            action: "내 기존 도메인 경험과 기술 역량이 이 팀의 현재 과제와 정확히 맞물리는 지점 연결",
            result: "입사 후 첫 90일 및 1년 내 만들어내고 싶은 구체적 기여 비전 제시",
            keyMetrics: "90일 기여 목표",
            tags: ["지원동기", "회사", "포부", "비전", "motivation", "why", "culture"]
        )
    ]
}

struct InterviewAnswerDraft: Codable, Equatable, Sendable {
    var headline: String
    var starBullets: [String]
    var englishScript: String? = nil
    var likelyFollowUp: String? = nil
    var matchedStoryTitles: [String] = []
    var modelLabel: String = ""
    var lengthMode: InterviewAnswerLengthMode = .standard90s
    var generatedAt: Date = Date()
}

struct InterviewQAItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var sourceLabel: String = "면접관"
    var question: String
    var translatedQuestion: String? = nil
    var category: InterviewQuestionCategory = .general
    var answer: InterviewAnswerDraft? = nil
    var errorMessage: String? = nil
    var isPinned: Bool = false
    var autoCaptured: Bool = false
    var sourceSpanID: UUID? = nil
    var aiMatchedPreparedID: UUID? = nil
    var aiMatchedPreparedConfidence: Int? = nil
    var aiMatchedPreparedReason: String? = nil
}

struct InterviewReverseQuestion: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var category: String
    var text: String
    var asked: Bool = false

    static let defaultQuestions: [InterviewReverseQuestion] = [
        InterviewReverseQuestion(category: "기대 역할", text: "입사 후 첫 90일 동안 가장 성공적으로 평가받을 핵심 성과는 무엇인가요?"),
        InterviewReverseQuestion(category: "팀 과제", text: "현재 팀에서 가장 우선순위가 높거나 해결하고 싶은 핵심 과제는 무엇인가요?"),
        InterviewReverseQuestion(category: "협업 방식", text: "팀 내 의사결정과 기술/제품 리뷰는 보통 어떤 방식으로 이루어지나요?"),
        InterviewReverseQuestion(category: "성장·로드맵", text: "향후 1년간 이 제품·조직이 가장 크게 집중할 방향성은 무엇인가요?"),
        InterviewReverseQuestion(category: "영어 역질문", text: "What would make someone truly successful in this role during the first 90 days?")
    ]
}

struct InterviewPreparedAnswer: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var badge: String = ""
    var partTitle: String = ""
    var question: String
    var englishAnswer: String = ""
    var koreanNotes: [String] = []
    var followUpOrBackup: String = ""
    var keywords: [String] = []
    var estimatedDuration: String? = nil
    var category: InterviewQuestionCategory = .general
    var usedInInterview: Bool = false

    var displayTitle: String {
        badge.isEmpty ? question : "\(badge). \(question)"
    }

    private static let placeholderRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\[[^\[\]\n]{2,60}\]"#)

    /// Detects bracketed fill-in-the-blank cues (e.g. `[구체적 성과 1줄]`) so candidates can spot and fill them before the interview.
    var unfinishedPlaceholders: [String] {
        guard englishAnswer.contains("[") || followUpOrBackup.contains("[") else { return [] }
        let combined = [englishAnswer, followUpOrBackup].joined(separator: "\n")
        guard let regex = Self.placeholderRegex else { return [] }
        let ns = combined as NSString
        let matches = regex.matches(in: combined, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var result: [String] = []
        for match in matches {
            let item = ns.substring(with: match.range)
            if seen.insert(item).inserted {
                result.append(item)
            }
        }
        return result
    }

    var promptSummary: String {
        var lines: [String] = ["[내 준비 답변 \(displayTitle)]"]
        if !keywords.isEmpty {
            lines.append("핵심 키워드: \(keywords.joined(separator: ", "))")
        }
        if !englishAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("준비된 답변 스크립트:\n\(String(englishAnswer.prefix(900)))")
        }
        if !koreanNotes.isEmpty {
            lines.append("핵심 포인트:\n" + koreanNotes.prefix(4).map { "- \($0)" }.joined(separator: "\n"))
        }
        if !followUpOrBackup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("꼬리질문/백업 답변:\n\(String(followUpOrBackup.prefix(450)))")
        }
        return lines.joined(separator: "\n")
    }
}

enum InterviewPreparedAnswerSortMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case match
    case badge
    case alphabetical
    case category
    case unusedFirst
    case unfinishedFirst

    var id: String { rawValue }

    var label: String {
        switch self {
        case .match: return "매칭순"
        case .badge: return "번호순"
        case .alphabetical: return "가나다순"
        case .category: return "카테고리순"
        case .unusedFirst: return "미사용 우선"
        case .unfinishedFirst: return "빈칸 우선"
        }
    }

    var icon: String {
        switch self {
        case .match: return "sparkles"
        case .badge: return "list.number"
        case .alphabetical: return "textformat.abc"
        case .category: return "tag"
        case .unusedFirst: return "circle.dotted"
        case .unfinishedFirst: return "exclamationmark.circle"
        }
    }

    func sort(
        _ answers: [InterviewPreparedAnswer],
        matches: [UUID: InterviewPreparedAnswerMatcher.Match] = [:],
        ascending: Bool = true
    ) -> [InterviewPreparedAnswer] {
        let indexLookup = Dictionary(uniqueKeysWithValues: answers.enumerated().map { ($0.element.id, $0.offset) })

        let sorted = answers.sorted { lhs, rhs in
            let cmp = compare(lhs, rhs, matches: matches, indexLookup: indexLookup)
            if cmp == .orderedSame {
                return (indexLookup[lhs.id] ?? 0) < (indexLookup[rhs.id] ?? 0)
            }
            return ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
        return sorted
    }

    private func compare(
        _ lhs: InterviewPreparedAnswer,
        _ rhs: InterviewPreparedAnswer,
        matches: [UUID: InterviewPreparedAnswerMatcher.Match],
        indexLookup: [UUID: Int]
    ) -> ComparisonResult {
        switch self {
        case .match:
            let ls = matches[lhs.id]?.score ?? 0
            let rs = matches[rhs.id]?.score ?? 0
            if ls != rs { return ls > rs ? .orderedAscending : .orderedDescending }
            return Self.compareBadge(lhs, rhs, indexLookup: indexLookup)

        case .badge:
            return Self.compareBadge(lhs, rhs, indexLookup: indexLookup)

        case .alphabetical:
            let cmp = lhs.question.localizedStandardCompare(rhs.question)
            if cmp != .orderedSame { return cmp }
            return Self.compareBadge(lhs, rhs, indexLookup: indexLookup)

        case .category:
            let lc = InterviewQuestionCategory.allCases.firstIndex(of: lhs.category) ?? 99
            let rc = InterviewQuestionCategory.allCases.firstIndex(of: rhs.category) ?? 99
            if lc != rc { return lc < rc ? .orderedAscending : .orderedDescending }
            return Self.compareBadge(lhs, rhs, indexLookup: indexLookup)

        case .unusedFirst:
            if lhs.usedInInterview != rhs.usedInInterview {
                return !lhs.usedInInterview ? .orderedAscending : .orderedDescending
            }
            return Self.compareBadge(lhs, rhs, indexLookup: indexLookup)

        case .unfinishedFirst:
            let lb = lhs.unfinishedPlaceholders.count
            let rb = rhs.unfinishedPlaceholders.count
            if lb != rb { return lb > rb ? .orderedAscending : .orderedDescending }
            return Self.compareBadge(lhs, rhs, indexLookup: indexLookup)
        }
    }

    private static func badgeSortKey(_ badge: String) -> (group: Int, number: Int, text: String) {
        let trimmed = badge.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "★" || trimmed == "⭐" {
            return (0, 0, trimmed)
        }
        let digitsOnly = trimmed.lowercased().hasPrefix("q") ? String(trimmed.dropFirst()) : trimmed
        if let n = Int(digitsOnly) {
            return (1, n, trimmed)
        }
        if !trimmed.isEmpty {
            return (2, Int.max, trimmed)
        }
        return (3, Int.max, "")
    }

    private static func compareBadge(
        _ lhs: InterviewPreparedAnswer,
        _ rhs: InterviewPreparedAnswer,
        indexLookup: [UUID: Int]
    ) -> ComparisonResult {
        let lk = badgeSortKey(lhs.badge)
        let rk = badgeSortKey(rhs.badge)
        if lk.group != rk.group { return lk.group < rk.group ? .orderedAscending : .orderedDescending }
        if lk.number != rk.number { return lk.number < rk.number ? .orderedAscending : .orderedDescending }
        if lk.text != rk.text { return lk.text.localizedStandardCompare(rk.text) }
        let li = indexLookup[lhs.id] ?? 0
        let ri = indexLookup[rhs.id] ?? 0
        if li != ri { return li < ri ? .orderedAscending : .orderedDescending }
        return .orderedSame
    }
}

struct InterviewPreparedGuideParseResult: Equatable, Sendable {
    var guideTitle: String?
    var targetRoleHint: String?
    var companyHint: String?
    var answers: [InterviewPreparedAnswer]
}

enum InterviewSpeakerRole: String, Codable, Equatable, Sendable {
    case interviewer
    case candidate
    case unknown

    var label: String {
        switch self {
        case .interviewer: return "면접관"
        case .candidate: return "나"
        case .unknown: return "화자"
        }
    }
}

struct InterviewLiveTurnSegment: Identifiable, Equatable, Sendable {
    var id: UUID
    var text: String
    var translated: String? = nil
    var date: Date = Date()
}

enum InterviewLiveTurnPhase: String, Equatable, Sendable {
    case collecting
    case settling
}

struct InterviewLiveTurn: Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var speakerKey: String
    var speakerLabel: String
    var speakerRole: InterviewSpeakerRole = .interviewer
    var diarizedSpeakerID: Int? = nil
    var segments: [InterviewLiveTurnSegment] = []
    var interimText: String = ""
    var startedAt: Date = Date()
    var lastActivityAt: Date = Date()
    var phase: InterviewLiveTurnPhase = .collecting

    var committedText: String {
        segments.reduce("") { acc, seg in
            InterviewTurnCatcher.mergeTurnText(existing: acc, incoming: seg.text)
        }
    }

    var fullText: String {
        let base = committedText
        let trimmedInterim = interimText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInterim.isEmpty else { return base }
        return InterviewTurnCatcher.mergeTurnText(existing: base, incoming: trimmedInterim)
    }

    var fullTranslation: String? {
        let joined = segments
            .compactMap { $0.translated?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .reduce("") { acc, tr in
                InterviewTurnCatcher.mergeTurnText(existing: acc, incoming: tr)
            }
        return joined.isEmpty ? nil : joined
    }
}

struct InterviewSession: Codable, Equatable, Sendable {
    var targetRole: String = ""
    var companyName: String = ""
    var interviewType: InterviewType = .general
    var resumeSummary: String = ""
    var storyCards: [InterviewStoryCard] = InterviewStoryCard.starterCards
    var preparedGuideTitle: String? = nil
    var preparedAnswers: [InterviewPreparedAnswer] = []
    var qaItems: [InterviewQAItem] = []
    var reverseQuestions: [InterviewReverseQuestion] = InterviewReverseQuestion.defaultQuestions
    var autoGenerateAnswers: Bool = true
    var includeEnglishAnswer: Bool = false
    var pauseAnswerMatching: Bool = false
    var candidateSpeakerID: Int? = nil
    var interviewerSpeakerIDs: [Int] = []
    var turnSettleSeconds: Double = 2.0

    init(
        targetRole: String = "",
        companyName: String = "",
        interviewType: InterviewType = .general,
        resumeSummary: String = "",
        storyCards: [InterviewStoryCard] = InterviewStoryCard.starterCards,
        preparedGuideTitle: String? = nil,
        preparedAnswers: [InterviewPreparedAnswer] = [],
        qaItems: [InterviewQAItem] = [],
        reverseQuestions: [InterviewReverseQuestion] = InterviewReverseQuestion.defaultQuestions,
        autoGenerateAnswers: Bool = true,
        includeEnglishAnswer: Bool = false,
        pauseAnswerMatching: Bool = false,
        candidateSpeakerID: Int? = nil,
        interviewerSpeakerIDs: [Int] = [],
        turnSettleSeconds: Double = 2.0
    ) {
        self.targetRole = targetRole
        self.companyName = companyName
        self.interviewType = interviewType
        self.resumeSummary = resumeSummary
        self.storyCards = storyCards
        self.preparedGuideTitle = preparedGuideTitle
        self.preparedAnswers = preparedAnswers
        self.qaItems = qaItems
        self.reverseQuestions = reverseQuestions
        self.autoGenerateAnswers = autoGenerateAnswers
        self.includeEnglishAnswer = includeEnglishAnswer
        self.pauseAnswerMatching = pauseAnswerMatching
        self.candidateSpeakerID = candidateSpeakerID
        self.interviewerSpeakerIDs = interviewerSpeakerIDs
        self.turnSettleSeconds = turnSettleSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case targetRole, companyName, interviewType, resumeSummary, storyCards
        case preparedGuideTitle, preparedAnswers, qaItems, reverseQuestions
        case autoGenerateAnswers, includeEnglishAnswer, pauseAnswerMatching
        case candidateSpeakerID, interviewerSpeakerIDs, turnSettleSeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        targetRole = try c.decodeIfPresent(String.self, forKey: .targetRole) ?? ""
        companyName = try c.decodeIfPresent(String.self, forKey: .companyName) ?? ""
        interviewType = try c.decodeIfPresent(InterviewType.self, forKey: .interviewType) ?? .general
        resumeSummary = try c.decodeIfPresent(String.self, forKey: .resumeSummary) ?? ""
        storyCards = try c.decodeIfPresent([InterviewStoryCard].self, forKey: .storyCards) ?? InterviewStoryCard.starterCards
        preparedGuideTitle = try c.decodeIfPresent(String.self, forKey: .preparedGuideTitle)
        preparedAnswers = try c.decodeIfPresent([InterviewPreparedAnswer].self, forKey: .preparedAnswers) ?? []
        qaItems = try c.decodeIfPresent([InterviewQAItem].self, forKey: .qaItems) ?? []
        reverseQuestions = try c.decodeIfPresent([InterviewReverseQuestion].self, forKey: .reverseQuestions) ?? InterviewReverseQuestion.defaultQuestions
        autoGenerateAnswers = try c.decodeIfPresent(Bool.self, forKey: .autoGenerateAnswers) ?? true
        includeEnglishAnswer = try c.decodeIfPresent(Bool.self, forKey: .includeEnglishAnswer) ?? false
        pauseAnswerMatching = try c.decodeIfPresent(Bool.self, forKey: .pauseAnswerMatching) ?? false
        candidateSpeakerID = try c.decodeIfPresent(Int.self, forKey: .candidateSpeakerID)
        interviewerSpeakerIDs = try c.decodeIfPresent([Int].self, forKey: .interviewerSpeakerIDs) ?? []
        let rawSettle = try c.decodeIfPresent(Double.self, forKey: .turnSettleSeconds) ?? 2.0
        turnSettleSeconds = min(4.0, max(1.0, rawSettle))
    }

    var hasProfileContext: Bool {
        !targetRole.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !resumeSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Isolated 1-second stopwatch for tracking individual interview answer length
/// (green <= 90s ideal, orange 91-135s wrap-up cue, red > 135s too long) without invalidating parent views.
@MainActor
final class InterviewAnswerTimerStore: ObservableObject {
    @Published var elapsedSeconds: Int = 0
    @Published var isRunning: Bool = false

    private var timerTask: Task<Void, Never>?

    var paceColor: Color {
        if elapsedSeconds > 135 { return .red }
        if elapsedSeconds > 90 { return .orange }
        return .green
    }

    var guidanceLabel: String {
        if !isRunning && elapsedSeconds == 0 { return "답변 타이머" }
        if elapsedSeconds > 135 { return "마무리 권장" }
        if elapsedSeconds > 90 { return "핵심 정리" }
        return "적정 길이"
    }

    func toggle() {
        if isRunning { pause() } else { start() }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isRunning else { return }
                self.elapsedSeconds += 1
            }
        }
    }

    func pause() {
        timerTask?.cancel()
        timerTask = nil
        if isRunning { isRunning = false }
    }

    func restart() {
        pause()
        elapsedSeconds = 0
        start()
    }

    func reset() {
        pause()
        if elapsedSeconds != 0 { elapsedSeconds = 0 }
    }
}

/// Pure, unit-testable interview question classifier, STAR story matcher, prompt builder, and response parser.
enum InterviewAssistantEngine {
    struct StoryMatch: Identifiable, Equatable, Sendable {
        var id: UUID { card.id }
        var card: InterviewStoryCard
        var score: Int
        var matchedKeywords: [String]
    }

    static func classifyQuestion(_ raw: String) -> InterviewQuestionCategory {
        let lower = raw.lowercased()

        let introKeys = ["자기소개", "본인 소개", "소개해 주", "소개 부탁", "tell me about yourself", "walk me through your background", "introduce yourself"]
        if introKeys.contains(where: { lower.contains($0) }) { return .intro }

        let closingKeys = ["마지막으로", "궁금한 점", "질문 있으", "역질문", "any questions for us", "questions for me", "anything else you want to ask"]
        if closingKeys.contains(where: { lower.contains($0) }) { return .closing }

        let motivationKeys = ["지원 동기", "지원하신 이유", "왜 우리", "우리 회사", "관심을 갖게", "커리어 목표", "5년 후", "why do you want", "why this company", "why us", "why are you interested", "career goal"]
        if motivationKeys.contains(where: { lower.contains($0) }) { return .motivation }

        let challengeKeys = ["갈등", "충돌", "실패", "실수", "약점", "단점", "어려웠던", "힘들었던", "극복", "비판", "피드백", "conflict", "disagree", "failure", "mistake", "weakness", "difficult", "hardest", "challenge"]
        if challengeKeys.contains(where: { lower.contains($0) }) { return .challenge }

        let technicalKeys = ["아키텍처", "설계", "시스템", "성능", "지연", "트래픽", "확장성", "데이터베이스", "캐시", "동시성", "알고리즘", "장애", "보안", "llm", "ai", "모델", "인프라", "클라우드", "트레이드오프", "architecture", "system design", "scale", "scalability", "latency", "database", "distributed", "trade-off", "tradeoff", "debug", "outage", "security", "api"]
        if technicalKeys.contains(where: { lower.contains($0) }) { return .technical }

        let behavioralKeys = ["경험", "프로젝트", "사례", "어떻게 해결", "주도", "리더십", "협업", "성과", "tell me about a time", "tell me about a project", "describe a time", "give me an example", "share an example", "walk me through a project", "project you led", "leadership", "owned", "proud of"]
        if behavioralKeys.contains(where: { lower.contains($0) }) { return .behavioral }

        return .general
    }

    static func rankedStories(
        for question: String,
        category: InterviewQuestionCategory,
        stories: [InterviewStoryCard]
    ) -> [StoryMatch] {
        let qKeywords = extractTokens(from: question)
        return stories.map { card in
            var score = 0
            var matched: [String] = []
            if card.category == category {
                score += 6
            } else if category == .behavioral && (card.category == .challenge || card.category == .technical) {
                score += 2
            }
            let cardTokens = Set(extractTokens(from: card.combinedSearchText))
            let cardTagsLower = Set(card.tags.map { $0.lowercased() })
            for kw in qKeywords {
                if cardTagsLower.contains(kw) {
                    score += 5
                    matched.append(kw)
                } else if cardTokens.contains(kw) {
                    score += 3
                    matched.append(kw)
                } else if cardTokens.contains(where: { $0.count >= 3 && kw.count >= 3 && ($0.contains(kw) || kw.contains($0)) }) {
                    score += 2
                    matched.append(kw)
                }
            }
            // Gently deprioritize already-used stories so candidate showcases fresh examples first.
            if card.usedInInterview && score > 0 {
                score = max(1, score - 2)
            }
            var seen = Set<String>()
            let uniqueMatched = matched.filter { seen.insert($0).inserted }.prefix(4).map { $0 }
            return StoryMatch(card: card, score: score, matchedKeywords: uniqueMatched)
        }.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.card.usedInInterview != rhs.card.usedInInterview { return !lhs.card.usedInInterview }
            return lhs.card.title < rhs.card.title
        }
    }

    static func buildPrompt(
        question: String,
        translatedQuestion: String?,
        category: InterviewQuestionCategory,
        session: InterviewSession,
        matchedStories: [InterviewStoryCard],
        matchedPreparedAnswers: [InterviewPreparedAnswer] = [],
        lengthMode: InterviewAnswerLengthMode,
        recentTranscript: String,
        targetLanguageName: String,
        knowledgeContext: String? = nil
    ) -> (instructions: String, input: String) {
        let needEnglish = session.interviewType == .english
            || session.includeEnglishAnswer
            || lengthMode == .englishReply
            || isMostlyEnglish(question)
            || matchedPreparedAnswers.contains(where: { !$0.englishAnswer.isEmpty })

        let englishSchemaRule = needEnglish
            ? "\"englishScript\": \"3-4 crisp, natural spoken English sentences ready to say aloud right now.\""
            : "\"englishScript\": \"\""

        let instructions = """
        You are an elite real-time interview coach helping a job candidate answer live interview questions with confidence, clarity, and authenticity.
        Interview type: \(session.interviewType.label) — \(session.interviewType.promptDirective)
        Question category: \(category.label)
        Answer format: \(lengthMode.directive)
        Primary output language: \(targetLanguageName) (except englishScript which must be natural spoken English when requested).

        Rules:
        1. If the candidate's Pre-Prepared Answers are provided below, treat them as the PRIMARY SOURCE OF TRUTH: preserve the candidate's real stories, stance, phrasing style, and key points while adapting cleanly to the interviewer's exact wording or follow-up twist.
        2. Ground the answer in the candidate's real profile and STAR story cards when relevant. NEVER fabricate specific company names, years, or metrics not supported by the candidate's context; if a metric is missing, use a natural phrasing or bracketed cue like [구체 수치].
        3. Lead with a strong, direct 1-sentence conclusion (BLUF) the candidate can say immediately in the first 5 seconds.
        4. Provide 3–4 short, scannable spoken bullet points (STAR / structured evidence) — not long paragraphs.
        5. Include 1 likely follow-up question from the interviewer and a 1-line preparation tip.
        6. Return ONLY valid JSON (no markdown fences, no commentary) with exact keys:
        {"headline":"...","starBullets":["...","...","..."],\(englishSchemaRule),"likelyFollowUp":"..."}
        """

        var inputParts: [String] = []
        if !session.companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !session.targetRole.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            inputParts.append("Target Role: \(session.targetRole.isEmpty ? "(미입력)" : session.targetRole) | Company: \(session.companyName.isEmpty ? "(미입력)" : session.companyName)")
        }
        if !matchedPreparedAnswers.isEmpty {
            let prepText = matchedPreparedAnswers.prefix(2).map(\.promptSummary).joined(separator: "\n\n")
            inputParts.append("Candidate's Pre-Prepared Answers (PRIMARY SOURCE OF TRUTH):\n\(prepText)")
        }
        let trimmedResume = session.resumeSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedResume.isEmpty {
            inputParts.append("Candidate Resume / Key Achievements:\n\(String(trimmedResume.prefix(1200)))")
        }
        if !matchedStories.isEmpty {
            let storiesText = matchedStories.prefix(2).map(\.promptSummary).joined(separator: "\n")
            inputParts.append("Relevant Candidate STAR Stories:\n\(storiesText)")
        }
        if let knowledgeContext {
            let trimmedKnowledge = knowledgeContext.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedKnowledge.isEmpty {
                inputParts.append("Attached Knowledge Bank Reference Material:\n\(String(trimmedKnowledge.prefix(1500)))")
            }
        }
        let trimmedContext = recentTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContext.isEmpty {
            inputParts.append("Recent Interview Context:\n\(String(trimmedContext.suffix(500)))")
        }
        var qBlock = "Interviewer Question: \(question)"
        if let translatedQuestion, !translatedQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            qBlock += "\nQuestion Translation: \(translatedQuestion)"
        }
        inputParts.append(qBlock)

        return (instructions, inputParts.joined(separator: "\n\n"))
    }

    static func parseAnswer(
        from raw: String,
        lengthMode: InterviewAnswerLengthMode,
        matchedStoryTitles: [String],
        modelLabel: String
    ) -> InterviewAnswerDraft? {
        let stripped = stripThinkingAndFences(raw)
        guard !stripped.isEmpty else { return nil }

        struct RawPayload: Decodable {
            let headline: String?
            let starBullets: [String]?
            let bullets: [String]?
            let englishScript: String?
            let likelyFollowUp: String?
        }

        if let jsonSlice = extractJSONObject(from: stripped),
           let data = jsonSlice.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(RawPayload.self, from: data) {
            let headline = (decoded.headline ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let bullets = (decoded.starBullets ?? decoded.bullets ?? [])
                .map { cleanBullet($0) }
                .filter { !$0.isEmpty }
            let english = decoded.englishScript?.trimmingCharacters(in: .whitespacesAndNewlines)
            let followUp = decoded.likelyFollowUp?.trimmingCharacters(in: .whitespacesAndNewlines)
            if !headline.isEmpty || !bullets.isEmpty {
                return InterviewAnswerDraft(
                    headline: headline.isEmpty ? (bullets.first ?? stripped) : headline,
                    starBullets: bullets.isEmpty ? [headline] : Array(bullets.prefix(5)),
                    englishScript: (english?.isEmpty == false) ? english : nil,
                    likelyFollowUp: (followUp?.isEmpty == false) ? followUp : nil,
                    matchedStoryTitles: matchedStoryTitles,
                    modelLabel: modelLabel,
                    lengthMode: lengthMode,
                    generatedAt: Date()
                )
            }
        }

        // Graceful plain-text fallback for compact local models
        let lines = stripped
            .components(separatedBy: .newlines)
            .map { cleanBullet($0) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else { return nil }
        let rest = Array(lines.dropFirst().prefix(4))
        return InterviewAnswerDraft(
            headline: first,
            starBullets: rest.isEmpty ? [first] : rest,
            englishScript: nil,
            likelyFollowUp: nil,
            matchedStoryTitles: matchedStoryTitles,
            modelLabel: modelLabel,
            lengthMode: lengthMode,
            generatedAt: Date()
        )
    }

    private static func extractTokens(from text: String) -> [String] {
        let lower = text.lowercased()
        let raw = lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        let stop: Set<String> = [
            "the", "and", "for", "with", "that", "this", "from", "have", "your", "about", "what", "how", "when", "where", "tell", "would", "could",
            "그리고", "그래서", "하지만", "어떻게", "무엇", "대해", "있나요", "해주세요", "말씀해", "경우", "부분", "가장"
        ]
        return raw.filter { !stop.contains($0) }
    }

    private static func isMostlyEnglish(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return false }
        let asciiLetters = letters.filter { $0.isASCII }
        return Double(asciiLetters.count) / Double(letters.count) >= 0.65
    }

    private static func stripThinkingAndFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let thinkRegex = try? NSRegularExpression(pattern: #"(?is)<think>.*?</think>"#) {
            text = thinkRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        text = text
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text
    }

    private static func extractJSONObject(from text: String) -> String? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end else { return nil }
        return String(text[start...end])
    }

    private static func cleanBullet(_ line: String) -> String {
        var s = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["- ", "• ", "* ", "· "] {
            if s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return s
    }
}

/// Deterministic, zero-latency parser for pre-written interview answer guides (`.md` / `.txt`),
/// supporting structured master guides (`### ★. Question`, `### 1. Question`, `**영어 답변**`, `**한글 해설**`,
/// `**꼬리 질문 대비**`, `**백업 버전**`, `**핵심 키워드**`) as well as generic `Q:`/`A:` and `##` Q&A markdown.
enum InterviewPreparedAnswerParser {
    static func parse(_ rawMarkdown: String) -> InterviewPreparedGuideParseResult {
        let normalized = rawMarkdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var guideTitle: String? = nil
        var targetRoleHint: String? = nil
        var companyHint: String? = nil

        for line in lines.prefix(25) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if guideTitle == nil, trimmed.hasPrefix("# ") {
                guideTitle = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            let cleanedMeta = trimmed
                .replacingOccurrences(of: ">", with: "")
                .replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespaces)
            if targetRoleHint == nil,
               let range = cleanedMeta.range(of: "타겟 포지션:") ?? cleanedMeta.range(of: "지원 포지션:") ?? cleanedMeta.range(of: "Target Role:", options: .caseInsensitive) {
                let value = String(cleanedMeta[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty {
                    targetRoleHint = value
                    if let arrowRange = value.range(of: "→") ?? value.range(of: "->") {
                        let afterArrow = String(value[arrowRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                        let companyToken = afterArrow.components(separatedBy: CharacterSet(charactersIn: "(/|")).first?
                            .trimmingCharacters(in: .whitespaces) ?? ""
                        if !companyToken.isEmpty {
                            companyHint = companyToken
                        }
                    }
                }
            }
            if companyHint == nil,
               let range = cleanedMeta.range(of: "지원 회사:") ?? cleanedMeta.range(of: "Company:", options: .caseInsensitive) {
                let value = String(cleanedMeta[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty { companyHint = value }
            }
        }

        // Strategy 1: Structured `###` question sections (e.g. Anthropic 20-question master guide)
        let hasH3Sections = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("### ") }
        if hasH3Sections {
            let answers = parseHeadingSections(lines: lines, questionPrefix: "### ", partPrefix: "## ")
            if !answers.isEmpty {
                return InterviewPreparedGuideParseResult(
                    guideTitle: guideTitle,
                    targetRoleHint: targetRoleHint,
                    companyHint: companyHint,
                    answers: answers
                )
            }
        }

        // Strategy 2: `##` question sections
        let hasH2Sections = lines.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("## ") }
        if hasH2Sections {
            let answers = parseHeadingSections(lines: lines, questionPrefix: "## ", partPrefix: "# ")
            if !answers.isEmpty {
                return InterviewPreparedGuideParseResult(
                    guideTitle: guideTitle,
                    targetRoleHint: targetRoleHint,
                    companyHint: companyHint,
                    answers: answers
                )
            }
        }

        // Strategy 3: Generic `Q:` / `A:` or `Q1.` plain text format
        let qaFallback = parsePlainQA(lines: lines)
        return InterviewPreparedGuideParseResult(
            guideTitle: guideTitle,
            targetRoleHint: targetRoleHint,
            companyHint: companyHint,
            answers: qaFallback
        )
    }

    private static func parseHeadingSections(
        lines: [String],
        questionPrefix: String,
        partPrefix: String
    ) -> [InterviewPreparedAnswer] {
        var currentPart = ""
        var currentHeader: String? = nil
        var currentBodyLines: [String] = []
        var results: [InterviewPreparedAnswer] = []

        func flushCurrent() {
            guard let header = currentHeader else { return }
            if let entry = buildPreparedAnswer(header: header, partTitle: currentPart, bodyLines: currentBodyLines) {
                results.append(entry)
            }
            currentHeader = nil
            currentBodyLines = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(questionPrefix) {
                flushCurrent()
                currentHeader = String(trimmed.dropFirst(questionPrefix.count)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if partPrefix != questionPrefix,
               trimmed.hasPrefix(partPrefix),
               !trimmed.hasPrefix(questionPrefix) {
                flushCurrent()
                currentPart = String(trimmed.dropFirst(partPrefix.count)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if currentHeader != nil {
                currentBodyLines.append(line)
            }
        }
        flushCurrent()
        return results
    }

    private static func buildPreparedAnswer(
        header: String,
        partTitle: String,
        bodyLines: [String]
    ) -> InterviewPreparedAnswer? {
        let (badge, question) = splitBadgeAndQuestion(header)
        guard !question.isEmpty else { return nil }

        enum SubSection {
            case none
            case english
            case korean
            case followUp
        }

        var section: SubSection = .none
        var englishParagraphs: [String] = []
        var englishBuffer: [String] = []
        var koreanNotes: [String] = []
        var followUpLines: [String] = []
        var keywords: [String] = []
        var durationHint: String? = nil
        var fallbackBody: [String] = []

        func flushEnglishBuffer() {
            guard !englishBuffer.isEmpty else { return }
            let joined = englishBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                englishParagraphs.append(joined)
            }
            englishBuffer = []
        }

        for rawLine in bodyLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed == "---" || trimmed == "***" {
                continue
            }

            // Detect keywords line: `**핵심 키워드:** `a` · `b``
            if trimmed.contains("핵심 키워드") || trimmed.lowercased().hasPrefix("**keywords") || trimmed.lowercased().hasPrefix("keywords:") {
                flushEnglishBuffer()
                section = .none
                keywords.append(contentsOf: extractKeywords(from: trimmed))
                continue
            }

            // Detect backup version callout inside blockquote: `> **백업 버전 ...**`
            if trimmed.hasPrefix(">") && (trimmed.contains("백업 버전") || trimmed.lowercased().contains("backup")) {
                flushEnglishBuffer()
                section = .followUp
                let cleaned = stripBlockquotePrefix(trimmed).replacingOccurrences(of: "**", with: "")
                if !cleaned.isEmpty { followUpLines.append(cleaned) }
                continue
            }

            // Detect subsection headings: `**영어 답변 ...**`, `**한글 해설**`, `**꼬리 질문 대비 ...**`
            if trimmed.hasPrefix("**") && trimmed.contains("**") {
                let plainHeading = trimmed.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
                let lowerHeading = plainHeading.lowercased()
                if lowerHeading.contains("영어 답변") || lowerHeading.contains("답변 스크립트") || lowerHeading.contains("english answer") || lowerHeading.contains("answer script") || lowerHeading.hasPrefix("답변") {
                    flushEnglishBuffer()
                    section = .english
                    if durationHint == nil {
                        durationHint = extractDurationHint(from: plainHeading)
                    }
                    continue
                }
                if lowerHeading.contains("한글 해설") || lowerHeading.contains("핵심 해설") || lowerHeading.contains("해설") || lowerHeading.contains("key points") || lowerHeading.contains("korean") {
                    flushEnglishBuffer()
                    section = .korean
                    continue
                }
                if lowerHeading.contains("꼬리 질문") || lowerHeading.contains("꼬리질문") || lowerHeading.contains("follow-up") || lowerHeading.contains("follow up") || lowerHeading.contains("백업") {
                    flushEnglishBuffer()
                    section = .followUp
                    followUpLines.append(plainHeading)
                    continue
                }
            }

            if trimmed.isEmpty {
                if section == .english {
                    flushEnglishBuffer()
                }
                continue
            }

            switch section {
            case .english:
                let cleaned = stripBlockquotePrefix(trimmed)
                if cleaned.isEmpty {
                    flushEnglishBuffer()
                } else {
                    englishBuffer.append(cleaned)
                }
            case .korean:
                let bullet = stripBulletAndBoldMarkers(trimmed)
                if !bullet.isEmpty {
                    koreanNotes.append(bullet)
                }
            case .followUp:
                let cleaned = stripBlockquotePrefix(trimmed).replacingOccurrences(of: "**", with: "")
                if !cleaned.isEmpty {
                    followUpLines.append(cleaned)
                }
            case .none:
                let cleaned = stripBlockquotePrefix(trimmed)
                if !cleaned.isEmpty {
                    fallbackBody.append(cleaned)
                }
            }
        }
        flushEnglishBuffer()

        var englishText = englishParagraphs.joined(separator: "\n\n")
        if englishText.isEmpty && koreanNotes.isEmpty && !fallbackBody.isEmpty {
            englishText = fallbackBody.joined(separator: "\n")
        }
        englishText = stripOuterQuotes(englishText)

        let followUpText = stripOuterQuotes(followUpLines.joined(separator: "\n"))
        guard !englishText.isEmpty || !koreanNotes.isEmpty || !followUpText.isEmpty else {
            return nil
        }

        let category = InterviewAssistantEngine.classifyQuestion(question + " " + partTitle)
        var seenKW = Set<String>()
        let uniqueKeywords = keywords.filter { seenKW.insert($0.lowercased()).inserted }

        return InterviewPreparedAnswer(
            badge: badge,
            partTitle: partTitle,
            question: question,
            englishAnswer: englishText,
            koreanNotes: koreanNotes,
            followUpOrBackup: followUpText,
            keywords: uniqueKeywords,
            estimatedDuration: durationHint,
            category: category
        )
    }

    private static func parsePlainQA(lines: [String]) -> [InterviewPreparedAnswer] {
        var results: [InterviewPreparedAnswer] = []
        var currentQ: String? = nil
        var currentBadge = ""
        var currentALines: [String] = []
        var idx = 0

        func flush() {
            guard let q = currentQ else { return }
            let body = currentALines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty && !body.isEmpty {
                results.append(InterviewPreparedAnswer(
                    badge: currentBadge,
                    question: q,
                    englishAnswer: stripOuterQuotes(body),
                    category: InterviewAssistantEngine.classifyQuestion(q)
                ))
            }
            currentQ = nil
            currentBadge = ""
            currentALines = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let match = matchQuestionPrefix(trimmed) {
                flush()
                idx += 1
                currentBadge = match.badge.isEmpty ? "\(idx)" : match.badge
                currentQ = match.question
                continue
            }
            if currentQ != nil {
                var content = trimmed
                for aPrefix in ["A:", "A.", "답변:", "Answer:"] {
                    if content.lowercased().hasPrefix(aPrefix.lowercased()) {
                        content = String(content.dropFirst(aPrefix.count)).trimmingCharacters(in: .whitespaces)
                        break
                    }
                }
                if !content.isEmpty {
                    currentALines.append(content)
                }
            }
        }
        flush()
        return results
    }

    private static func matchQuestionPrefix(_ line: String) -> (badge: String, question: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"^(?:Q(\d*)\s*[\.:]\s*|(\d+)\.\s+)(.+)$"#, options: .caseInsensitive) else {
            return nil
        }
        let ns = line as NSString
        guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let q = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
        guard q.count >= 4 else { return nil }
        let b1 = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
        let b2 = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
        return (b1.isEmpty ? b2 : b1, q)
    }

    private static func splitBadgeAndQuestion(_ raw: String) -> (badge: String, question: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if let regex = try? NSRegularExpression(pattern: #"^([★⭐]|Q?\d+)\s*[\.\)]\s*(.+)$"#, options: .caseInsensitive) {
            let ns = trimmed as NSString
            if let m = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) {
                let badge = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let question = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                return (badge, question)
            }
        }
        return ("", trimmed)
    }

    private static func stripBlockquotePrefix(_ line: String) -> String {
        var s = line.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(">") {
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    private static func stripBulletAndBoldMarkers(_ line: String) -> String {
        var s = stripBlockquotePrefix(line)
        for prefix in ["- ", "• ", "* ", "· "] {
            if s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }
        return s.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }

    private static func stripOuterQuotes(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("“") && s.hasSuffix("”")) {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    private static func extractDurationHint(from heading: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"약\s*\d+\s*초|\d+\s*[-~]\s*\d+\s*초|\d+\s*sec"#, options: .caseInsensitive) else {
            return nil
        }
        let ns = heading as NSString
        guard let m = regex.firstMatch(in: heading, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range)
    }

    private static func extractKeywords(from line: String) -> [String] {
        // Prefer backtick-delimited keyword chips: `foo` · `bar`
        if let regex = try? NSRegularExpression(pattern: #"`([^`]+)`"#) {
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                return matches
                    .map { ns.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        }
        let stripped = line.replacingOccurrences(of: "**", with: "")
        let body = stripped.components(separatedBy: ":").dropFirst().joined(separator: ":")
        return body
            .components(separatedBy: CharacterSet(charactersIn: "·,|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

/// Thread-safe on-device Apple NaturalLanguage embedding scorer (sentence embedding with word-embedding average fallback).
/// Runs completely locally (<2ms per query with vector caching) and gracefully no-ops if embedding assets are unavailable.
final class InterviewSemanticEmbedder: @unchecked Sendable {
    static let shared = InterviewSemanticEmbedder()

    private let lock = NSLock()
    private lazy var sentenceEmbedding: NLEmbedding? = NLEmbedding.sentenceEmbedding(for: .english)
    private lazy var wordEmbedding: NLEmbedding? = NLEmbedding.wordEmbedding(for: .english)
    private var vectorCache: [String: [Double]] = [:]

    func cosineSimilarity(between a: String, and b: String) -> Double? {
        guard let va = normalizedVector(for: a), let vb = normalizedVector(for: b),
              va.count == vb.count, !va.isEmpty else { return nil }
        var dot = 0.0
        for i in 0..<va.count {
            dot += va[i] * vb[i]
        }
        return dot
    }

    private func normalizedVector(for raw: String) -> [Double]? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard key.count >= 4 else { return nil }
        // Fast skip for pure non-ASCII (e.g. Korean-only) queries since NLEmbedding(.english) only embeds English words.
        guard key.unicodeScalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) }) else { return nil }

        lock.lock()
        defer { lock.unlock() }

        if let cached = vectorCache[key] {
            return cached
        }

        // Apple NaturalLanguage NLEmbedding is NOT thread-safe across concurrent calls;
        // serialize access under `lock` and prefer lightweight wordEmbedding (zero XPC asset daemon calls).
        var rawVec: [Double]? = nil
        if let word = wordEmbedding {
            let tokens = key
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 3 && $0.unicodeScalars.allSatisfy(\.isASCII) }
            var sum: [Double] = []
            var count = 0
            for tok in tokens.prefix(12) {
                if let wv = word.vector(for: tok), !wv.isEmpty {
                    if sum.isEmpty { sum = wv }
                    else if sum.count == wv.count {
                        for i in 0..<wv.count { sum[i] += wv[i] }
                    }
                    count += 1
                }
            }
            if count > 0 {
                rawVec = sum
            }
        } else if let sent = sentenceEmbedding, let v = sent.vector(for: key), !v.isEmpty {
            rawVec = v
        }

        guard let vec = rawVec, !vec.isEmpty else { return nil }
        var normSq = 0.0
        for x in vec { normSq += x * x }
        let norm = sqrt(normSq)
        guard norm > 1e-9 else { return nil }
        let unit = vec.map { $0 / norm }

        if vectorCache.count > 400 { vectorCache.removeAll(keepingCapacity: true) }
        vectorCache[key] = unit
        return unit
    }
}

/// Multi-signal hybrid matcher (Stage 1 <3ms local + Stage 2 optional fast LLM reranker)
/// combining BM25 IDF lexical scoring, EN↔KO interview concept graph, STT-resilient fuzzy/stemming,
/// and on-device Apple NLEmbedding semantic cosine similarity.
enum InterviewPreparedAnswerMatcher {
    private struct PreparedDoc {
        let item: InterviewPreparedAnswer
        let normalizedTitle: String
        let titleTokens: Set<String>
        let keywordTokens: Set<String>
        let koreanTokens: Set<String>
        let bodyTokens: Set<String>
        let allTokens: Set<String>
        let concepts: Set<String>
        let titleTrigrams: Set<String>
        let embeddingText: String
    }

    private final class PreparedCorpusCache: @unchecked Sendable {
        static let shared = PreparedCorpusCache()
        private let lock = NSLock()
        private var lastFingerprint: Int = 0
        private var lastCount: Int = -1
        private var cachedDocs: [PreparedDoc] = []
        private var cachedTokenDF: [String: Int] = [:]
        private var cachedConceptDF: [String: Int] = [:]

        func corpus(for preparedAnswers: [InterviewPreparedAnswer]) -> (docs: [PreparedDoc], tokenDF: [String: Int], conceptDF: [String: Int]) {
            var h = Hasher()
            for item in preparedAnswers {
                h.combine(item.id)
                h.combine(item.question)
                h.combine(item.keywords.count)
                h.combine(item.englishAnswer.count)
                h.combine(item.koreanNotes.count)
                h.combine(item.followUpOrBackup.count)
                h.combine(item.partTitle)
            }
            let fp = h.finalize()
            lock.lock()
            if lastCount == preparedAnswers.count && lastFingerprint == fp {
                var refreshed = cachedDocs
                let tokenDF = cachedTokenDF
                let conceptDF = cachedConceptDF
                lock.unlock()
                if refreshed.count == preparedAnswers.count {
                    for i in 0..<refreshed.count where refreshed[i].item.id == preparedAnswers[i].id {
                        let old = refreshed[i]
                        refreshed[i] = PreparedDoc(
                            item: preparedAnswers[i],
                            normalizedTitle: old.normalizedTitle,
                            titleTokens: old.titleTokens,
                            keywordTokens: old.keywordTokens,
                            koreanTokens: old.koreanTokens,
                            bodyTokens: old.bodyTokens,
                            allTokens: old.allTokens,
                            concepts: old.concepts,
                            titleTrigrams: old.titleTrigrams,
                            embeddingText: old.embeddingText
                        )
                    }
                    return (refreshed, tokenDF, conceptDF)
                }
            } else {
                lock.unlock()
            }

            let docs: [PreparedDoc] = preparedAnswers.map { item in
                let normTitle = InterviewPreparedAnswerMatcher.normalizeSTTAndCompounds(item.question)
                let normKeywords = item.keywords.map { InterviewPreparedAnswerMatcher.normalizeSTTAndCompounds($0) }.joined(separator: " ")
                let normKorean = InterviewPreparedAnswerMatcher.normalizeSTTAndCompounds(item.koreanNotes.joined(separator: " "))
                let normBody = InterviewPreparedAnswerMatcher.normalizeSTTAndCompounds(item.englishAnswer + " " + item.followUpOrBackup)
                let normPart = InterviewPreparedAnswerMatcher.normalizeSTTAndCompounds(item.partTitle)

                let titleSet = Set(InterviewPreparedAnswerMatcher.extractStemmedTokens(from: normTitle))
                let kwSet = Set(InterviewPreparedAnswerMatcher.extractStemmedTokens(from: normKeywords))
                let koSet = Set(InterviewPreparedAnswerMatcher.extractStemmedTokens(from: normKorean + " " + normPart))
                let bodySet = Set(InterviewPreparedAnswerMatcher.extractStemmedTokens(from: normBody))
                let allSet = titleSet.union(kwSet).union(koSet).union(bodySet)

                let fullConceptSource = [normTitle, normKeywords, normKorean, normBody, normPart].joined(separator: " ")
                let concepts = InterviewPreparedAnswerMatcher.detectConcepts(in: fullConceptSource)
                let embedText = [item.question, item.keywords.prefix(4).joined(separator: ", ")]
                    .filter { !$0.isEmpty }
                    .joined(separator: " — ")

                return PreparedDoc(
                    item: item,
                    normalizedTitle: normTitle,
                    titleTokens: titleSet,
                    keywordTokens: kwSet,
                    koreanTokens: koSet,
                    bodyTokens: bodySet,
                    allTokens: allSet,
                    concepts: concepts,
                    titleTrigrams: InterviewPreparedAnswerMatcher.characterTrigrams(from: normTitle),
                    embeddingText: embedText
                )
            }

            var tokenDF: [String: Int] = [:]
            var conceptDF: [String: Int] = [:]
            for doc in docs {
                for tok in doc.allTokens { tokenDF[tok, default: 0] += 1 }
                for cid in doc.concepts { conceptDF[cid, default: 0] += 1 }
            }

            lock.lock()
            lastFingerprint = fp
            lastCount = preparedAnswers.count
            cachedDocs = docs
            cachedTokenDF = tokenDF
            cachedConceptDF = conceptDF
            lock.unlock()
            return (docs, tokenDF, conceptDF)
        }
    }
    struct Match: Identifiable, Equatable, Sendable {
        var id: UUID { answer.id }
        var answer: InterviewPreparedAnswer
        var score: Int
        var confidencePercent: Int
        var matchedTerms: [String]
        var matchReason: String? = nil
    }

    struct RerankDecision: Equatable, Sendable {
        var bestAnswerID: UUID
        var runnerUpAnswerID: UUID?
        var confidencePercent: Int
        var reason: String
    }

    /// Cross-lingual EN↔KO interview concept clusters for instant paraphrase & translation matching.
    private struct ConceptCluster {
        let id: String
        let displayLabel: String
        let triggers: [String]
    }

    private static let conceptClusters: [ConceptCluster] = [
        ConceptCluster(id: "why_company", displayLabel: "지원동기", triggers: [
            "why anthropic", "why join", "why this company", "why us", "why here", "join anthropic", "work at anthropic",
            "지원 동기", "지원하신 이유", "왜 우리", "합류하고 싶", "관심을 갖게"
        ]),
        ConceptCluster(id: "leave_current", displayLabel: "이직 이유", triggers: [
            "same impact", "current company", "current role", "why leave", "leaving aws", "leave aws",
            "leaving your current", "move on from", "moving on", "why are you leaving", "looking to leave",
            "why switch", "stay at aws", "stay at your current", "horizontal cloud", "transfer internally", "bedrock",
            "이직 이유", "떠나려고", "현재 회사", "현 직장", "옮기려는", "왜 나오", "같은 임팩트"
        ]),
        ConceptCluster(id: "motivation", displayLabel: "업무 원동력", triggers: [
            "motivates you", "motivate you", "what drives you", "energizes you", "energize", "unsolved problem",
            "breakthrough", "passion", "fulfilling", "most rewarding", "what keeps you going",
            "동기부여", "원동력", "에너지", "보람", "가장 즐거운", "동기"
        ]),
        ConceptCluster(id: "values_principles", displayLabel: "판단 원칙", triggers: [
            "what values", "core values", "guiding principles", "principles guide", "competing goods",
            "intellectual honesty", "long-term trust", "ethical", "north star",
            "가치관", "원칙", "판단 기준", "중요하게 생각", "신념"
        ]),
        ConceptCluster(id: "incomplete_info", displayLabel: "불완전한 정보", triggers: [
            "incomplete information", "incomplete data", "limited information", "without full data",
            "not enough data", "missing data", "ambiguous data", "uncertainty", "uncertain", "reversible call", "proxy signals",
            "불완전한 정보", "데이터가 부족", "정보가 부족", "불확실", "모호한 상황", "확실하지 않"
        ]),
        ConceptCluster(id: "tradeoff", displayLabel: "트레이드오프", triggers: [
            "trade-off", "trade off", "tradeoff", "compromise", "sacrifice", "scale vs quality", "scale versus quality",
            "quality vs scale", "depth vs", "give up reach", "curated group", "prioritize", "competing priorities",
            "트레이드오프", "절충", "포기해야", "양자택일", "규모와 품질", "확장성과 품질", "우선순위"
        ]),
        ConceptCluster(id: "ethics_business", displayLabel: "옳은 일 vs 성과", triggers: [
            "right thing", "business goals", "business goal", "short-term kpi", "short-term revenue",
            "short-term target", "big vs small partner", "small partner", "merit", "conflicted with business",
            "올바른 일", "비즈니스 목표", "단기 매출", "단기 성과", "단기 목표", "원칙과 매출"
        ]),
        ConceptCluster(id: "no_right_answer", displayLabel: "정답 없는 결정", triggers: [
            "no clear right answer", "no right answer", "no single right answer", "gray area", "grey area",
            "judgment call", "global vs local", "localized path", "subjective decision",
            "정답이 없", "명확한 답이 없", "정답 없는", "애매한 결정", "현지화"
        ]),
        ConceptCluster(id: "challenged_judgment", displayLabel: "판단 반박 대응", triggers: [
            "challenges your judgment", "challenge your judgment", "challenged your decision", "questioned your judgment",
            "pushback on your decision", "get defensive", "don't get defensive", "let the data decide",
            "판단에 이의", "반박당", "도전받", "의문을 제기", "방어적"
        ]),
        ConceptCluster(id: "wrong_mistake", displayLabel: "실수·오판", triggers: [
            "when you were wrong", "time you were wrong", "made a mistake", "biggest mistake", "bad call",
            "misjudged", "miscalculated", "got it wrong", "failed", "failure", "over-invested", "hype vs",
            "틀렸던", "잘못 판단", "오판", "실수", "실패", "과대평가", "과투자"
        ]),
        ConceptCluster(id: "changed_mind", displayLabel: "생각·입장 변화", triggers: [
            "changed your mind", "change your mind", "changed mind", "reconsidered", "updated your belief",
            "skeptical", "surprised you", "proved you wrong", "adoption speed", "korean llm",
            "생각을 바꾼", "입장을 바꾼", "마음을 바꾼", "관점이 바뀐", "생각이 달라진"
        ]),
        ConceptCluster(id: "difficult_feedback", displayLabel: "어려운 피드백", triggers: [
            "difficult feedback", "hardest feedback", "tough feedback", "critical feedback", "constructive criticism",
            "criticism", "critique", "blind spot", "time-box", "solve alone", "share at 60",
            "어려운 피드백", "뼈아픈 피드백", "비판", "지적", "피드백", "혼자 해결"
        ]),
        ConceptCluster(id: "weakness_improve", displayLabel: "약점·개선점", triggers: [
            "trying to improve", "still improve", "working on improving", "weakness", "weaknesses",
            "growth area", "area for improvement", "development area", "struggle with", "expand network", "tech bubble",
            "개선하고 있", "보완하고 싶", "약점", "단점", "부족한 점", "네트워크 확장"
        ]),
        ConceptCluster(id: "disagreement_colleague", displayLabel: "동료·매니저 갈등", triggers: [
            "disagreement with a colleague", "disagreed with a colleague", "disagree with a manager",
            "conflict with", "clashed with", "coworker", "different kpis", "two-step funnel", "pdm",
            "동료와 갈등", "매니저와 갈등", "의견 충돌", "의견 대립", "갈등 해결"
        ]),
        ConceptCluster(id: "different_values", displayLabel: "다른 가치관 협업", triggers: [
            "whose values were different", "different values", "different working style", "different perspective",
            "different priorities", "wide reach vs", "sales lead", "speed vs honesty",
            "가치관이 다른", "성향이 다른", "일하는 방식이 다른", "다른 가치관"
        ]),
        ConceptCluster(id: "team_over_self", displayLabel: "팀 우선·양보", triggers: [
            "team's success ahead", "ahead of your own", "put the team first", "team over yourself",
            "give credit", "gave credit", "stepped back", "ego", "new teammate", "help others grow",
            "팀의 성공", "공로", "양보", "팀을 우선", "팀원 성장"
        ]),
        ConceptCluster(id: "ai_future_excite", displayLabel: "AI 미래 기대", triggers: [
            "excites you most", "excited about the future", "future of ai", "optimistic about ai",
            "hopeful about ai", "positive impact of ai", "what humans do best", "closing gaps", "life sciences",
            "가장 기대", "ai의 미래", "기대되는 점", "긍정적 변화", "격차 해소"
        ]),
        ConceptCluster(id: "ai_concern_risk", displayLabel: "AI 우려·위험", triggers: [
            "concerns you most", "worry you", "worries you", "scares you", "advanced ai", "risks of ai",
            "biggest risk", "social shock", "layoffs", "job displacement", "retrain and adapt",
            "우려", "걱정", "위험", "사회적 충격", "감원", "부작용"
        ]),
        ConceptCluster(id: "disagree_company", displayLabel: "회사 입장 이견", triggers: [
            "anthropic's positions", "disagree with any of", "disagree with anthropic", "get wrong",
            "push back on", "open-weight", "open weight", "open-source", "open source", "frontier closed", "regulated companies",
            "입장에 이견", "동의하지 않", "오픈 웨이트", "오픈소스", "비공개 정책", "규제 기업"
        ]),
        ConceptCluster(id: "balance_safety", displayLabel: "혁신·상업성·안전 균형", triggers: [
            "balance innovation", "commercial pressure", "safety and", "profit vs safety", "speed vs safety",
            "short-term profit", "stay healthy as a business", "humanity", "social good",
            "혁신과 안전", "상업적 압박", "수익과 안전", "안전과 발전", "단기 이익"
        ]),
        ConceptCluster(id: "intro_background", displayLabel: "자기소개", triggers: [
            "tell me about yourself", "introduce yourself", "walk me through your background", "walk me through your resume",
            "자기소개", "본인 소개", "경력 소개"
        ]),
        ConceptCluster(id: "system_design", displayLabel: "기술·아키텍처", triggers: [
            "system design", "architecture", "scalability", "low latency", "distributed", "outage",
            "아키텍처", "시스템 설계", "장애 대응", "성능 최적화"
        ])
    ]

    static func rank(
        question: String,
        translatedQuestion: String? = nil,
        category: InterviewQuestionCategory? = nil,
        preparedAnswers: [InterviewPreparedAnswer]
    ) -> [Match] {
        let combinedQuery = [question, translatedQuestion ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !combinedQuery.isEmpty, !preparedAnswers.isEmpty else {
            return preparedAnswers.map { Match(answer: $0, score: 0, confidencePercent: 0, matchedTerms: []) }
        }

        let normalizedQuery = normalizeSTTAndCompounds(combinedQuery)
        let normalizedQuestionOnly = normalizeSTTAndCompounds(question)
        let resolvedCategory = category ?? InterviewAssistantEngine.classifyQuestion(normalizedQuery)
        let queryTokens = extractStemmedTokens(from: normalizedQuery)
        let queryTokenSet = Set(queryTokens)
        let queryConcepts = detectConcepts(in: normalizedQuery)
        let queryTrigrams = characterTrigrams(from: normalizedQuestionOnly)
        let compactQuery = compactAlnum(normalizedQuery)

        // Precompute document-level fields and IDF tables across all prepared answers (cached across interim ticks)
        let corpus = PreparedCorpusCache.shared.corpus(for: preparedAnswers)
        let docs = corpus.docs
        let tokenDF = corpus.tokenDF
        let conceptDF = corpus.conceptDF
        let nDocs = Double(max(1, docs.count))

        func idf(for token: String) -> Double {
            let df = Double(tokenDF[token] ?? 0)
            // Standard BM25+ IDF with smooth floor so corpus-ubiquitous terms ("aws", "ai") are heavily down-weighted
            return log((nDocs - df + 0.5) / (df + 0.5) + 1.0)
        }

        func conceptIDF(for conceptID: String) -> Double {
            let df = Double(conceptDF[conceptID] ?? 1)
            return log((nDocs - df + 0.5) / (df + 0.5) + 1.0)
        }

        let embedder = InterviewSemanticEmbedder.shared

        return docs.map { doc in
            let item = doc.item
            var scoreFloat = 0.0
            var matchedTerms: [String] = []
            var matchedConcepts: [String] = []

            // 1. Direct exact / substring phrase match against normalized prepared question title
            let compactTitle = compactAlnum(doc.normalizedTitle)
            if compactTitle.count >= 8 && (compactQuery.contains(compactTitle) || compactTitle.contains(compactQuery)) {
                scoreFloat += 42.0
            }

            // 2. BM25 IDF-weighted field scoring (Title > Keywords > Korean Notes > Body)
            var titleHitIDF = 0.0
            var titleTotalIDF = 0.0
            for t in doc.titleTokens { titleTotalIDF += idf(for: t) }

            var bodyHitCount = 0
            for token in queryTokenSet {
                let w = idf(for: token)
                if doc.titleTokens.contains(token) {
                    scoreFloat += 7.5 * w
                    titleHitIDF += w
                    matchedTerms.append(token)
                } else if token.count >= 4,
                          doc.titleTokens.contains(where: { $0.count >= 4 && ($0.hasPrefix(token) || token.hasPrefix($0)) }) {
                    scoreFloat += 5.0 * w
                    titleHitIDF += 0.7 * w
                    matchedTerms.append(token)
                } else if doc.keywordTokens.contains(token) {
                    scoreFloat += 5.2 * w
                    matchedTerms.append(token)
                } else if doc.koreanTokens.contains(token) {
                    scoreFloat += 3.8 * w
                    matchedTerms.append(token)
                } else if doc.bodyTokens.contains(token) {
                    bodyHitCount += 1
                    if bodyHitCount <= 6 {
                        scoreFloat += 2.2 * w
                        matchedTerms.append(token)
                    }
                }
            }

            // Title IDF coverage bonus (rewards matching the core discriminating words of the prepared question!)
            if titleTotalIDF > 0 && titleHitIDF > 0 {
                let coverage = titleHitIDF / titleTotalIDF
                if coverage >= 0.65 { scoreFloat += 18.0 }
                else if coverage >= 0.40 { scoreFloat += 9.5 }
                else if coverage >= 0.25 { scoreFloat += 4.5 }
            }

            // Explicit multi-word keyword phrase hit
            for kw in item.keywords {
                let normKW = normalizeSTTAndCompounds(kw)
                if normKW.count >= 4 && normalizedQuery.contains(normKW) {
                    scoreFloat += 11.0
                    matchedTerms.append(kw)
                }
            }

            // 3. Bilingual EN↔KO Concept Graph alignment (IDF-weighted!)
            let sharedConcepts = queryConcepts.intersection(doc.concepts)
            for cid in sharedConcepts {
                let cw = max(0.8, conceptIDF(for: cid))
                scoreFloat += 11.5 * cw
                if let label = conceptClusters.first(where: { $0.id == cid })?.displayLabel {
                    matchedConcepts.append(label)
                }
            }

            // 4. STT-resilient Character 3-Gram Dice similarity on question titles
            if !queryTrigrams.isEmpty && !doc.titleTrigrams.isEmpty {
                let inter = Double(queryTrigrams.intersection(doc.titleTrigrams).count)
                let dice = (2.0 * inter) / Double(queryTrigrams.count + doc.titleTrigrams.count)
                if dice >= 0.28 {
                    scoreFloat += (dice - 0.20) * 32.0
                }
            }

            // 5. On-device Apple NaturalLanguage Neural Semantic Similarity (NLEmbedding)
            if let sim = embedder.cosineSimilarity(between: normalizedQuestionOnly, and: doc.embeddingText),
               sim >= 0.44 {
                // Map [0.44, 0.92] -> [2, 26]
                let semanticBonus = min(26.0, max(0.0, (sim - 0.42) * 52.0))
                scoreFloat += semanticBonus
            }

            // 6. Category alignment bonus
            if item.category == resolvedCategory && resolvedCategory != .general {
                scoreFloat += 4.0
            }

            let score = Int(scoreFloat.rounded())
            let confidence: Int
            if score >= 52 {
                confidence = min(99, 86 + (score - 52) / 3)
            } else if score >= 28 {
                confidence = 68 + Int(Double(score - 28) * 0.75)
            } else if score >= 12 {
                confidence = 42 + Int(Double(score - 12) * 1.6)
            } else {
                confidence = min(40, score * 3)
            }

            var seen = Set<String>()
            let combinedTerms = (matchedConcepts + matchedTerms)
                .filter { seen.insert($0.lowercased()).inserted }
                .prefix(5)
                .map { $0 }

            let reason: String? = matchedConcepts.isEmpty
                ? nil
                : "핵심 주제 일치: \(matchedConcepts.prefix(2).joined(separator: " · "))"

            return Match(
                answer: item,
                score: score,
                confidencePercent: confidence,
                matchedTerms: combinedTerms,
                matchReason: reason
            )
        }.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.answer.usedInInterview != rhs.answer.usedInInterview { return !lhs.answer.usedInInterview }
            return lhs.answer.badge < rhs.answer.badge
        }
    }

    /// Decides when Stage 2 fast LLM semantic reranking adds value (e.g., multiple prepared answers exist and Stage 1
    /// is either below high certainty or top-2 candidates are close).
    static func shouldRunLLMRerank(stage1Matches: [Match], preparedCount: Int) -> Bool {
        guard preparedCount >= 2 else { return false }
        guard let top = stage1Matches.first else { return true }
        if top.confidencePercent < 86 { return true }
        if stage1Matches.count >= 2 {
            let gap = top.score - stage1Matches[1].score
            if gap <= 12 { return true }
        }
        return false
    }

    /// Builds a tiny, ultra-fast Stage 2 LLM semantic reranker prompt (~250 tokens) to pick the exact prepared answer
    /// even when the interviewer uses creative wording, follow-up twists, or noisy STT.
    static func buildRerankPrompt(
        question: String,
        translatedQuestion: String?,
        preparedAnswers: [InterviewPreparedAnswer],
        targetLanguageName: String
    ) -> (instructions: String, input: String) {
        let instructions = """
        You are an ultra-fast semantic interview question matcher.
        Given a live interviewer question (possibly with minor speech-to-text errors, paraphrasing, or Korean/English mix) and a numbered catalog of the candidate's prepared answers, identify which prepared answer best addresses the interviewer's true intent.
        Rules:
        1. Match by MEANING and INTENT, not just literal words (e.g. "Why are you leaving AWS?" matches "Why can't you make the same impact at your current company?"; "Tell me about a mistake" matches "Tell me about a time when you were wrong").
        2. If NO prepared answer is genuinely relevant (confidence < 45), set "bestIndex": 0.
        3. Write "reason" in 1 short sentence in \(targetLanguageName).
        4. Return ONLY valid JSON (no markdown fences):
        {"bestIndex":1,"runnerUpIndex":0,"confidence":92,"reason":"..."}
        """

        let catalog = preparedAnswers.enumerated().map { idx, item in
            let badgePrefix = item.badge.isEmpty ? "" : "[\(item.badge)] "
            let kw = item.keywords.prefix(4).joined(separator: ", ")
            let note = item.koreanNotes.first.map { String($0.prefix(70)) } ?? ""
            var line = "\(idx + 1). \(badgePrefix)\(item.question)"
            if !kw.isEmpty { line += " | kw: \(kw)" }
            if !note.isEmpty { line += " | \(note)" }
            return line
        }.joined(separator: "\n")

        var qSection = "Interviewer Question: \(question)"
        if let tr = translatedQuestion, !tr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            qSection += "\nTranslation: \(tr)"
        }
        let input = "\(qSection)\n\nPrepared Answer Catalog:\n\(catalog)"
        return (instructions, input)
    }

    static func parseRerankResponse(
        _ raw: String,
        preparedAnswers: [InterviewPreparedAnswer]
    ) -> RerankDecision? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let thinkRegex = try? NSRegularExpression(pattern: #"(?is)<think>.*?</think>"#) {
            text = thinkRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        text = text
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end,
              let data = String(text[start...end]).data(using: .utf8) else {
            return nil
        }

        struct Payload: Decodable {
            let bestIndex: Int?
            let runnerUpIndex: Int?
            let confidence: Int?
            let reason: String?
        }

        guard let decoded = try? JSONDecoder().decode(Payload.self, from: data),
              let bestIdx = decoded.bestIndex,
              bestIdx >= 1, bestIdx <= preparedAnswers.count else {
            return nil
        }
        let conf = min(99, max(0, decoded.confidence ?? 80))
        guard conf >= 45 else { return nil }

        let best = preparedAnswers[bestIdx - 1]
        let runnerUp: UUID? = {
            guard let r = decoded.runnerUpIndex, r >= 1, r <= preparedAnswers.count, r != bestIdx else { return nil }
            return preparedAnswers[r - 1].id
        }()
        let reason = (decoded.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return RerankDecision(
            bestAnswerID: best.id,
            runnerUpAnswerID: runnerUp,
            confidencePercent: conf,
            reason: reason.isEmpty ? "AI가 질문 의도를 분석해 가장 적합한 답변을 선택했습니다." : reason
        )
    }

    static func normalizeSTTAndCompounds(_ raw: String) -> String {
        var s = raw.lowercased()
        let replacements: [(String, String)] = [
            ("and tropic", "anthropic"),
            ("en tropic", "anthropic"),
            ("entropic", "anthropic"),
            ("anthropics", "anthropic"),
            ("앤트로픽", "anthropic"),
            ("엔트로픽", "anthropic"),
            ("안트로픽", "anthropic"),
            ("trade off", "trade-off"),
            ("tradeoff", "trade-off"),
            ("open weight", "open-weight"),
            ("openweight", "open-weight"),
            ("open source", "open-source"),
            ("opensource", "open-source"),
            ("feed back", "feedback"),
            ("follow up", "follow-up"),
            ("push back", "pushback"),
            ("short term", "short-term"),
            ("long term", "long-term"),
            ("team mate", "teammate"),
            ("co worker", "coworker"),
            ("co-worker", "coworker"),
            ("work place", "workplace")
        ]
        for (from, to) in replacements {
            s = s.replacingOccurrences(of: from, with: to)
        }
        return s
    }

    private static func detectConcepts(in normalizedText: String) -> Set<String> {
        var hits = Set<String>()
        for cluster in conceptClusters {
            if cluster.triggers.contains(where: { normalizedText.range(of: $0, options: .literal) != nil }) {
                hits.insert(cluster.id)
            }
        }
        return hits
    }

    private static func compactAlnum(_ text: String) -> String {
        String(text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    private static func characterTrigrams(from text: String) -> Set<String> {
        let compact = compactAlnum(text)
        let chars = Array(compact)
        guard chars.count >= 3 else { return [] }
        var out = Set<String>()
        for i in 0...(chars.count - 3) {
            out.insert(String(chars[i...(i + 2)]))
        }
        return out
    }

    private static func extractStemmedTokens(from text: String) -> [String] {
        let raw = text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        let stop: Set<String> = [
            "the", "and", "for", "with", "that", "this", "from", "have", "your", "you", "are", "was", "were",
            "about", "what", "how", "when", "where", "tell", "time", "would", "could", "should", "can", "did", "does",
            "most", "some", "any", "make", "made", "had", "into", "their", "they", "them", "our", "not", "but", "one",
            "there", "here", "just", "really", "actually", "very", "more", "than", "then", "also", "want", "like", "think",
            "그리고", "그래서", "하지만", "어떻게", "무엇", "대해", "있나요", "해주세요", "말씀해", "경우", "부분", "가장", "때문", "어떤", "대한", "위해"
        ]
        return raw.compactMap { tok -> String? in
            if stop.contains(tok) { return nil }
            return lightStem(tok)
        }
    }

    private static func lightStem(_ token: String) -> String {
        guard token.unicodeScalars.allSatisfy(\.isASCII), token.count >= 5 else { return token }
        for suffix in ["ingly", "edly", "ation", "ments", "ment", "ings", "ing", "ies", "ied", "ers", "ed", "es", "ly", "s"] {
            if token.hasSuffix(suffix) && token.count - suffix.count >= 4 {
                return String(token.dropLast(suffix.count))
            }
        }
        return token
    }
}

/// Speaker-aware interviewer turn accumulator and end-of-question detector.
/// Separates interviewer speech from candidate speech (via dual audio routes or voice diarization speaker IDs),
/// accumulates multi-sentence context + question turns to completion, filters short backchannels, and computes
/// adaptive end-of-turn silence delays.
enum InterviewTurnCatcher {
    struct ResolvedSpeaker: Equatable, Sendable {
        var role: InterviewSpeakerRole
        var key: String
        var label: String
        var diarizedSpeakerID: Int?
    }

    static func resolveSpeaker(
        sourceTag: String?,
        diarizedSpeakerID: Int?,
        includeSystemAudio: Bool,
        systemAudioOnly: Bool,
        session: InterviewSession
    ) -> ResolvedSpeaker {
        // Remote video interview (Zoom / Meet / Teams): [Mac 재생음] = interviewer, [마이크] = candidate ("나")
        if includeSystemAudio && !systemAudioOnly {
            if sourceTag == "Mac 재생음" {
                let label = diarizedSpeakerID.map { "면접관 · 화자 \($0)" } ?? "면접관"
                return ResolvedSpeaker(role: .interviewer, key: "system", label: label, diarizedSpeakerID: diarizedSpeakerID)
            }
            if sourceTag == "마이크" {
                return ResolvedSpeaker(role: .candidate, key: "mic", label: "나", diarizedSpeakerID: nil)
            }
        }

        if systemAudioOnly {
            let label = diarizedSpeakerID.map { "면접관 · 화자 \($0)" } ?? "면접관"
            return ResolvedSpeaker(role: .interviewer, key: "system", label: label, diarizedSpeakerID: diarizedSpeakerID)
        }

        // Single-mic / in-person interview with voice speaker diarization (`turns`)
        if let speakerID = diarizedSpeakerID {
            let key = "speaker-\(speakerID)"
            if session.candidateSpeakerID == speakerID {
                return ResolvedSpeaker(role: .candidate, key: key, label: "나 (화자 \(speakerID))", diarizedSpeakerID: speakerID)
            }
            if session.interviewerSpeakerIDs.contains(speakerID) || session.candidateSpeakerID != nil {
                return ResolvedSpeaker(role: .interviewer, key: key, label: "면접관 (화자 \(speakerID))", diarizedSpeakerID: speakerID)
            }
            return ResolvedSpeaker(role: .unknown, key: key, label: "화자 \(speakerID)", diarizedSpeakerID: speakerID)
        }

        return ResolvedSpeaker(role: .unknown, key: "mic", label: "현장 발화", diarizedSpeakerID: nil)
    }

    private static let backchannels: Set<String> = [
        "ok", "okay", "yeah", "yes", "yep", "sure", "right", "got it", "i see", "makes sense",
        "thank you", "thanks", "great", "awesome", "cool", "interesting", "uh huh", "mm hmm",
        "sounds good", "good", "nice", "perfect", "alright", "all right", "understood",
        "네", "예", "아", "음", "응", "알겠습니다", "알겠어요", "그렇군요", "좋습니다", "좋아요",
        "감사합니다", "고맙습니다", "맞아요", "맞습니다", "이해했습니다", "네네", "오케이"
    ]

    static func isBackchannelOrFiller(_ rawText: String) -> Bool {
        let stripped = TranslationPolicy.displayText(strippingSourceTag: rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return true }
        if stripped.contains("?") || stripped.contains("？") { return false }

        let normalized = stripped
            .lowercased()
            .components(separatedBy: CharacterSet.punctuationCharacters.union(.symbols))
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        if normalized.count <= 2 { return true }
        if backchannels.contains(normalized) { return true }

        // Handle short compound backchannels like "Okay, got it.", "Yeah, makes sense.", "네 알겠습니다."
        if normalized.count <= 28 {
            let clauses = stripped
                .lowercased()
                .components(separatedBy: CharacterSet(charactersIn: ",.!;/·"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !clauses.isEmpty && clauses.allSatisfy({ clause in
                if backchannels.contains(clause) { return true }
                let words = clause.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                return !words.isEmpty && words.count <= 3 && words.allSatisfy { backchannels.contains($0) }
            }) {
                return true
            }
        }
        return false
    }

    private static let housekeepingPhrases: [String] = [
        "can you hear me", "hear me okay", "hear me fine", "sound check", "mic check", "see my screen",
        "nice to meet you", "great to meet you", "thanks for joining", "thank you for joining",
        "how are you doing today", "how's your day", "how is your day",
        "들리시나요", "잘 들리시나요", "소리 잘 들리", "화면 잘 보이", "반갑습니다", "만나서 반갑", "참석해 주셔서 감사"
    ]

    static func isHousekeepingOrGreeting(_ rawText: String) -> Bool {
        let lower = TranslationPolicy.displayText(strippingSourceTag: rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard lower.count <= 90 else { return false }
        return housekeepingPhrases.contains(where: { lower.contains($0) })
    }

    /// Computes a calibrated 0...100 confidence score that an interviewer utterance is a real interview question/prompt,
    /// combining interrogative structure, EN/KO indirect behavioral prompts, prepared-guide semantic resonance,
    /// and housekeeping/backchannel suppression.
    static func questionConfidenceScore(
        _ rawText: String,
        speakerRole: InterviewSpeakerRole,
        preparedAnswers: [InterviewPreparedAnswer] = []
    ) -> Int {
        let text = TranslationPolicy.displayText(strippingSourceTag: rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 8, !isBackchannelOrFiller(text), !isHousekeepingOrGreeting(text) else {
            return 0
        }

        var score = 0
        let lower = text.lowercased()

        // 1. Explicit punctuation / standard question detector
        if text.contains("?") || text.contains("？") {
            score += 45
        }
        if QuestionAudioClipRecorder.isLikelyQuestion(
            text,
            sourceTag: speakerRole == .interviewer ? "Mac 재생음" : nil,
            inQAMode: true,
            perspective: .interview
        ) {
            score += 35
        }

        // 2. Expanded EN & KO indirect / conversational interview prompts (even without '?')
        let extendedPromptsEn = [
            "i'd love to hear", "i would love to hear", "let's talk about", "let's dive into", "let's switch gears",
            "could you share", "can you share", "can you speak to", "talk to me about", "tell us about",
            "curious about", "curious to hear", "curious how", "curious what", "wondering how", "wondering what",
            "what's your take", "what is your perspective", "give me a sense", "suppose a", "imagine you",
            "what was your", "how did you", "how do you", "why did you", "why do you", "why not ",
            "what made you", "what motivates", "what excites", "what concerns", "do you disagree",
            "how should", "walk us through", "give us an example", "share a time", "describe how",
            "what happened next", "what did you learn", "how would you handle", "looking to leave", "leaving aws"
        ]
        let extendedPromptsKo = [
            "듣고 싶", "공유해 주", "공유 가능", "어떻게 생각", "어떻게 보시", "어떤 방식", "어떤 기준", "어떤 점이",
            "궁금합니다", "여쭤보고", "말씀 부탁", "설명 부탁", "얘기해 주", "이야기 부탁", "경험 있으",
            "어떠셨", "왜 지원", "왜 이직", "왜 그런", "있다면 말씀", "까요", "인가요", "신가요", "습니까", "시나요"
        ]
        if extendedPromptsEn.contains(where: { lower.contains($0) })
            || extendedPromptsKo.contains(where: { lower.contains($0) }) {
            score += 40
        }

        // 3. Prepared-Guide Semantic Resonance Boost:
        // If the utterance strongly matches one of the candidate's prepared answers, it is almost certainly a real question!
        if !preparedAnswers.isEmpty {
            if let top = InterviewPreparedAnswerMatcher.rank(
                question: text,
                preparedAnswers: preparedAnswers
            ).first, top.score >= 24 {
                score += 35
            }
        }

        // 4. Substantial confirmed interviewer turn (handles STT dropping '?' on long prompts)
        if speakerRole == .interviewer && text.count >= 38 {
            let wordCount = text.split(whereSeparator: { $0.isWhitespace }).count
            if wordCount >= 6 || text.count >= 24 {
                score += 30
            }
        }

        return min(100, score)
    }

    /// Evaluates whether an accumulated interviewer turn represents a real question or interview prompt
    /// worthy of capturing and answering (including multi-sentence setups + open-ended prompts without '?').
    static func isCompleteQuestionOrPrompt(
        _ rawText: String,
        speakerRole: InterviewSpeakerRole,
        preparedAnswers: [InterviewPreparedAnswer] = []
    ) -> Bool {
        questionConfidenceScore(rawText, speakerRole: speakerRole, preparedAnswers: preparedAnswers) >= 30
    }

    /// Adaptive silence settle delay so we wait for multi-sentence interviewer questions to truly finish,
    /// while staying responsive once a clear question ending is heard.
    static func recommendedSettleDelay(for rawText: String, baseSeconds: Double) -> Double {
        let clampedBase = min(4.0, max(1.0, baseSeconds))
        let text = TranslationPolicy.displayText(strippingSourceTag: rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()

        // Clearly mid-sentence / trailing connector -> wait longer before finalizing
        let trailingConnectors = [",", " and", " or", " but", " so", " because", " that", " which", " when", " while", " 그리고", " 그런데", " 하지만", " 그래서", " 또는"]
        if trailingConnectors.contains(where: { lower.hasSuffix($0) }) {
            return clampedBase + 1.5
        }

        // Clear explicit question ending -> finalize promptly after base settle window
        let explicitEndings = ["?", "？", "주세요.", "부탁드립니다.", "인가요.", "할까요.", "있나요.", "신가요.", "습니까."]
        if explicitEndings.contains(where: { lower.hasSuffix($0) }) {
            return clampedBase
        }

        // Question cue already present inside the turn (e.g. "Tell me about a time...") -> slight extra cushion
        if isCompleteQuestionOrPrompt(text, speakerRole: .interviewer) {
            return clampedBase + 0.6
        }

        // Context setup sentence (no question cue yet) -> wait longer so the actual question can follow!
        return clampedBase + 1.4
    }

    /// Joins consecutive STT segments without duplicating overlapping prefix/suffix phrases.
    static func mergeTurnText(existing: String, incoming: String) -> String {
        let left = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        if left.isEmpty { return right }
        if right.isEmpty { return left }

        let leftLower = left.lowercased()
        let rightLower = right.lowercased()
        if rightLower.hasPrefix(leftLower) { return right }
        if leftLower.hasSuffix(rightLower) || leftLower.contains(rightLower) { return left }

        // Check word-level suffix/prefix overlap (up to 8 words) common in sliding-window STT
        let leftWords = left.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let rightWords = right.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let maxOverlap = min(8, min(leftWords.count, rightWords.count))
        if maxOverlap > 0 {
            for k in stride(from: maxOverlap, through: 1, by: -1) {
                let tail = leftWords.suffix(k).map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
                let head = rightWords.prefix(k).map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
                if tail == head && !tail.allSatisfy(\.isEmpty) {
                    let remainder = rightWords.dropFirst(k).joined(separator: " ")
                    return remainder.isEmpty ? left : "\(left) \(remainder)"
                }
            }
        }
        return "\(left) \(right)"
    }
}

/// Unified zero-latency bundle of all candidate materials relevant to a live or finalized interviewer question.
struct InterviewRelatedMaterials: Equatable, Sendable {
    var preparedMatches: [InterviewPreparedAnswerMatcher.Match]
    var storyMatches: [InterviewAssistantEngine.StoryMatch]
    var resumeSnippets: [String]
    var reverseQuestions: [InterviewReverseQuestion]

    var hasSecondaryMaterials: Bool {
        !storyMatches.isEmpty || !resumeSnippets.isEmpty || !reverseQuestions.isEmpty
    }
}

enum InterviewMaterialsMatcher {
    static func match(
        question: String,
        translatedQuestion: String? = nil,
        category: InterviewQuestionCategory? = nil,
        session: InterviewSession,
        precomputedPreparedMatches: [InterviewPreparedAnswerMatcher.Match]? = nil
    ) -> InterviewRelatedMaterials {
        let combined = [question, translatedQuestion ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !combined.isEmpty else {
            return InterviewRelatedMaterials(preparedMatches: [], storyMatches: [], resumeSnippets: [], reverseQuestions: [])
        }

        let resolvedCategory = category ?? InterviewAssistantEngine.classifyQuestion(combined)

        let allPrepared = precomputedPreparedMatches ?? InterviewPreparedAnswerMatcher.rank(
            question: question,
            translatedQuestion: translatedQuestion,
            category: resolvedCategory,
            preparedAnswers: session.preparedAnswers
        )
        let prepared = allPrepared.filter { $0.score >= 10 }.prefix(3).map { $0 }

        let stories = InterviewAssistantEngine.rankedStories(
            for: combined,
            category: resolvedCategory,
            stories: session.storyCards
        ).filter { $0.score >= 4 }.prefix(3).map { $0 }

        let resumeSnippets = matchingResumeSnippets(for: combined, resumeSummary: session.resumeSummary)

        let reverse: [InterviewReverseQuestion] = {
            let unasked = session.reverseQuestions.filter { !$0.asked }
            guard !unasked.isEmpty else { return [] }
            if resolvedCategory == .closing {
                return Array(unasked.prefix(3))
            }
            let qTokens = Set(extractTokens(from: combined))
            let matched = unasked.filter { item in
                let itemTokens = Set(extractTokens(from: item.category + " " + item.text))
                return !qTokens.intersection(itemTokens).isEmpty
            }
            return Array(matched.prefix(2))
        }()

        return InterviewRelatedMaterials(
            preparedMatches: prepared,
            storyMatches: stories,
            resumeSnippets: resumeSnippets,
            reverseQuestions: reverse
        )
    }

    private static func matchingResumeSnippets(for query: String, resumeSummary: String) -> [String] {
        let trimmed = resumeSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let qTokens = Set(extractTokens(from: query))
        guard !qTokens.isEmpty else { return [] }

        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 8 }

        let scored: [(line: String, score: Int)] = lines.compactMap { line in
            let lineTokens = Set(extractTokens(from: line))
            let overlap = qTokens.intersection(lineTokens).count
            let partialOverlap = qTokens.filter { qt in
                qt.count >= 4 && lineTokens.contains(where: { $0.count >= 4 && ($0.hasPrefix(qt) || qt.hasPrefix($0)) })
            }.count
            let total = overlap * 3 + partialOverlap
            return total >= 2 ? (line, total) : nil
        }.sorted { $0.score > $1.score }

        return scored.prefix(2).map(\.line)
    }

    private static func extractTokens(from text: String) -> [String] {
        let lower = text.lowercased()
        let raw = lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        let stop: Set<String> = [
            "the", "and", "for", "with", "that", "this", "from", "have", "your", "you", "are", "was", "were",
            "about", "what", "how", "when", "where", "tell", "time", "would", "could", "should", "can", "did",
            "그리고", "그래서", "하지만", "어떻게", "무엇", "대해", "있나요", "해주세요", "말씀해", "경우", "부분", "가장"
        ]
        return raw.filter { !stop.contains($0) }
    }
}

enum InterviewFeedViewMode: String, CaseIterable, Identifiable, Sendable {
    case bySpeaker
    case timeline
    case interviewerOnly
    case candidateOnly

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .bySpeaker: return "화자별"
        case .timeline: return "시간순"
        case .interviewerOnly: return "면접관"
        case .candidateOnly: return "나"
        }
    }
}

enum InterviewTranslationDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case both
    case translationFirst
    case translationOnly
    case originalOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .both: return "원문+번역"
        case .translationFirst: return "번역 크게"
        case .translationOnly: return "번역만"
        case .originalOnly: return "원문만"
        }
    }

    var next: Self {
        switch self {
        case .both: return .translationFirst
        case .translationFirst: return .translationOnly
        case .translationOnly: return .originalOnly
        case .originalOnly: return .both
        }
    }
}

struct InterviewSpeakerEntry: Identifiable, Equatable, Sendable {
    var id: String
    var speakerKey: String
    var speakerLabel: String
    var role: InterviewSpeakerRole
    var diarizedSpeakerID: Int? = nil
    var text: String
    var translated: String? = nil
    var sourceTag: String? = nil
}

struct InterviewSpeakerGroup: Identifiable, Equatable, Sendable {
    var id: String { speakerKey }
    var speakerKey: String
    var speakerLabel: String
    var role: InterviewSpeakerRole
    var diarizedSpeakerID: Int? = nil
    var entries: [InterviewSpeakerEntry]
}

/// Builds speaker-attributed conversation entries with matched translations for both
/// dual-audio remote interviews (`[Mac 재생음]` vs `[마이크]`) and single-mic diarized interviews (`turns`).
enum InterviewSpeakerFeedBuilder {
    static func buildEntries(
        from conversation: Conversation?,
        includeSystemAudio: Bool,
        systemAudioOnly: Bool,
        session: InterviewSession,
        translationPreview: TranslationEntry? = nil,
        limit: Int = 24
    ) -> [InterviewSpeakerEntry] {
        guard let convo = conversation else { return [] }
        var translations = convo.translations ?? []
        if let preview = translationPreview,
           !preview.translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            translations.append(preview)
        }

        // Single-mic diarized interview (`turns` populated by SpeakerWorker or Deepgram)
        if !includeSystemAudio && !systemAudioOnly,
           let turns = convo.turns, !turns.isEmpty {
            return Array(turns.suffix(limit).reversed()).compactMap { turn in
                let clean = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { return nil }
                let resolved = InterviewTurnCatcher.resolveSpeaker(
                    sourceTag: nil,
                    diarizedSpeakerID: turn.speaker,
                    includeSystemAudio: false,
                    systemAudioOnly: false,
                    session: session
                )
                let matchedTr = matchTranslation(for: clean, sourceTag: nil, in: translations)
                return InterviewSpeakerEntry(
                    id: "turn-\(turn.id)",
                    speakerKey: resolved.key,
                    speakerLabel: resolved.label,
                    role: resolved.role,
                    diarizedSpeakerID: resolved.diarizedSpeakerID,
                    text: clean,
                    translated: matchedTr,
                    sourceTag: nil
                )
            }
        }

        // Dual-audio remote interview or standard spans.
        // IMPORTANT: Never slice `convo.translations` with `.suffix(...)` before calling `ConversationBlocks.make`,
        // because `TranslationPolicy.retained` walks continuously from offset 0 (`entry.sourceStart == 0`) —
        // slicing off earlier translations would invalidate every remaining translation!
        let blocks = Array(ConversationBlocks.make(convo).suffix(limit))

        var chronologicalEntries: [InterviewSpeakerEntry] = []
        var runningSourceTag: String? = nil

        for block in blocks {
            let rawLines = block.text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let multiLineSpeakerSwitch = rawLines.count > 1 && rawLines.dropFirst().contains {
                TranslationPolicy.sourceTag(of: $0) != nil
            }

            if multiLineSpeakerSwitch {
                for (lineIdx, line) in rawLines.enumerated() {
                    if let explicitTag = TranslationPolicy.sourceTag(of: line) {
                        runningSourceTag = explicitTag
                    }
                    let effectiveTag = TranslationPolicy.sourceTag(of: line) ?? runningSourceTag
                    let clean = TranslationPolicy.displayText(strippingSourceTag: line)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { continue }
                    let resolved = InterviewTurnCatcher.resolveSpeaker(
                        sourceTag: effectiveTag,
                        diarizedSpeakerID: nil,
                        includeSystemAudio: includeSystemAudio,
                        systemAudioOnly: systemAudioOnly,
                        session: session
                    )
                    let tr = matchTranslation(for: clean, sourceTag: effectiveTag, in: translations)
                    chronologicalEntries.append(InterviewSpeakerEntry(
                        id: "block-\(block.id)-L\(lineIdx)",
                        speakerKey: resolved.key,
                        speakerLabel: resolved.label,
                        role: resolved.role,
                        diarizedSpeakerID: resolved.diarizedSpeakerID,
                        text: clean,
                        translated: tr,
                        sourceTag: effectiveTag
                    ))
                }
            } else {
                if let explicitTag = TranslationPolicy.sourceTag(of: block.text) {
                    runningSourceTag = explicitTag
                }
                let effectiveTag = TranslationPolicy.sourceTag(of: block.text) ?? runningSourceTag
                let clean = TranslationPolicy.displayText(strippingSourceTag: block.text)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }

                let resolved = InterviewTurnCatcher.resolveSpeaker(
                    sourceTag: effectiveTag,
                    diarizedSpeakerID: nil,
                    includeSystemAudio: includeSystemAudio,
                    systemAudioOnly: systemAudioOnly,
                    session: session
                )
                let blockTr = block.translation?.translated.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalTr = (blockTr?.isEmpty == false)
                    ? blockTr
                    : matchTranslation(for: clean, sourceTag: effectiveTag, in: translations)

                chronologicalEntries.append(InterviewSpeakerEntry(
                    id: "block-\(block.id)",
                    speakerKey: resolved.key,
                    speakerLabel: resolved.label,
                    role: resolved.role,
                    diarizedSpeakerID: resolved.diarizedSpeakerID,
                    text: clean,
                    translated: finalTr,
                    sourceTag: effectiveTag
                ))
            }
        }

        return Array(chronologicalEntries.suffix(limit).reversed())
    }

    static func filter(_ entries: [InterviewSpeakerEntry], mode: InterviewFeedViewMode) -> [InterviewSpeakerEntry] {
        switch mode {
        case .bySpeaker, .timeline:
            return entries
        case .interviewerOnly:
            let hasExplicitInterviewer = entries.contains { $0.role == .interviewer }
            return entries.filter { hasExplicitInterviewer ? $0.role == .interviewer : $0.role != .candidate }
        case .candidateOnly:
            return entries.filter { $0.role == .candidate }
        }
    }

    static func groupBySpeaker(_ entries: [InterviewSpeakerEntry]) -> [InterviewSpeakerGroup] {
        var order: [String] = []
        var buckets: [String: [InterviewSpeakerEntry]] = [:]
        for entry in entries {
            if buckets[entry.speakerKey] == nil {
                order.append(entry.speakerKey)
            }
            buckets[entry.speakerKey, default: []].append(entry)
        }

        let groups: [InterviewSpeakerGroup] = order.compactMap { key in
            guard let items = buckets[key], let first = items.first else { return nil }
            return InterviewSpeakerGroup(
                speakerKey: key,
                speakerLabel: first.speakerLabel,
                role: first.role,
                diarizedSpeakerID: first.diarizedSpeakerID,
                entries: items
            )
        }

        return groups.sorted { lhs, rhs in
            let lr = roleRank(lhs.role)
            let rr = roleRank(rhs.role)
            if lr != rr { return lr < rr }
            return lhs.speakerKey.localizedStandardCompare(rhs.speakerKey) == .orderedAscending
        }
    }

    private static func roleRank(_ role: InterviewSpeakerRole) -> Int {
        switch role {
        case .interviewer: return 0
        case .unknown: return 1
        case .candidate: return 2
        }
    }

    static func matchTranslation(
        for rawText: String,
        sourceTag: String? = nil,
        in translations: [TranslationEntry]
    ) -> String? {
        guard !translations.isEmpty else { return nil }
        let cleanNorm = normalizeForMatch(rawText)
        guard cleanNorm.count >= 2 else { return nil }

        // Prefer translations whose source tag matches the speaker tag so [Mac 재생음] and [마이크] never cross-match.
        let orderedCandidates: [TranslationEntry]
        if let sourceTag {
            let sameSource = translations.filter {
                let tag = TranslationPolicy.sourceTag(of: $0.source)
                return tag == nil || tag == sourceTag
            }
            orderedCandidates = sameSource.isEmpty ? translations : sameSource
        } else {
            orderedCandidates = translations
        }

        // 1. Direct exact / substring match (prefer newest)
        for entry in orderedCandidates.reversed() {
            let src = TranslationPolicy.displayText(strippingSourceTag: entry.source)
            let srcNorm = normalizeForMatch(src)
            let tr = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !srcNorm.isEmpty, !tr.isEmpty else { continue }
            if srcNorm == cleanNorm || srcNorm.contains(cleanNorm) {
                return tr
            }
        }

        // 2. Multi-sentence turn spanning several translated chunks: join matching chunks in order
        var matchedChunks: [String] = []
        for entry in orderedCandidates {
            let src = TranslationPolicy.displayText(strippingSourceTag: entry.source)
            let srcNorm = normalizeForMatch(src)
            let tr = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard srcNorm.count >= 3, !tr.isEmpty else { continue }
            if cleanNorm.contains(srcNorm) {
                if matchedChunks.last != tr {
                    matchedChunks.append(tr)
                }
            }
        }
        if !matchedChunks.isEmpty {
            return matchedChunks.joined(separator: " ")
        }

        // 3. Fuzzy token-overlap fallback so minor STT punctuation/word revisions
        //    (e.g. "a time" -> "the time") still retain their Korean translation.
        let rawTokens = Set(cleanNorm.split(separator: " ").map(String.init).filter { $0.count >= 2 })
        guard rawTokens.count >= 2 else { return nil }
        var bestTranslation: String? = nil
        var bestScore: Double = 0
        for entry in orderedCandidates.reversed() {
            let src = TranslationPolicy.displayText(strippingSourceTag: entry.source)
            let srcNorm = normalizeForMatch(src)
            let tr = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !srcNorm.isEmpty, !tr.isEmpty else { continue }
            let srcTokens = Set(srcNorm.split(separator: " ").map(String.init).filter { $0.count >= 2 })
            guard srcTokens.count >= 2 else { continue }
            let shared = rawTokens.intersection(srcTokens).count
            guard shared >= 2 else { continue }
            let minSize = Double(min(rawTokens.count, srcTokens.count))
            let containment = Double(shared) / minSize
            let unionSize = Double(rawTokens.union(srcTokens).count)
            let jaccard = Double(shared) / max(1.0, unionSize)
            let combined = containment * 0.65 + jaccard * 0.35
            if containment >= 0.62 && combined > bestScore {
                bestScore = combined
                bestTranslation = tr
            }
        }
        return bestTranslation
    }

    private static func normalizeForMatch(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Isolated ObservableObject holding the live accumulating interviewer turn so high-frequency STT interim
/// updates (3–4×/sec) only redraw the tiny fixed-height interviewer turn box — never the full window.
@MainActor
final class InterviewLiveTurnStore: ObservableObject {
    @Published var turn: InterviewLiveTurn? = nil
}

/// MainActor O(1) render cache for Interview Mode so clicking buttons, adjusting font sizes,
/// switching tabs, or moving panels never re-runs BM25 / NLEmbedding / ConversationBlocks on unchanged data.
@MainActor
final class InterviewRenderCache {
    struct MatchCacheKey: Equatable {
        let question: String
        let translated: String?
        let category: InterviewQuestionCategory
        let preparedCount: Int
        let preparedHash: Int
        let storyCount: Int
        let storyHash: Int
        let resumeHash: Int
        let reverseCount: Int
        let reverseAskedCount: Int
    }

    struct MatchSnapshot {
        let materials: InterviewRelatedMaterials
        let rankedPrepared: [InterviewPreparedAnswerMatcher.Match]
        let matchLookup: [UUID: InterviewPreparedAnswerMatcher.Match]
    }

    struct FeedCacheKey: Equatable {
        let conversationID: UUID?
        let transcriptCount: Int
        let lastSpanID: UUID?
        let lastSpanLength: Int
        let translationsCount: Int
        let lastTranslationLength: Int
        let previewSourceHash: Int
        let previewTranslatedHash: Int
        let turnsCount: Int
        let lastTurnLength: Int
        let includeSystemAudio: Bool
        let systemAudioOnly: Bool
        let candidateSpeakerID: Int?
        let interviewerSpeakerIDs: [Int]
    }

    struct FeedSnapshot {
        let entries: [InterviewSpeakerEntry]
        let groups: [InterviewSpeakerGroup]
        let detectedSpeakerIDs: [Int]
    }

    private var lastMatchKey: MatchCacheKey? = nil
    private var lastMatchSnapshot: MatchSnapshot? = nil

    private var lastFeedKey: FeedCacheKey? = nil
    private var lastFeedSnapshot: FeedSnapshot? = nil

    func matchSnapshot(
        question: String,
        translated: String?,
        category: InterviewQuestionCategory,
        session: InterviewSession
    ) -> MatchSnapshot {
        var ph = Hasher()
        for p in session.preparedAnswers {
            ph.combine(p.id)
            ph.combine(p.question.count)
            ph.combine(p.englishAnswer.count)
            ph.combine(p.usedInInterview)
            ph.combine(p.keywords.count)
        }
        var sh = Hasher()
        for s in session.storyCards {
            sh.combine(s.id)
            sh.combine(s.title.count)
            sh.combine(s.usedInInterview)
        }
        let key = MatchCacheKey(
            question: question,
            translated: translated,
            category: category,
            preparedCount: session.preparedAnswers.count,
            preparedHash: ph.finalize(),
            storyCount: session.storyCards.count,
            storyHash: sh.finalize(),
            resumeHash: session.resumeSummary.hashValue,
            reverseCount: session.reverseQuestions.count,
            reverseAskedCount: session.reverseQuestions.filter(\.asked).count
        )
        if let lastMatchKey, lastMatchKey == key, let cached = lastMatchSnapshot {
            return cached
        }

        let rankedPrepared = session.preparedAnswers.isEmpty
            ? []
            : InterviewPreparedAnswerMatcher.rank(
                question: question,
                translatedQuestion: translated,
                category: category,
                preparedAnswers: session.preparedAnswers
            )

        let combined = [question, translated ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        let stories = InterviewAssistantEngine.rankedStories(
            for: combined,
            category: category,
            stories: session.storyCards
        ).filter { $0.score >= 4 }.prefix(3).map { $0 }

        let materialsFull = InterviewMaterialsMatcher.match(
            question: question,
            translatedQuestion: translated,
            category: category,
            session: session,
            precomputedPreparedMatches: rankedPrepared
        )
        let materials = InterviewRelatedMaterials(
            preparedMatches: materialsFull.preparedMatches,
            storyMatches: stories,
            resumeSnippets: materialsFull.resumeSnippets,
            reverseQuestions: materialsFull.reverseQuestions
        )
        let lookup = Dictionary(uniqueKeysWithValues: rankedPrepared.map { ($0.answer.id, $0) })
        let snapshot = MatchSnapshot(materials: materials, rankedPrepared: rankedPrepared, matchLookup: lookup)
        lastMatchKey = key
        lastMatchSnapshot = snapshot
        return snapshot
    }

    func feedSnapshot(
        conversation: Conversation?,
        includeSystemAudio: Bool,
        systemAudioOnly: Bool,
        session: InterviewSession,
        translationPreview: TranslationEntry? = nil
    ) -> FeedSnapshot {
        let spans = conversation?.transcriptSpans ?? []
        let translations = conversation?.translations ?? []
        let turns = conversation?.turns ?? []
        let key = FeedCacheKey(
            conversationID: conversation?.id,
            transcriptCount: conversation?.transcript.count ?? 0,
            lastSpanID: spans.last?.id,
            lastSpanLength: spans.last?.text.count ?? 0,
            translationsCount: translations.count,
            lastTranslationLength: translations.last?.translated.count ?? 0,
            previewSourceHash: translationPreview?.source.hashValue ?? 0,
            previewTranslatedHash: translationPreview?.translated.hashValue ?? 0,
            turnsCount: turns.count,
            lastTurnLength: turns.last?.text.count ?? 0,
            includeSystemAudio: includeSystemAudio,
            systemAudioOnly: systemAudioOnly,
            candidateSpeakerID: session.candidateSpeakerID,
            interviewerSpeakerIDs: session.interviewerSpeakerIDs
        )
        if let lastFeedKey, lastFeedKey == key, let cached = lastFeedSnapshot {
            return cached
        }

        let entries = InterviewSpeakerFeedBuilder.buildEntries(
            from: conversation,
            includeSystemAudio: includeSystemAudio,
            systemAudioOnly: systemAudioOnly,
            session: session,
            translationPreview: translationPreview,
            limit: 24
        )
        let groups = InterviewSpeakerFeedBuilder.groupBySpeaker(entries)
        let detected = Array(Set(entries.compactMap(\.diarizedSpeakerID))).sorted()
        let snapshot = FeedSnapshot(entries: entries, groups: groups, detectedSpeakerIDs: detected)
        lastFeedKey = key
        lastFeedSnapshot = snapshot
        return snapshot
    }
}
