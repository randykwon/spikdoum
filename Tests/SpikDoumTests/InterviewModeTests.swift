import Testing
import Foundation
@testable import SpikDoum

@Test func interviewPerspectiveAudioLocalizationAndDockPersistCleanly() throws {
    #expect(AppPerspective.allCases.contains(.interview))
    #expect(AppPerspective.interview.recommendedAudio?.includeSystem == true)
    #expect(AppPerspective.interview.recommendedAudio?.systemOnly == false)

    for lang in [ResolvedUILanguage.ko, .en, .ja, .zhHans] {
        let localized = L10n.t("perspective.interview", lang: lang)
        #expect(!localized.isEmpty)
        #expect(localized != "perspective.interview")
    }

    var layout = PanelLayout()
    #expect(layout.interviewDock.columns == [[.liveFeed], [.answerCoach], [.toolkit]])
    layout.interviewDock.moveLeft(.toolkit, visible: Set(InterviewPanelKind.allCases))
    #expect(layout.interviewDock.columns == [[.liveFeed], [.toolkit], [.answerCoach]])

    let encoded = try JSONEncoder().encode(layout)
    let decoded = try JSONDecoder().decode(PanelLayout.self, from: encoded)
    #expect(decoded.interviewDock.columns == [[.liveFeed], [.toolkit], [.answerCoach]])

    layout.resetInterviewDock()
    #expect(layout.interviewDock.columns == InterviewPanelKind.defaultColumns)
}

@Test func interviewQuestionDetectorAndClassifierCoverMultilingualPrompts() {
    #expect(QuestionAudioClipRecorder.isLikelyQuestion(
        "[Mac 재생음] 1분 자기소개 부탁드립니다.",
        sourceTag: "Mac 재생음",
        inQAMode: true,
        perspective: .interview
    ))
    #expect(QuestionAudioClipRecorder.isLikelyQuestion(
        "[Mac 재생음] Tell me about a time you resolved a difficult conflict with a stakeholder.",
        sourceTag: "Mac 재생음",
        inQAMode: true,
        perspective: .interview
    ))
    #expect(QuestionAudioClipRecorder.isLikelyQuestion(
        "[Mac 재생음] How would you design a low-latency distributed cache for global traffic",
        sourceTag: "Mac 재생음",
        inQAMode: true,
        perspective: .interview
    ))

    #expect(InterviewAssistantEngine.classifyQuestion("간단히 자기소개 부탁드립니다.") == .intro)
    #expect(InterviewAssistantEngine.classifyQuestion("How would you design a scalable LLM gateway with low latency?") == .technical)
    #expect(InterviewAssistantEngine.classifyQuestion("팀원과 의견 갈등이 있었을 때 어떻게 해결했나요?") == .challenge)
    #expect(InterviewAssistantEngine.classifyQuestion("우리 회사에 지원하신 동기가 무엇인가요?") == .motivation)
    #expect(InterviewAssistantEngine.classifyQuestion("마지막으로 저희에게 궁금한 점 있으신가요?") == .closing)
    #expect(InterviewAssistantEngine.classifyQuestion("Tell me about a project you led from scratch.") == .behavioral)
}

@Test func interviewStoryMatcherRanksRelevantFreshStoriesFirst() {
    let perfStory = InterviewStoryCard(
        title: "검색 지연 45% 절감",
        category: .technical,
        situation: "피크 트래픽에서 검색 API 지연이 800ms까지 치솟음",
        action: "캐시 계층과 쿼리 파이프라인을 재설계",
        result: "P99 지연시간 45% 단축, 인프라 비용 30% 절감",
        keyMetrics: "지연 45% 절감",
        tags: ["성능", "지연", "latency", "cache"]
    )
    var usedPerfStory = perfStory
    usedPerfStory.id = UUID()
    usedPerfStory.title = "기존 성능 개선 사례"
    usedPerfStory.usedInInterview = true

    let conflictStory = InterviewStoryCard(
        title: "기획팀과 일정 갈등 조율",
        category: .challenge,
        situation: "출시 일정과 품질 기준 충돌",
        action: "데이터 기반 단계적 릴리스 제안",
        result: "무장애 정시 출시 달성",
        keyMetrics: "장애 0건",
        tags: ["갈등", "협업", "conflict"]
    )

    let ranked = InterviewAssistantEngine.rankedStories(
        for: "API latency와 성능 병목을 해결한 아키텍처 경험을 말씀해 주세요",
        category: .technical,
        stories: [conflictStory, usedPerfStory, perfStory]
    )

    #expect(ranked.first?.card.id == perfStory.id)
    #expect((ranked.first?.score ?? 0) > (ranked[1].score))
    #expect(ranked.last?.card.id == conflictStory.id)
}

@Test func interviewPromptBuilderAndParserHandleJSONThinkingAndFallback() throws {
    var session = InterviewSession()
    session.companyName = "Acme AI"
    session.targetRole = "Staff Engineer"
    session.interviewType = .english
    session.resumeSummary = "10 years building distributed inference platforms; cut latency by 45%."

    let prompt = InterviewAssistantEngine.buildPrompt(
        question: "Tell me about a time you reduced system latency.",
        translatedQuestion: "시스템 지연 시간을 줄인 경험을 말씀해 주세요.",
        category: .technical,
        session: session,
        matchedStories: Array(session.storyCards.prefix(1)),
        lengthMode: .englishReply,
        recentTranscript: "[Mac 재생음] Tell me about a time you reduced system latency.",
        targetLanguageName: "한국어"
    )
    #expect(prompt.instructions.contains("englishScript"))
    #expect(prompt.input.contains("Acme AI"))
    #expect(prompt.input.contains("Staff Engineer"))

    let rawJSON = """
    <think>Structuring STAR answer...</think>
    ```json
    {
      "headline": "캐시 계층과 파이프라인 재설계로 P99 지연 시간을 45% 단축한 경험이 있습니다.",
      "starBullets": [
        "상황: 트래픽 급증으로 검색 응답이 800ms까지 지연되던 병목 발생",
        "행동: 병목 프로파일링 후 다계층 캐시와 비동기 파이프라인을 직접 설계·적용",
        "결과: P99 지연 45% 절감 및 인프라 비용 30% 절감 달성"
      ],
      "englishScript": "In my previous role, I cut P99 latency by 45% by redesigning our caching tier and async query pipeline.",
      "likelyFollowUp": "캐시 일관성(invalidation)은 어떻게 보장했는지 질문할 가능성이 높습니다 — TTL + 이벤트 기반 무효화 전략으로 답변하세요."
    }
    ```
    """
    let parsed = InterviewAssistantEngine.parseAnswer(
        from: rawJSON,
        lengthMode: .englishReply,
        matchedStoryTitles: ["검색 지연 45% 절감"],
        modelLabel: "로컬 LLM · Qwen3"
    )
    #expect(parsed != nil)
    #expect(parsed?.headline.contains("45%") == true)
    #expect(parsed?.starBullets.count == 3)
    #expect(parsed?.englishScript?.contains("P99 latency") == true)
    #expect(parsed?.likelyFollowUp?.contains("캐시 일관성") == true)

    // Plain-text fallback
    let fallback = InterviewAssistantEngine.parseAnswer(
        from: "- 결론부터 말씀드리면 성능 병목을 직접 해결했습니다.\n- 상황: 지연 시간 증가\n- 결과: 45% 개선",
        lengthMode: .concise30s,
        matchedStoryTitles: [],
        modelLabel: "Apple AI"
    )
    #expect(fallback?.headline == "결론부터 말씀드리면 성능 병목을 직접 해결했습니다.")
    #expect(fallback?.starBullets.count == 2)

    // Conversation Codable round-trip with InterviewSession
    var convo = Conversation(title: "Acme AI 면접")
    convo.interview = session
    let data = try JSONEncoder().encode(convo)
    let restored = try JSONDecoder().decode(Conversation.self, from: data)
    #expect(restored.interview?.companyName == "Acme AI")
    #expect(restored.interview?.interviewType == .english)
}

@Test func interviewPreparedAnswerParserHandlesMasterGuideAndPlainQA() {
    let sampleGuide = """
    # Anthropic 면접 대비 마스터 가이드 (전체 20개 질문 통합본)

    > **타겟 포지션:** AWS Korea Partner SA → Anthropic (Frontier LLM / Partner & Solutions)

    ---

    ## Part 1. 동기 & 이직 이유 (Motivation & Why Anthropic)

    ### ★. Why Anthropic?

    **영어 답변 (대화형 단문 — 약 35초)**
    > "There are three main reasons I want to join Anthropic.
    >
    > First, I want to work right at the frontier of LLMs."

    **한글 해설**
    - **이유 1 (프론티어 현장):** LLM 프론티어 한가운데서 일하고 싶습니다.
    - **이유 2 (안전):** 안전하고 믿을 수 있는 AI가 제 신념과 맞습니다.

    **핵심 키워드:** `three main reasons` · `right at the frontier of LLMs` · `safe and trustworthy`

    ---

    ### 1. Why can't you make the same impact at your current company?

    **영어 답변 (대화형 단문 — 약 50초)**
    > "I've actually made strong impact at AWS—for example, [구체적 성과 1줄].
    > AWS's superpower is being a broad, horizontal cloud platform."

    **꼬리 질문 대비 — "Why not transfer internally to Bedrock or AWS AGI?"**
    > "Bedrock is a great platform, but structurally it's still a horizontal layer."

    **한글 해설**
    - 수평 플랫폼 vs 수직 통합 프론티어 연구소의 구조적 차이로 설명합니다.

    **핵심 키워드:** `horizontal cloud platform` · `tight feedback loop` · `center of gravity`

    ---

    ## Part 4. 협업 & 갈등

    ### 14. Tell me about a time you worked with someone whose values were different from yours.

    **영어 답변 — 메인 버전: PDM 사례 (약 35초)**
    > "At AWS, I worked with a PDM who had very different values from mine."

    **한글 해설**
    - 넓은 기회 vs 깊은 실행의 가치관 조합을 강조합니다.

    **핵심 키워드:** `wide reach` · `depth` · `combined both`

    > **백업 버전 (영업 리드: 속도 vs. 정직함)**
    > "At AWS, I worked with a sales lead who cared most about speed while I care about honesty."

    ---

    ## 면접 직전 최종 체크포인트
    > - 남은 빈칸을 채워두세요.
    """

    let parsed = InterviewPreparedAnswerParser.parse(sampleGuide)
    #expect(parsed.guideTitle == "Anthropic 면접 대비 마스터 가이드 (전체 20개 질문 통합본)")
    #expect(parsed.companyHint == "Anthropic")
    #expect(parsed.targetRoleHint?.contains("AWS Korea Partner SA") == true)
    #expect(parsed.answers.count == 3)

    let qStar = parsed.answers[0]
    #expect(qStar.badge == "★")
    #expect(qStar.question == "Why Anthropic?")
    #expect(qStar.partTitle.contains("Part 1"))
    #expect(qStar.estimatedDuration == "약 35초")
    #expect(qStar.englishAnswer.contains("three main reasons"))
    #expect(qStar.koreanNotes.count == 2)
    #expect(qStar.keywords == ["three main reasons", "right at the frontier of LLMs", "safe and trustworthy"])
    #expect(qStar.unfinishedPlaceholders.isEmpty)

    let q1 = parsed.answers[1]
    #expect(q1.badge == "1")
    #expect(q1.unfinishedPlaceholders == ["[구체적 성과 1줄]"])
    #expect(q1.followUpOrBackup.contains("Bedrock"))
    #expect(q1.koreanNotes.count == 1)

    let q14 = parsed.answers[2]
    #expect(q14.badge == "14")
    #expect(q14.followUpOrBackup.contains("sales lead"))

    // Plain Q:/A: fallback
    let plainText = """
    Q1: What is your biggest strength?
    A: Bridging deep technical systems with practical partner business outcomes.

    Q2: Tell me about a failure.
    A: I once over-invested in a market before validating real demand.
    """
    let plainParsed = InterviewPreparedAnswerParser.parse(plainText)
    #expect(plainParsed.answers.count == 2)
    #expect(plainParsed.answers[0].badge == "1")
    #expect(plainParsed.answers[0].englishAnswer.contains("Bridging deep technical systems"))
    #expect(plainParsed.answers[1].question == "Tell me about a failure.")
}

@Test func interviewPreparedAnswerMatcherPromptGroundingAndCodableCompatibility() throws {
    let answers = [
        InterviewPreparedAnswer(
            badge: "★",
            question: "Why Anthropic?",
            englishAnswer: "There are three main reasons I want to join Anthropic: frontier LLMs, safety, and partner impact.",
            koreanNotes: ["프론티어 현장과 안전한 AI 비전에 공감"],
            keywords: ["frontier of LLMs", "safe and trustworthy", "partner experience"],
            category: .motivation
        ),
        InterviewPreparedAnswer(
            badge: "5",
            question: "Tell me about a time you had to make a difficult trade-off.",
            englishAnswer: "Launching Partner Engineer Community meant choosing depth over wide scale.",
            koreanNotes: ["전체 개방(Scale) 대신 시니어 30+명(Quality) 선별 트레이드오프"],
            keywords: ["scale vs. quality", "trade-off", "transparent criteria"],
            category: .challenge
        ),
        InterviewPreparedAnswer(
            badge: "18",
            question: "Do you disagree with any of Anthropic's positions?",
            englishAnswer: "I support keeping frontier models closed, but smaller lower-risk open-weight models could help regulated enterprises.",
            koreanNotes: ["소규모 저위험 모델 오픈 웨이트 비공개에 한국 규제 기업 관점 이견"],
            keywords: ["open-weight models", "frontier closed", "regulated companies"],
            category: .challenge
        )
    ]

    // 1. Direct English question match
    let whyMatches = InterviewPreparedAnswerMatcher.rank(
        question: "So why do you want to join Anthropic?",
        preparedAnswers: answers
    )
    #expect(whyMatches.first?.answer.badge == "★")
    #expect((whyMatches.first?.score ?? 0) >= 12)

    // 2. Paraphrased / Korean-translated question match
    let tradeoffMatches = InterviewPreparedAnswerMatcher.rank(
        question: "Can you walk me through a hard trade-off between scale and quality?",
        translatedQuestion: "확장성과 품질 사이에서 어려운 트레이드오프를 했던 경험을 말씀해 주세요.",
        preparedAnswers: answers
    )
    #expect(tradeoffMatches.first?.answer.badge == "5")
    #expect((tradeoffMatches.first?.confidencePercent ?? 0) >= 60)

    // 3. Open-weight disagreement match
    let disagreeMatches = InterviewPreparedAnswerMatcher.rank(
        question: "Is there any position of Anthropic that you disagree with, like open-weight models?",
        preparedAnswers: answers
    )
    #expect(disagreeMatches.first?.answer.badge == "18")

    // 4. Prompt grounding uses prepared answer as PRIMARY SOURCE OF TRUTH
    var session = InterviewSession()
    session.companyName = "Anthropic"
    session.preparedAnswers = answers
    let prompt = InterviewAssistantEngine.buildPrompt(
        question: "Why do you want to work at Anthropic?",
        translatedQuestion: nil,
        category: .motivation,
        session: session,
        matchedStories: [],
        matchedPreparedAnswers: [answers[0]],
        lengthMode: .standard90s,
        recentTranscript: "",
        targetLanguageName: "한국어"
    )
    #expect(prompt.instructions.contains("PRIMARY SOURCE OF TRUTH"))
    #expect(prompt.instructions.contains("englishScript"))
    #expect(prompt.input.contains("three main reasons I want to join Anthropic"))

    // 5. Backwards-compatible decoding of legacy InterviewSession JSON without preparedAnswers
    let legacyJSON = """
    {
      "targetRole": "Staff SA",
      "companyName": "Anthropic",
      "interviewType": "english",
      "resumeSummary": "Partner SA",
      "autoGenerateAnswers": true,
      "includeEnglishAnswer": true
    }
    """
    let decodedLegacy = try JSONDecoder().decode(InterviewSession.self, from: Data(legacyJSON.utf8))
    #expect(decodedLegacy.preparedAnswers.isEmpty)
    #expect(decodedLegacy.preparedGuideTitle == nil)
    #expect(decodedLegacy.companyName == "Anthropic")

    // Full round-trip with preparedAnswers
    session.preparedGuideTitle = "Anthropic Master Guide"
    let encoded = try JSONEncoder().encode(session)
    let restored = try JSONDecoder().decode(InterviewSession.self, from: encoded)
    #expect(restored.preparedGuideTitle == "Anthropic Master Guide")
    #expect(restored.preparedAnswers.count == 3)
    #expect(restored.preparedAnswers[0].badge == "★")
}

@Test func interviewPanelTypographyPersistsAndMigratesLegacyJSON() throws {
    let legacyJSON = """
    {"translation": 21, "advice": 20, "keywords": 17, "summary": 15, "sidebar": 13}
    """
    let migrated = try JSONDecoder().decode(PanelTypography.self, from: Data(legacyJSON.utf8))
    #expect(migrated.translation == 21)
    #expect(migrated.interviewFeed == 14)
    #expect(migrated.interviewCoach == 16)
    #expect(migrated.interviewToolkit == 13)

    var custom = migrated
    custom.interviewFeed = 22
    custom.interviewCoach = 26
    custom.interviewToolkit = 18
    custom.adjust(by: 2)
    #expect(custom.interviewFeed == 24)
    #expect(custom.interviewCoach == 28)
    #expect(custom.interviewToolkit == 20)

    let data = try JSONEncoder().encode(custom)
    let restored = try JSONDecoder().decode(PanelTypography.self, from: data)
    #expect(restored.interviewFeed == 24)
    #expect(restored.interviewCoach == 28)
    #expect(restored.interviewToolkit == 20)
}

@Test func interviewTurnCatcherDistinguishesSpeakersMergesMultiSentenceQuestionsAndAdaptsSettleDelay() throws {
    var session = InterviewSession()
    session.candidateSpeakerID = 2
    session.interviewerSpeakerIDs = [1]

    // 1. Remote dual-audio speaker separation
    let remoteInterviewer = InterviewTurnCatcher.resolveSpeaker(
        sourceTag: "Mac 재생음",
        diarizedSpeakerID: nil,
        includeSystemAudio: true,
        systemAudioOnly: false,
        session: session
    )
    let remoteCandidate = InterviewTurnCatcher.resolveSpeaker(
        sourceTag: "마이크",
        diarizedSpeakerID: nil,
        includeSystemAudio: true,
        systemAudioOnly: false,
        session: session
    )
    #expect(remoteInterviewer.role == .interviewer)
    #expect(remoteCandidate.role == .candidate)

    // 2. Single-mic diarized speaker separation
    let spk1 = InterviewTurnCatcher.resolveSpeaker(
        sourceTag: nil,
        diarizedSpeakerID: 1,
        includeSystemAudio: false,
        systemAudioOnly: false,
        session: session
    )
    let spk2 = InterviewTurnCatcher.resolveSpeaker(
        sourceTag: nil,
        diarizedSpeakerID: 2,
        includeSystemAudio: false,
        systemAudioOnly: false,
        session: session
    )
    let spk3 = InterviewTurnCatcher.resolveSpeaker(
        sourceTag: nil,
        diarizedSpeakerID: 3,
        includeSystemAudio: false,
        systemAudioOnly: false,
        session: session
    )
    #expect(spk1.role == .interviewer)
    #expect(spk2.role == .candidate)
    #expect(spk3.role == .interviewer) // non-candidate when candidateSpeakerID is pinned

    // 3. Backchannel filtering vs complete multi-sentence prompts
    #expect(InterviewTurnCatcher.isBackchannelOrFiller("Okay, got it."))
    #expect(InterviewTurnCatcher.isBackchannelOrFiller("네 알겠습니다."))
    #expect(!InterviewTurnCatcher.isCompleteQuestionOrPrompt("Sounds good.", speakerRole: .interviewer))
    #expect(InterviewTurnCatcher.isCompleteQuestionOrPrompt(
        "You mentioned launching the Partner Engineer Community in Korea. I'd love to hear how you balanced quality versus scale.",
        speakerRole: .interviewer
    ))

    // 4. Adaptive settle delay waits longer mid-sentence or on context setup
    let explicitQDelay = InterviewTurnCatcher.recommendedSettleDelay(for: "Why do you want to join Anthropic?", baseSeconds: 2.0)
    let midClauseDelay = InterviewTurnCatcher.recommendedSettleDelay(for: "Tell me about a time you disagreed with a partner and", baseSeconds: 2.0)
    let setupOnlyDelay = InterviewTurnCatcher.recommendedSettleDelay(for: "You worked at AWS Korea as a Partner SA for several years.", baseSeconds: 2.0)
    #expect(explicitQDelay == 2.0)
    #expect(midClauseDelay > explicitQDelay)
    #expect(setupOnlyDelay > explicitQDelay)

    // 5. Overlap-free multi-sentence merging
    let merged1 = InterviewTurnCatcher.mergeTurnText(
        existing: "Tell me about a time you had to make a difficult",
        incoming: "make a difficult trade-off with incomplete information."
    )
    #expect(merged1 == "Tell me about a time you had to make a difficult trade-off with incomplete information.")

    var liveTurn = InterviewLiveTurn(
        speakerKey: "system",
        speakerLabel: "면접관",
        segments: [
            InterviewLiveTurnSegment(id: UUID(), text: "You built a partner community in Korea.", translated: "한국에서 파트너 커뮤니티를 구축하셨다고 하셨는데요."),
            InterviewLiveTurnSegment(id: UUID(), text: "How did you handle pushback on limiting membership?", translated: "멤버십 제한에 대한 반발은 어떻게 해결하셨나요?")
        ],
        interimText: "limiting membership to senior engineers?"
    )
    #expect(liveTurn.fullText.contains("You built a partner community"))
    #expect(liveTurn.fullText.contains("senior engineers?"))
    #expect(liveTurn.fullTranslation?.contains("반발") == true)
    liveTurn.interimText = ""
    #expect(liveTurn.committedText.contains("How did you handle pushback"))

    // 6. Unified related materials matching (prepared + STAR + resume + reverse questions)
    session.resumeSummary = """
    - AWS Korea Partner SA: launched Partner Engineer Community with 30+ curated senior engineers
    - Led two-step partner enablement funnel across PDM and SA teams
    - Built low-latency inference architecture on Bedrock
    """
    session.preparedAnswers = [
        InterviewPreparedAnswer(
            badge: "5",
            question: "Tell me about a time you had to make a difficult trade-off.",
            englishAnswer: "For Partner Engineer Community, we chose curated depth over wide scale.",
            keywords: ["scale vs. quality", "Partner Engineer Community", "trade-off"],
            category: .challenge
        )
    ]
    let materials = InterviewMaterialsMatcher.match(
        question: "Tell me about a difficult trade-off when launching the Partner Engineer Community.",
        translatedQuestion: "파트너 엔지니어 커뮤니티 런칭 시 어려웠던 트레이드오프를 말씀해 주세요.",
        session: session
    )
    #expect(materials.preparedMatches.first?.answer.badge == "5")
    #expect(!materials.storyMatches.isEmpty)
    #expect(materials.resumeSnippets.first?.contains("Partner Engineer Community") == true)

    let closingMaterials = InterviewMaterialsMatcher.match(
        question: "Do you have any questions for us before we wrap up?",
        session: session
    )
    #expect(!closingMaterials.reverseQuestions.isEmpty)

    // 7. Session Codable round-trip for speaker roles, settle seconds & pauseAnswerMatching
    #expect(session.pauseAnswerMatching == false)
    session.turnSettleSeconds = 3.0
    session.pauseAnswerMatching = true
    let encoded = try JSONEncoder().encode(session)
    let decoded = try JSONDecoder().decode(InterviewSession.self, from: encoded)
    #expect(decoded.candidateSpeakerID == 2)
    #expect(decoded.interviewerSpeakerIDs == [1])
    #expect(decoded.turnSettleSeconds == 3.0)
    #expect(decoded.pauseAnswerMatching == true)
}

@Test func interviewPreparedAnswerSortModesOrderCorrectly() {
    let q10 = InterviewPreparedAnswer(
        badge: "10",
        question: "Changed my mind about LLM adoption",
        englishAnswer: "Korean enterprise adoption moved faster than expected.",
        category: .behavioral,
        usedInInterview: true
    )
    let q2 = InterviewPreparedAnswer(
        badge: "2",
        question: "What motivates you most?",
        englishAnswer: "Solving hard problems with [구체 사례 1줄] and [성과 1줄].",
        category: .motivation,
        usedInInterview: false
    )
    let qStar = InterviewPreparedAnswer(
        badge: "★",
        question: "Why Anthropic?",
        englishAnswer: "Frontier LLMs and safety.",
        category: .motivation,
        usedInInterview: false
    )
    let q1 = InterviewPreparedAnswer(
        badge: "1",
        question: "Alpha impact question",
        englishAnswer: "Impact at AWS with [성과 1줄].",
        category: .intro,
        usedInInterview: true
    )

    let items = [q10, q2, qStar, q1]

    // Natural badge order: ★ -> 1 -> 2 -> 10
    let byBadge = InterviewPreparedAnswerSortMode.badge.sort(items, ascending: true)
    #expect(byBadge.map(\.badge) == ["★", "1", "2", "10"])

    // Reversed badge order: 10 -> 2 -> 1 -> ★
    let byBadgeDesc = InterviewPreparedAnswerSortMode.badge.sort(items, ascending: false)
    #expect(byBadgeDesc.map(\.badge) == ["10", "2", "1", "★"])

    // Alphabetical order
    let byAlpha = InterviewPreparedAnswerSortMode.alphabetical.sort(items, ascending: true)
    #expect(byAlpha.first?.badge == "1") // "Alpha..."
    #expect(byAlpha.last?.badge == "★")  // "Why..."

    // Unused first (★ and 2 are unused, 1 and 10 are used)
    let byUnused = InterviewPreparedAnswerSortMode.unusedFirst.sort(items, ascending: true)
    #expect(byUnused.prefix(2).map(\.badge) == ["★", "2"])

    // Unfinished placeholders first (q2 has 2 blanks, q1 has 1 blank, others 0)
    let byBlanks = InterviewPreparedAnswerSortMode.unfinishedFirst.sort(items, ascending: true)
    #expect(byBlanks.prefix(2).map(\.badge) == ["2", "1"])

    // Category order (.intro comes before .behavioral and .motivation)
    let byCategory = InterviewPreparedAnswerSortMode.category.sort(items, ascending: true)
    #expect(byCategory.first?.badge == "1") // .intro

    // Match score order
    let matchMap: [UUID: InterviewPreparedAnswerMatcher.Match] = [
        q10.id: InterviewPreparedAnswerMatcher.Match(answer: q10, score: 42, confidencePercent: 85, matchedTerms: ["llm"]),
        qStar.id: InterviewPreparedAnswerMatcher.Match(answer: qStar, score: 15, confidencePercent: 55, matchedTerms: ["anthropic"])
    ]
    let byMatch = InterviewPreparedAnswerSortMode.match.sort(items, matches: matchMap, ascending: true)
    #expect(byMatch.prefix(2).map(\.badge) == ["10", "★"])
}

@Test func interviewSpeakerFeedBuilderSplitsSpeakersAndMatchesTranslationsAcrossModes() {
    var session = InterviewSession()
    session.candidateSpeakerID = 2
    session.interviewerSpeakerIDs = [1]

    // 1. Dual-audio remote interview (Mac 재생음 vs 마이크)
    let t1 = "[Mac 재생음] Why do you want to join Anthropic?"
    let t2 = "[마이크] There are three main reasons I want to join."
    let t3 = "[Mac 재생음] Tell me about a difficult trade-off."
    let fullTranscript = [t1, t2, t3].joined(separator: "\n")
    var remoteConvo = Conversation(title: "화상 면접")
    remoteConvo.transcript = fullTranscript
    let now = Date()
    let s1 = TranscriptSpan(date: now.addingTimeInterval(-30), start: 0, text: t1)
    let s2 = TranscriptSpan(date: now.addingTimeInterval(-15), start: t1.count + 1, text: t2)
    let s3 = TranscriptSpan(date: now, start: t1.count + t2.count + 2, text: t3)
    remoteConvo.transcriptSpans = [s1, s2, s3]
    remoteConvo.translations = [
        TranslationEntry(source: t1, translated: "왜 Anthropic에 합류하고 싶으신가요?"),
        TranslationEntry(source: t2, translated: "합류하고 싶은 세 가지 주요 이유가 있습니다."),
        TranslationEntry(source: t3, translated: "어려웠던 트레이드오프 경험을 말씀해 주세요.")
    ]

    let entries = InterviewSpeakerFeedBuilder.buildEntries(
        from: remoteConvo,
        includeSystemAudio: true,
        systemAudioOnly: false,
        session: session
    )
    #expect(entries.count == 3)
    let groups = InterviewSpeakerFeedBuilder.groupBySpeaker(entries)
    #expect(groups.count == 2)
    #expect(groups[0].role == .interviewer)
    #expect(groups[0].entries.count == 2)
    #expect(groups[0].entries.first?.translated == "어려웠던 트레이드오프 경험을 말씀해 주세요.")
    #expect(groups[1].role == .candidate)
    #expect(groups[1].entries.count == 1)
    #expect(groups[1].entries.first?.translated == "합류하고 싶은 세 가지 주요 이유가 있습니다.")

    #expect(InterviewSpeakerFeedBuilder.filter(entries, mode: .interviewerOnly).count == 2)
    #expect(InterviewSpeakerFeedBuilder.filter(entries, mode: .candidateOnly).count == 1)

    // 2. Single-mic diarized interview (`turns` + multi-chunk translation matching)
    var diarizedConvo = Conversation(title: "대면 면접")
    diarizedConvo.turns = [
        SpeakerTurn(id: "s1", speaker: 1, start: 0, text: "You built a community in Korea. How did you balance scale and quality?"),
        SpeakerTurn(id: "s2", speaker: 2, start: 8, text: "We started with 30 senior engineers to protect depth.")
    ]
    diarizedConvo.translations = [
        TranslationEntry(source: "You built a community in Korea.", translated: "한국에서 커뮤니티를 만드셨군요."),
        TranslationEntry(source: "How did you balance scale and quality?", translated: "규모와 품질의 균형을 어떻게 맞추셨나요?"),
        TranslationEntry(source: "We started with 30 senior engineers to protect depth.", translated: "깊이를 지키기 위해 30명의 시니어 엔지니어로 시작했습니다.")
    ]

    let diarizedEntries = InterviewSpeakerFeedBuilder.buildEntries(
        from: diarizedConvo,
        includeSystemAudio: false,
        systemAudioOnly: false,
        session: session
    )
    let diarizedGroups = InterviewSpeakerFeedBuilder.groupBySpeaker(diarizedEntries)
    #expect(diarizedGroups.count == 2)
    #expect(diarizedGroups[0].role == .interviewer)
    #expect(diarizedGroups[0].entries.first?.translated?.contains("규모와 품질의 균형") == true)
    #expect(diarizedGroups[1].role == .candidate)
    #expect(diarizedGroups[1].entries.first?.translated?.contains("30명의 시니어") == true)

    // 3. Multi-speaker lines merged into a single TranscriptSpan by RecentActivity still split cleanly
    let mergedSpanText = "[Mac 재생음] Why Anthropic?\n[마이크] Because of safe frontier AI."
    var mergedConvo = Conversation(title: "혼합 스팬 테스트")
    mergedConvo.transcript = mergedSpanText
    mergedConvo.transcriptSpans = [TranscriptSpan(date: Date(), start: 0, text: mergedSpanText)]
    mergedConvo.translations = [
        TranslationEntry(source: "Why Anthropic?", translated: "왜 Anthropic인가요?"),
        TranslationEntry(source: "Because of safe frontier AI.", translated: "안전한 프론티어 AI 때문입니다.")
    ]
    let splitEntries = InterviewSpeakerFeedBuilder.buildEntries(
        from: mergedConvo,
        includeSystemAudio: true,
        systemAudioOnly: false,
        session: session
    )
    #expect(splitEntries.count == 2)
    let splitGroups = InterviewSpeakerFeedBuilder.groupBySpeaker(splitEntries)
    #expect(splitGroups.count == 2)
    #expect(splitGroups[0].role == .interviewer)
    #expect(splitGroups[0].entries.first?.translated == "왜 Anthropic인가요?")
    #expect(splitGroups[1].role == .candidate)
    #expect(splitGroups[1].entries.first?.translated == "안전한 프론티어 AI 때문입니다.")
}

@Test func interviewHybridMatcherHandlesParaphrasesSTTErrorsBilingualAndLLMRerank() {
    let guide: [InterviewPreparedAnswer] = [
        InterviewPreparedAnswer(
            badge: "★",
            question: "Why Anthropic?",
            englishAnswer: "At AWS I helped partners adopt AI, and now I want to work at the frontier of safe LLMs at Anthropic.",
            koreanNotes: ["프론티어 현장과 안전한 AI 비전"],
            keywords: ["frontier of LLMs", "safe and trustworthy", "partner experience"],
            category: .motivation
        ),
        InterviewPreparedAnswer(
            badge: "1",
            question: "Why can't you make the same impact at your current company?",
            englishAnswer: "At AWS the business is a horizontal cloud platform hosting many models neutrally, whereas Anthropic puts frontier models at the center.",
            koreanNotes: ["범용 수평 클라우드 AWS vs 수직 통합 프론티어 연구소의 구조적 차이"],
            keywords: ["horizontal cloud platform", "tight feedback loop", "center of gravity"],
            category: .motivation
        ),
        InterviewPreparedAnswer(
            badge: "9",
            question: "Tell me about a time when you were wrong.",
            englishAnswer: "In 2022 at AWS Korea I over-invested in the local SaaS market before validating real demand.",
            koreanNotes: ["2022년 한국 SaaS 시장 과대평가 및 과투자 오판 사례"],
            keywords: ["2022 SaaS", "over-invested", "hype vs. real demand"],
            category: .challenge
        ),
        InterviewPreparedAnswer(
            badge: "11",
            question: "What is the most difficult feedback you have received?",
            englishAnswer: "At AWS my manager told me I tried to solve ambiguous problems alone for too long instead of sharing early at 60%.",
            koreanNotes: ["모호한 이슈를 혼자 오래 해결하려던 습관 피드백과 타임박싱 개선"],
            keywords: ["solve alone", "time-box", "share at 60%"],
            category: .challenge
        ),
        InterviewPreparedAnswer(
            badge: "12",
            question: "What is something you are still trying to improve?",
            englishAnswer: "At AWS I naturally clicked with engineers, so I am still working to expand my network beyond the tech bubble.",
            koreanNotes: ["기술직 외 네트워크 확장성 보완 중"],
            keywords: ["expand network", "tech bubble"],
            category: .challenge
        ),
        InterviewPreparedAnswer(
            badge: "17",
            question: "What concerns you most about advanced AI?",
            englishAnswer: "AI progress moves in months while society adapts in years, which could cause layoffs and social shock.",
            koreanNotes: ["사회 준비 속도보다 빠른 AI 변화로 인한 사회적 충격과 감원 우려"],
            keywords: ["social shock", "layoffs", "retrain and adapt early"],
            category: .general
        ),
        InterviewPreparedAnswer(
            badge: "18",
            question: "Do you disagree with any of Anthropic's positions?",
            englishAnswer: "I support keeping frontier models closed, but smaller lower-risk open-weight models could help regulated companies in Korea.",
            koreanNotes: ["소규모 저위험 모델 오픈 웨이트 비공개에 한국 규제 기업 관점 이견"],
            keywords: ["open-weight models", "frontier closed", "regulated companies"],
            category: .challenge
        )
    ]

    // 1. Paraphrased zero-literal-overlap English questions (with ubiquitous "AWS"/"AI" noise!)
    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "Why are you looking to leave AWS right now?",
        preparedAnswers: guide
    ).first?.answer.badge == "1")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "Tell me about a mistake you made or a bad call where you misjudged a market.",
        preparedAnswers: guide
    ).first?.answer.badge == "9")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "Can you share some tough constructive criticism you got from a manager?",
        preparedAnswers: guide
    ).first?.answer.badge == "11")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "What is a weakness or growth area you are still working on?",
        preparedAnswers: guide
    ).first?.answer.badge == "12")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "What worries or scares you about rapid AI progress and job displacement?",
        preparedAnswers: guide
    ).first?.answer.badge == "17")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "What would you push back on about our open source model approach?",
        preparedAnswers: guide
    ).first?.answer.badge == "18")

    // 2. STT phonetic garbling ("and tropic" -> "anthropic") & pure Korean cross-lingual queries
    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "Why do you want to join and tropic?",
        preparedAnswers: guide
    ).first?.answer.badge == "★")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "왜 지금 AWS를 떠나려고 하시나요?",
        preparedAnswers: guide
    ).first?.answer.badge == "1")

    #expect(InterviewPreparedAnswerMatcher.rank(
        question: "가장 뼈아팠던 피드백이나 지적을 받았던 경험이 있나요?",
        preparedAnswers: guide
    ).first?.answer.badge == "11")

    // 3. Housekeeping / greeting filter & Prepared-Guide semantic resonance boost
    #expect(InterviewTurnCatcher.questionConfidenceScore("Can you hear me okay? Nice to meet you!", speakerRole: .interviewer, preparedAnswers: guide) == 0)
    #expect(InterviewTurnCatcher.questionConfidenceScore("안녕하세요, 소리 잘 들리시나요?", speakerRole: .interviewer, preparedAnswers: guide) == 0)
    #expect(InterviewTurnCatcher.isCompleteQuestionOrPrompt(
        "AWS horizontal cloud platform versus tight feedback loop",
        speakerRole: .interviewer,
        preparedAnswers: guide
    ))

    // 4. Stage 2 LLM semantic reranker prompt & parser
    let rerankPrompt = InterviewPreparedAnswerMatcher.buildRerankPrompt(
        question: "Have you ever miscalculated a bet?",
        translatedQuestion: "잘못된 베팅을 했던 적이 있나요?",
        preparedAnswers: guide,
        targetLanguageName: "한국어"
    )
    #expect(rerankPrompt.input.contains("Tell me about a time when you were wrong."))

    let parsedRerank = InterviewPreparedAnswerMatcher.parseRerankResponse(
        "<think>Choosing #3 (badge 9)</think>```json\n{\"bestIndex\":3,\"runnerUpIndex\":4,\"confidence\":94,\"reason\":\"잘못된 판단과 오판 경험을 묻는 질문입니다.\"}\n```",
        preparedAnswers: guide
    )
    #expect(parsedRerank?.bestAnswerID == guide[2].id)
    #expect(parsedRerank?.runnerUpAnswerID == guide[3].id)
    #expect(parsedRerank?.confidencePercent == 94)

    // Rejects low-confidence irrelevant matches
    let rejected = InterviewPreparedAnswerMatcher.parseRerankResponse(
        "{\"bestIndex\":1,\"runnerUpIndex\":0,\"confidence\":30,\"reason\":\"관련 없음\"}",
        preparedAnswers: guide
    )
    #expect(rejected == nil)
}

@Test @MainActor func interviewRenderCacheMemoizesMatchesAndFeedAcrossRedraws() {
    let cache = InterviewRenderCache()
    var session = InterviewSession()
    session.preparedAnswers = [
        InterviewPreparedAnswer(
            badge: "★",
            question: "Why Anthropic?",
            englishAnswer: "Safe frontier AI [구체 이유].",
            keywords: ["frontier", "safe"],
            category: .motivation
        )
    ]

    let snap1 = cache.matchSnapshot(
        question: "Why do you want to join Anthropic?",
        translated: nil,
        category: .motivation,
        session: session
    )
    let snap2 = cache.matchSnapshot(
        question: "Why do you want to join Anthropic?",
        translated: nil,
        category: .motivation,
        session: session
    )
    #expect(snap1.rankedPrepared == snap2.rankedPrepared)
    #expect(snap1.rankedPrepared.first?.answer.badge == "★")
    #expect(session.preparedAnswers[0].unfinishedPlaceholders == ["[구체 이유]"])

    var convo = Conversation(title: "캐시 테스트")
    let line = "[Mac 재생음] Why Anthropic?"
    convo.transcript = line
    convo.transcriptSpans = [TranscriptSpan(date: Date(), start: 0, text: line)]
    let feed1 = cache.feedSnapshot(conversation: convo, includeSystemAudio: true, systemAudioOnly: false, session: session)
    let feed2 = cache.feedSnapshot(conversation: convo, includeSystemAudio: true, systemAudioOnly: false, session: session)
    #expect(feed1.entries == feed2.entries)
    #expect(feed1.groups.count == 1)

    // Mutating transcript invalidates feed cache cleanly
    let line2 = "[마이크] Because of safety."
    convo.transcript = "\(line)\n\(line2)"
    convo.transcriptSpans?.append(TranscriptSpan(date: Date(), start: line.count + 1, text: line2))
    let feed3 = cache.feedSnapshot(conversation: convo, includeSystemAudio: true, systemAudioOnly: false, session: session)
    #expect(feed3.groups.count == 2)
}

@Test @MainActor func liveSTTDisplayStoreRetainsRollingHistoryAndPerSourceIsolation() {
    let store = LiveSTTDisplayStore()

    // 1. Interviewer speaks 2 complete sentences — both remain readable in recentLines
    store.commit(text: "Walk me through your most impactful distributed systems project.", sourceTag: "Mac 재생음")
    store.commit(text: "What trade-offs did you make for latency and consistency?", sourceTag: "Mac 재생음")
    // 2. Candidate makes a short mic sound — interviewer sentences must NOT be wiped out
    store.commit(text: "Um, sure.", sourceTag: "마이크")
    store.update(text: "Let me think", sourceTag: "마이크")

    let allRecent = store.recentLines(limit: 3)
    #expect(allRecent.count == 3)
    #expect(allRecent[0].text == "Walk me through your most impactful distributed systems project.")
    #expect(allRecent[1].text == "What trade-offs did you make for latency and consistency?")
    #expect(allRecent[2].text == "Um, sure.")

    // 3. Filtering to interviewer ("Mac 재생음") hides mic chatter and preserves interviewer sentences
    let interviewerRecent = store.recentLines(sourceTag: "Mac 재생음", limit: 3)
    #expect(interviewerRecent.count == 2)
    #expect(interviewerRecent.last?.text == "What trade-offs did you make for latency and consistency?")
    #expect(store.interimText(forSourceTag: "Mac 재생음") == nil)
    #expect(store.interimText(forSourceTag: "마이크") == "Let me think")

    // 4. Non-punctuated continuation from same source merges smoothly without duplicating
    store.commit(text: "Could you also explain", sourceTag: "Mac 재생음")
    store.commit(text: "how you monitored p99 tail latency?", sourceTag: "Mac 재생음")
    let updatedInterviewer = store.recentLines(sourceTag: "Mac 재생음", limit: 3)
    #expect(updatedInterviewer.count == 3)
    #expect(updatedInterviewer.last?.text == "Could you also explain how you monitored p99 tail latency?")

    // 5. Full clear resets rolling history cleanly
    store.clear()
    #expect(store.recentUtterances.isEmpty)
}

@Test func interviewTranslationMatchingHandlesFuzzyRevisionsAndDisplayModes() {
    let translations = [
        TranslationEntry(
            source: "[Mac 재생음] Tell me about a time you solved a complex scaling issue in production.",
            translated: "프로덕션에서 복잡한 스케일링 문제를 해결했던 경험을 말씀해 주세요."
        )
    ]

    // Minor STT word/punctuation revision still matches the Korean translation
    let matched = InterviewSpeakerFeedBuilder.matchTranslation(
        for: "Tell me about the time you solved complex scaling issues in production",
        in: translations
    )
    #expect(matched == "프로덕션에서 복잡한 스케일링 문제를 해결했던 경험을 말씀해 주세요.")

    // Unrelated sentence must not falsely match
    let unrelated = InterviewSpeakerFeedBuilder.matchTranslation(
        for: "What are your salary expectations for this role?",
        in: translations
    )
    #expect(unrelated == nil)

    // Display mode cycles through translationFirst ("번역 크게") cleanly
    #expect(InterviewTranslationDisplayMode.both.next == .translationFirst)
    #expect(InterviewTranslationDisplayMode.translationFirst.label == "번역 크게")
    #expect(InterviewTranslationDisplayMode.translationFirst.next == .translationOnly)
    #expect(InterviewTranslationDisplayMode.translationOnly.next == .originalOnly)
    #expect(InterviewTranslationDisplayMode.originalOnly.next == .both)
}

@Test func speakerSplitTranslationRetainsTwoWayMicTurnsLongHistoriesAndPreview() {
    // 1. Two-way bilingual mic reverse-translation (Korean mic -> English) must NOT be dropped
    //    by `TranslationPolicy.plan(..., targetLanguage: "ko-KR")` — otherwise translation stalls forever!
    let turn1 = "[Mac 재생음] Why do you want to join our team?\n"
    let turn2 = "[마이크] 안전하고 신뢰할 수 있는 시스템을 만들고 싶습니다.\n"
    let turn3 = "[Mac 재생음] Tell me about a challenging scaling problem."
    let fullTranscript = turn1 + turn2 + turn3

    let e1 = TranslationEntry(
        source: turn1,
        translated: "우리 팀에 합류하고 싶은 이유가 무엇인가요?",
        sourceLanguageCode: "en-US",
        targetLanguage: "ko-KR",
        sourceStart: 0,
        sourceEnd: turn1.count
    )
    let e2 = TranslationEntry(
        source: turn2,
        translated: "I want to build safe and reliable systems.",
        sourceLanguageCode: "ko-KR",
        targetLanguage: "en-US",
        sourceStart: turn1.count,
        sourceEnd: turn1.count + turn2.count
    )

    let nextWork = TranslationPolicy.plan(
        transcript: fullTranscript,
        entries: [e1, e2],
        flush: false,
        targetLanguage: "ko-KR",
        minSentences: 1,
        maxSentences: 1
    )
    #expect(nextWork.retained.count == 2)
    #expect(nextWork.source == turn3)
    #expect(nextWork.start == turn1.count + turn2.count)

    // 2. Long conversations (>45 spans & >45 translations) must NOT lose translations in InterviewSpeakerFeedBuilder
    var convo = Conversation(title: "긴 영어 면접")
    var transcript = ""
    var spans: [TranscriptSpan] = []
    var translations: [TranslationEntry] = []
    let now = Date()
    for i in 0..<48 {
        let isInterviewer = i % 2 == 0
        let prefix = isInterviewer ? "[Mac 재생음] " : "[마이크] "
        let body = isInterviewer ? "Interviewer question number \(i)." : "Candidate answer number \(i)."
        let chunk = (i == 0 ? "" : "\n") + prefix + body
        let start = transcript.count
        transcript += chunk
        let end = transcript.count
        spans.append(TranscriptSpan(date: now.addingTimeInterval(Double(i)), start: start, text: chunk))
        translations.append(TranslationEntry(
            source: chunk,
            translated: isInterviewer ? "면접관 질문 \(i)번 번역" : "내 답변 \(i)번 번역",
            sourceLanguageCode: "en-US",
            targetLanguage: "ko-KR",
            sourceStart: start,
            sourceEnd: end
        ))
    }
    convo.transcript = transcript
    convo.transcriptSpans = spans
    convo.translations = translations

    let built = InterviewSpeakerFeedBuilder.buildEntries(
        from: convo,
        includeSystemAudio: true,
        systemAudioOnly: false,
        session: InterviewSession(),
        limit: 20
    )
    #expect(built.count == 20)
    #expect(built.allSatisfy { ($0.translated ?? "").isEmpty == false })
    #expect(built.first?.translated == "내 답변 47번 번역")

    // 3. Pending translationPreview is surfaced immediately on matching speaker entries
    var previewConvo = Conversation(title: "프리뷰 테스트")
    let line = "[Mac 재생음] How do you handle incident postmortems?"
    previewConvo.transcript = line
    previewConvo.transcriptSpans = [TranscriptSpan(date: now, start: 0, text: line)]
    let preview = TranslationEntry(
        source: line,
        translated: "장애 사후 분석은 어떻게 진행하시나요?",
        targetLanguage: "ko-KR"
    )
    let previewEntries = InterviewSpeakerFeedBuilder.buildEntries(
        from: previewConvo,
        includeSystemAudio: true,
        systemAudioOnly: false,
        session: InterviewSession(),
        translationPreview: preview
    )
    #expect(previewEntries.first?.translated == "장애 사후 분석은 어떻게 진행하시나요?")
}

@Test @MainActor func interviewCoachParagraphNormalizationStripsExcessBlankLines() {
    let raw = "First sentence here.\n\n   \nSecond paragraph line 1.\nSecond paragraph line 2.\r\n\r\n\r\nThird paragraph."
    let paragraphs = InterviewWorkspaceView.normalizedCoachParagraphs(from: raw)
    #expect(paragraphs == [
        "First sentence here.",
        "Second paragraph line 1.\nSecond paragraph line 2.",
        "Third paragraph."
    ])
}
