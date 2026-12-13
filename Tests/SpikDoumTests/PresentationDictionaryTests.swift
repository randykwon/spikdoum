import Foundation
import SwiftUI
import Testing
@testable import SpikDoum

@Test func builtInPresentationDictionaryContainsAllElevenCoreVerbs() {
    let entries = PresentationDictionaryCatalog.builtInEntries
    #expect(entries.count == 11)
    #expect(entries.map(\.number) == Array(1...11))
    #expect(entries.first?.term == "join")
    #expect(entries.last?.term == "share")
    for entry in entries {
        #expect(!entry.meaning.isEmpty)
        #expect(!entry.usageNote.isEmpty)
        #expect(!entry.examples.isEmpty)
    }
}

@Test func dictionarySearchMatchesKoreanSituationsAndRelatedExpressions() {
    let entries = PresentationDictionaryCatalog.builtInEntries

    // English related expression search ("cut out" -> lose)
    let cutOut = PresentationDictionarySearch.filter(entries: entries, query: "cut out")
    #expect(cutOut.first?.term == "lose")

    // English related expression search ("bear with me" -> pull up)
    let bearWithMe = PresentationDictionarySearch.filter(entries: entries, query: "bear with me")
    #expect(bearWithMe.first?.term == "pull up")

    // Korean situational search ("채팅 링크" -> share)
    let chatLink = PresentationDictionarySearch.filter(entries: entries, query: "채팅 링크")
    #expect(chatLink.first?.term == "share")

    // Korean meaning/related search ("takeaway" -> put [사람] on the spot)
    let takeaway = PresentationDictionarySearch.filter(entries: entries, query: "takeaway")
    #expect(takeaway.first?.term == "put [사람] on the spot")

    // Related sub-expression search ("run through" -> make it quick)
    let runThrough = PresentationDictionarySearch.filter(entries: entries, query: "run through")
    #expect(runThrough.first?.term == "make it quick")

    // Closing search ("마무리" -> wrap up / join)
    let closing = PresentationDictionarySearch.filter(entries: entries, query: "마무리")
    #expect(closing.contains { $0.term == "wrap up" })
}

@Test func dictionarySpeakableTextStripsKoreanParentheticalNote() {
    let raw = "Thank you for joining us. (시작/끝 모두 활용 가능)"
    #expect(PresentationDictionarySearch.speakableText(from: raw) == "Thank you for joining us.")
    let plain = "Let's move on and (we can) circle back at the end."
    #expect(PresentationDictionarySearch.speakableText(from: plain) == plain)
}

@Test @MainActor func dictionaryStorePersistsFavoritesAndCustomEntries() throws {
    let suiteName = "spikdoum.dict.test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = PresentationDictionaryStore(defaults: defaults)
    store.toggleFavorite("builtin-verb-03-pull-up")
    store.addCustomEntry(
        term: "touch base",
        meaning: "간단히 연락해 확인하다",
        usageNote: "후속 미팅 제안 시 사용",
        situation: .qaResponse,
        examplesText: "- Let's touch base next week.\n- I'll touch base with the team.",
        relatedText: "follow up: 후속 조치하다"
    )
    #expect(store.isFavorite("builtin-verb-03-pull-up"))
    #expect(store.customEntries.count == 1)
    #expect(store.customEntries.first?.examples.count == 2)
    #expect(store.customEntries.first?.related.first?.term == "follow up")

    let reloaded = PresentationDictionaryStore(defaults: defaults)
    #expect(reloaded.isFavorite("builtin-verb-03-pull-up"))
    #expect(reloaded.customEntries.first?.term == "touch base")
}

@Test func pptxSlideOrderFollowsPresentationXMLInsteadOfFileNumbers() {
    let entries = [
        "ppt/presentation.xml",
        "ppt/_rels/presentation.xml.rels",
        "ppt/slides/slide1.xml",
        "ppt/slides/slide2.xml",
        "ppt/slides/slide3.xml"
    ]
    let presentationXML = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
      <p:sldIdLst>
        <p:sldId id="256" r:id="rId3"/>
        <p:sldId id="257" r:id="rId1"/>
        <p:sldId id="258" r:id="rId2"/>
      </p:sldIdLst>
    </p:presentation>
    """.utf8)
    let relsXML = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide1.xml"/>
      <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide2.xml"/>
      <Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide3.xml"/>
    </Relationships>
    """.utf8)

    let ordered = PPTXSlideImporter.orderedSlideEntries(
        from: entries,
        presentationXML: presentationXML,
        presentationRelsXML: relsXML
    )
    #expect(ordered == [
        "ppt/slides/slide3.xml",
        "ppt/slides/slide1.xml",
        "ppt/slides/slide2.xml"
    ])
}

@Test func pptxTitleExtractionPrefersTitlePlaceholderOverEarlierHeaderShape() {
    let slideXML = Data("""
    <?xml version="1.0" encoding="UTF-8"?>
    <p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
      <p:cSld>
        <p:spTree>
          <p:sp>
            <p:nvSpPr><p:cNvPr id="2" name="Eyebrow"/><p:cNvSpPr/><p:nvPr><p:ph type="hdr"/></p:nvPr></p:nvSpPr>
            <p:txBody><a:p><a:r><a:rPr sz="1000"/><a:t>CONFIDENTIAL HEADER</a:t></a:r></a:p></p:txBody>
          </p:sp>
          <p:sp>
            <p:nvSpPr><p:cNvPr id="3" name="SlideNum"/><p:cNvSpPr/><p:nvPr><p:ph type="sldNum"/></p:nvPr></p:nvSpPr>
            <p:txBody><a:p><a:r><a:t>4</a:t></a:r></a:p></p:txBody>
          </p:sp>
          <p:sp>
            <p:nvSpPr><p:cNvPr id="4" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
            <p:txBody><a:p><a:r><a:rPr sz="3200"/><a:t>Q4 Revenue Growth Strategy</a:t></a:r></a:p></p:txBody>
          </p:sp>
          <p:sp>
            <p:nvSpPr><p:cNvPr id="5" name="Body"/><p:cNvSpPr/><p:nvPr><p:ph type="body"/></p:nvPr></p:nvSpPr>
            <p:txBody><a:p><a:r><a:rPr sz="1800"/><a:t>Enterprise retention reached 98%</a:t></a:r></a:p></p:txBody>
          </p:sp>
        </p:spTree>
      </p:cSld>
    </p:sld>
    """.utf8)

    let parsed = PPTXSlideImporter.parseSlideTitleAndBullets(slideXML, slideNumber: 4)
    #expect(parsed.title == "Q4 Revenue Growth Strategy")
    #expect(parsed.hasExplicitTitle == true)
    #expect(parsed.bullets == ["Enterprise retention reached 98%"])
}

@Test func mergeLiveNotesPrefersExplicitDiskTitleOverFallbackLiveTitle() {
    let disk = [
        ImportedPPTSlide(number: 1, title: "True Slide One", bullets: ["Point A"], speakerNotes: ["Old note"], hasExplicitTitle: true)
    ]
    let live = [
        ImportedPPTSlide(number: 1, title: "Eyebrow Tag", bullets: [], speakerNotes: ["Updated live note"], hasExplicitTitle: false)
    ]
    let merged = PPTSlideSyncMonitor.mergeLiveNotes(baseSlides: disk, liveSlides: live)
    #expect(merged.first?.title == "True Slide One")
    #expect(merged.first?.speakerNotes == ["Updated live note"])
    #expect(merged.first?.bullets == ["Point A"])
}

@Test func meetingModeQuestionDetectorCatchesMultilingualQuestionsAndRejectsNoise() {
    // Korean questions without '?'
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] 이 기능은 다음 분기에 적용할 수 있을까요", sourceTag: "Mac 재생음", inQAMode: false, perspective: .meeting))
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[마이크] 배포 일정이 어떻게 되나요", sourceTag: "마이크", inQAMode: false, perspective: .meeting))
    // English questions with & without '?'
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] Could you walk us through the rollout timeline", sourceTag: "Mac 재생음", inQAMode: false, perspective: .meeting))
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[마이크] What is the expected latency after migration?", sourceTag: "마이크", inQAMode: false, perspective: .standard))
    // Japanese & Chinese questions
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] 来週までに共有していただけますでしょうか", sourceTag: "Mac 재생음", inQAMode: false, perspective: .meeting))
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] 这个方案什么时候可以上线吗", sourceTag: "Mac 재생음", inQAMode: false, perspective: .learning))

    // Normal Meeting statements on [Mac 재생음] must NOT be false-captured as questions.
    #expect(!QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] We shipped the backend release yesterday afternoon.", sourceTag: "Mac 재생음", inQAMode: false, perspective: .meeting))
    #expect(!QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] 어제 배포한 백엔드 서버는 안정적으로 동작하고 있습니다.", sourceTag: "Mac 재생음", inQAMode: false, perspective: .meeting))

    // Trivial conversational fillers must NOT be captured.
    #expect(!QuestionAudioClipRecorder.isLikelyQuestion("Really?", sourceTag: "Mac 재생음", inQAMode: false, perspective: .meeting))
    #expect(!QuestionAudioClipRecorder.isLikelyQuestion("Right?", sourceTag: "마이크", inQAMode: false, perspective: .standard))
    #expect(!QuestionAudioClipRecorder.isLikelyQuestion("진짜?", sourceTag: "마이크", inQAMode: false, perspective: .meeting))
}

@Test func presentationModeCatchesInPersonMicAndRemoteAudienceQuestions() {
    // Remote audience speech over [Mac 재생음] during a talk is captured even without '?'
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[Mac 재생음] I have a follow up on the Q3 numbers", sourceTag: "Mac 재생음", inQAMode: false, perspective: .presentation))
    // In-person room question heard via presenter's mic during the talk (inQAMode == false) is also captured.
    #expect(QuestionAudioClipRecorder.isLikelyQuestion("[마이크] Could you explain how pricing scales for enterprise teams", sourceTag: "마이크", inQAMode: false, perspective: .presentation))
}

@Test func focusedQuestionExtractorIsolatesTrailingQuestionInLongSpan() {
    let longSpan = "[Mac 재생음] Thanks for sharing the architecture overview and all the benchmark results from Q3 across the US and Europe regions. We saw similar load patterns last quarter. Could you clarify how failover works when a regional node goes down?"
    let extracted = QuestionAudioClipRecorder.extractFocusedQuestionText(longSpan)
    #expect(extracted == "Could you clarify how failover works when a regional node goes down?")
}

@Test func cueCardFormatterStripsDuplicateBulletsExtractsMetaAndSeparatesBilingualSections() {
    let card = PresentationCueCard(
        id: "card-0",
        index: 0,
        title: "핵심 성과 & 데이터",
        plannedMinutes: 2.0,
        bodyLines: [
            "- 예상 배분 시간: 0:45 (누적 0:45)",
            "- [English Script]",
            "- 1. We achieved a **35%** reduction in latency across Q3.",
            "- Key Takeaway: Customer satisfaction improved by 2.5x.",
            "- [한국어 대본]",
            "• 1) 이번 3분기에 지연 시간을 **35%** 단축했습니다.",
            "- 핵심: 고객 만족도가 2.5배 상승했습니다."
        ],
        subNotes: [
            "슬라이드 화면: 35% 절감 · Q3 지표 · 2.5x 성장",
            "수치(35%) 말할 때 잠시 멈추고 시선 맞추기"
        ]
    )

    let formatted = CueCardReadabilityFormatter.format(card)
    #expect(formatted.metadata.count == 1)
    #expect(formatted.metadata.first?.label == "예상 배분 시간")
    #expect(formatted.metadata.first?.value == "0:45 (누적 0:45)")
    #expect(formatted.isBilingual)
    #expect(formatted.estimatedReadSeconds > 0)
    #expect(formatted.slidePreviewNotes == ["35% 절감 · Q3 지표 · 2.5x 성장"])
    #expect(formatted.stageNotes == ["수치(35%) 말할 때 잠시 멈추고 시선 맞추기"])

    // English-only filter keeps English header + 2 English cue points and drops Korean header/points.
    let enBlocks = formatted.filteredBlocks(languageFilter: .english)
    #expect(enBlocks.count == 3)
    if case .sectionHeader(let title, let lang) = enBlocks[0].kind {
        #expect(title == "English Script")
        #expect(lang == .english)
    } else {
        Issue.record("Expected English section header first")
    }
    if case .cuePoint(let badge, let lead, let text, let lang) = enBlocks[1].kind {
        #expect(badge == "1")
        #expect(lead == nil)
        #expect(text == "We achieved a **35%** reduction in latency across Q3.")
        #expect(lang == .english)
    } else {
        Issue.record("Expected numbered English cue point")
    }
    if case .cuePoint(let badge, let lead, let text, _) = enBlocks[2].kind {
        #expect(badge == nil)
        #expect(lead == "Key Takeaway")
        #expect(text == "Customer satisfaction improved by 2.5x.")
    } else {
        Issue.record("Expected lead-labeled English cue point")
    }

    // Korean-only filter keeps Korean header + 2 Korean cue points.
    let koBlocks = formatted.filteredBlocks(languageFilter: .korean)
    #expect(koBlocks.count == 3)
    if case .cuePoint(let badge, _, let text, let lang) = koBlocks[1].kind {
        #expect(badge == "1")
        #expect(!text.hasPrefix("•"))
        #expect(!text.hasPrefix("-"))
        #expect(lang == .korean)
    } else {
        Issue.record("Expected numbered Korean cue point")
    }
}

@Test func cueCardFormatterPreservesBoldWhenStrippingBulletsAndAvoidsSplittingURLs() {
    #expect(CueCardReadabilityFormatter.stripLeadingBullet("**Important** takeaway") == "**Important** takeaway")
    #expect(CueCardReadabilityFormatter.stripLeadingBullet("- • Nested bullet") == "Nested bullet")

    let urlSplit = CueCardReadabilityFormatter.extractLeadLabel(from: "https://example.com/demo")
    #expect(urlSplit.leadLabel == nil)
    #expect(urlSplit.body == "https://example.com/demo")

    let timeSplit = CueCardReadabilityFormatter.extractLeadLabel(from: "10:30 시작 예정")
    #expect(timeSplit.leadLabel == nil)
}

@Test func cueCardRichTextBuilderHighlightsMetricsAndMarkdownBold() {
    let rendered = CueCardReadabilityFormatter.styledAttributedText(
        "We cut latency by 35% and achieved **zero downtime** in Q3.",
        fontSize: 20,
        highlightMetrics: true,
        accentColor: .purple
    )
    let plain = String(rendered.characters)
    #expect(plain == "We cut latency by 35% and achieved zero downtime in Q3.")
    let highlightedRuns = rendered.runs.filter { $0.backgroundColor != nil }
    #expect(highlightedRuns.count >= 3) // 35%, zero downtime, Q3
}

@Test func cueCardSpeechTrackerDetectsEnglishAndKoreanMentionedAndUnmentionedPoints() {
    let card = PresentationCueCard(
        id: "card-1",
        index: 1,
        title: "핵심 성과 & 데이터",
        plannedMinutes: 3,
        bodyLines: [
            "- [English]",
            "- We achieved a 35% reduction in latency across the pipeline.",
            "- Enterprise onboarding time dropped from two weeks to one day.",
            "- [한국어]",
            "- 이번 분기 고객 만족도가 크게 상승했습니다.",
            "- 내년 상반기에는 일본 시장 진출을 계획하고 있습니다."
        ],
        subNotes: []
    )
    let formatted = CueCardReadabilityFormatter.format(card)
    let spoken = """
    We cut latency by thirty-five percent across the whole pipeline.
    이번 분기에 고객만족도가 상당히 올라갔습니다.
    """
    let corpus = CueCardSpeechTracker.prepareCorpus(spoken)
    let summary = CueCardSpeechTracker.evaluate(
        card: card,
        formatted: formatted,
        corpus: corpus,
        autoMentioned: [:],
        manualOverrides: [:]
    )

    #expect(summary.totalPoints == 4)
    #expect(summary.mentionedCount == 2)
    #expect(summary.unmentionedCount == 2)
    #expect(!summary.isFullyCovered)

    let cueBlocks = formatted.blocks.filter(\.isCuePoint)
    #expect(summary.byBlockID[cueBlocks[0].id]?.status == .mentioned)
    #expect(summary.byBlockID[cueBlocks[1].id]?.status == .unmentioned)
    #expect(summary.byBlockID[cueBlocks[2].id]?.status == .mentioned)
    #expect(summary.byBlockID[cueBlocks[3].id]?.status == .unmentioned)

    let onlyUnmentioned = summary.unmentionedBlocks(from: formatted.blocks)
    // Both section headers remain because each section still has 1 unmentioned point.
    #expect(onlyUnmentioned.filter(\.isCuePoint).count == 2)
}

@Test func cueCardSpeechTrackerIgnoresAudienceAudioAndUsesPresenterTranslations() {
    let spans = [
        TranscriptSpan(date: Date(), start: 0, text: "[Mac 재생음] We achieved a 35% reduction in latency across the pipeline."),
        TranscriptSpan(date: Date(), start: 80, text: "[마이크] We improved reliability for global enterprise teams.")
    ]
    let translations = [
        TranslationEntry(
            source: "[마이크] We improved reliability for global enterprise teams.",
            translated: "글로벌 엔터프라이즈 팀의 안정성을 크게 높였습니다.",
            targetLanguage: "ko"
        ),
        TranslationEntry(
            source: "[Mac 재생음] How about pricing?",
            translated: "가격 정책은 어떻게 되나요?",
            targetLanguage: "ko"
        )
    ]

    let corpusText = CueCardSpeechTracker.presenterSpokenCorpus(
        transcript: "",
        spans: spans,
        translations: translations
    )
    #expect(!corpusText.contains("35%"))
    #expect(!corpusText.contains("가격 정책"))
    #expect(corpusText.contains("reliability"))
    #expect(corpusText.contains("안정성"))

    let card = PresentationCueCard(
        id: "card-2",
        index: 2,
        title: "안정성",
        plannedMinutes: 2,
        bodyLines: [
            "- 글로벌 엔터프라이즈 팀의 안정성을 개선했습니다.",
            "- We achieved a 35% reduction in latency across the pipeline."
        ],
        subNotes: []
    )
    let formatted = CueCardReadabilityFormatter.format(card)
    let prepared = CueCardSpeechTracker.prepareCorpus(corpusText)
    let summary = CueCardSpeechTracker.evaluate(
        card: card,
        formatted: formatted,
        corpus: prepared,
        autoMentioned: [:],
        manualOverrides: [:]
    )
    let cueBlocks = formatted.blocks.filter(\.isCuePoint)
    // Korean cue matched via live translation of presenter's English mic speech!
    #expect(summary.byBlockID[cueBlocks[0].id]?.status == .mentioned)
    // Audience [Mac 재생음] line must NOT mark the second cue as mentioned.
    #expect(summary.byBlockID[cueBlocks[1].id]?.status == .unmentioned)
}

@Test func cueCardSpeechTrackerRespectsManualOverridesAndHidesCompletedSectionHeaders() {
    let card = PresentationCueCard(
        id: "card-3",
        index: 3,
        title: "요약",
        plannedMinutes: 1,
        bodyLines: [
            "- [오프닝]",
            "- First takeaway about automation.",
            "- [마무리]",
            "- Final call to action for Q4 rollout."
        ],
        subNotes: []
    )
    let formatted = CueCardReadabilityFormatter.format(card)
    let cueBlocks = formatted.blocks.filter(\.isCuePoint)
    let firstKey = CueCardSpeechTracker.cueKey(cardID: card.id, block: cueBlocks[0])
    let secondKey = CueCardSpeechTracker.cueKey(cardID: card.id, block: cueBlocks[1])

    // Manually mark first as mentioned and second as explicitly unmentioned even if persisted.
    let summary = CueCardSpeechTracker.evaluate(
        card: card,
        formatted: formatted,
        corpus: CueCardSpeechTracker.prepareCorpus(""),
        autoMentioned: [secondKey: Date()],
        manualOverrides: [firstKey: true, secondKey: false]
    )
    #expect(summary.byBlockID[cueBlocks[0].id]?.status == .mentioned)
    #expect(summary.byBlockID[cueBlocks[0].id]?.isManualOverride == true)
    #expect(summary.byBlockID[cueBlocks[1].id]?.status == .unmentioned)
    #expect(summary.byBlockID[cueBlocks[1].id]?.isManualOverride == true)

    // `[오프닝]` header should disappear from unmentioned-only list since its only cue is mentioned!
    let unmentionedOnly = summary.unmentionedBlocks(from: formatted.blocks)
    #expect(unmentionedOnly.count == 2)
    if case .sectionHeader(let title, _) = unmentionedOnly[0].kind {
        #expect(title == "마무리")
    } else {
        Issue.record("Expected only the remaining section header '마무리'")
    }
}

@Test func upcomingSlidesHighlightsPrioritizesKeyMetricsAndBoldPoints() {
    let cards = [
        PresentationCueCard(id: "c0", index: 0, title: "오프닝", plannedMinutes: 1, bodyLines: ["- Welcome everyone."], subNotes: []),
        PresentationCueCard(
            id: "c1",
            index: 1,
            title: "핵심 성과",
            plannedMinutes: 3,
            bodyLines: [
                "- Let's review our Q3 operational milestones.",
                "- Regular background sentence without emphasis.",
                "- Another minor transitional detail.",
                "- We achieved a **35%** latency reduction and 2.5x throughput.",
                "- Key Takeaway: Customer satisfaction hit an all-time high."
            ],
            subNotes: ["수치 강조할 때 잠깐 멈추기"]
        ),
        PresentationCueCard(
            id: "c2",
            index: 2,
            title: "라이브 데모",
            plannedMinutes: 4,
            bodyLines: [
                "- [English]",
                "- Let me walk through the live dashboard.",
                "- [한국어]",
                "- 실시간 대시보드를 직접 보여드리겠습니다."
            ],
            subNotes: []
        )
    ]

    let upcoming = CueCardReadabilityFormatter.upcomingHighlights(
        cards: cards,
        after: 0,
        limit: 4,
        maxBulletsPerSlide: 3,
        languageFilter: .english
    )
    #expect(upcoming.count == 2)
    #expect(upcoming[0].cardIndex == 1)
    #expect(upcoming[0].offsetFromCurrent == 1)
    #expect(upcoming[0].stageHint == "수치 강조할 때 잠깐 멈추기")
    #expect(upcoming[0].keyMetrics.contains("Q3"))
    #expect(upcoming[0].keyMetrics.contains("35%"))
    // Keeps opening anchor + highest-signal bold/metric & lead-labeled points (3 total)
    #expect(upcoming[0].highlights.count == 3)
    #expect(upcoming[0].highlights[0].contains("Q3"))
    #expect(upcoming[0].highlights[1].contains("35%"))

    // Bilingual slide respects `.english` filter for upcoming highlights
    #expect(upcoming[1].cardIndex == 2)
    #expect(upcoming[1].offsetFromCurrent == 2)
    #expect(upcoming[1].highlights == ["Let me walk through the live dashboard."])
}

@Test func dockColumnLayoutMovesPanelsUpDownLeftRightStacksSplitsAndDrops() {
    let all = Set(PresentationPanelKind.allCases)
    var dock = DockColumnLayout(columns: PresentationPanelKind.defaultColumns)
    // Default: [[.flowMap], [.cueCards], [.liveSTT, .tools], [.slidePreview]]
    #expect(dock.columns == [[.flowMap], [.cueCards], [.liveSTT, .tools], [.slidePreview]])
    #expect(dock.canMoveDown(.liveSTT, visible: all))
    #expect(!dock.canMoveUp(.liveSTT, visible: all))
    #expect(dock.canMoveUp(.tools, visible: all))

    // Move right 2 panels up/down
    dock.moveDown(.liveSTT, visible: all)
    #expect(dock.columns == [[.flowMap], [.cueCards], [.tools, .liveSTT], [.slidePreview]])
    dock.moveUp(.liveSTT, visible: all)
    #expect(dock.columns == [[.flowMap], [.cueCards], [.liveSTT, .tools], [.slidePreview]])

    // Move .liveSTT left into .cueCards column, then move it up above .cueCards
    dock.moveLeft(.liveSTT, visible: all)
    #expect(dock.columns == [[.flowMap], [.cueCards, .liveSTT], [.tools], [.slidePreview]])
    dock.moveUp(.liveSTT, visible: all)
    #expect(dock.columns == [[.flowMap], [.liveSTT, .cueCards], [.tools], [.slidePreview]])

    // Split .liveSTT into its own standalone column
    dock.toggleStackOrSplit(.liveSTT, visible: all)
    #expect(dock.columns == [[.flowMap], [.cueCards], [.liveSTT], [.tools], [.slidePreview]])

    // Move standalone column right/left
    dock.moveRight(.liveSTT, visible: all)
    #expect(dock.columns == [[.flowMap], [.cueCards], [.tools], [.liveSTT], [.slidePreview]])

    // Drag-and-drop: stack .tools above .cueCards, then swap .liveSTT with .tools
    dock.drop(.tools, onto: .cueCards, placement: .above)
    #expect(dock.columns == [[.flowMap], [.tools, .cueCards], [.liveSTT], [.slidePreview]])
    dock.drop(.liveSTT, onto: .tools, placement: .swap)
    #expect(dock.columns == [[.flowMap], [.liveSTT, .cueCards], [.tools], [.slidePreview]])
}

@Test func panelLayoutPersistsAll2DDockArrangementsAndMigratesLegacyJSON() throws {
    let suite = "SpikDoum.DockPersistence.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    var layout = PanelLayout()
    let presAll = Set(PresentationPanelKind.allCases)
    let linkedAll = Set(LinkedDockPanelKind.allCases)
    let splitAll = Set(SplitDockPanelKind.allCases)

    // Customize Presentation right 2 panels + Linked + Split docks
    layout.presentationDock.moveDown(.liveSTT, visible: presAll)
    layout.presentationQADock.moveDown(.qaTranslation, visible: Set(PresentationQAPanelKind.allCases))
    layout.linkedDock.moveUp(.script, visible: linkedAll)
    layout.linkedDock.drop(.questionNotes, onto: .coach, placement: .below)
    layout.splitDock.moveLeft(.summary, visible: splitAll)
    layout.save(defaults: defaults)

    let reloaded = PanelLayout.load(defaults: defaults)
    #expect(reloaded.presentationDock.columns == [[.flowMap], [.cueCards], [.tools, .liveSTT], [.slidePreview]])
    #expect(reloaded.presentationQADock.columns == [[.cueCards], [.qaCoach, .qaTranslation]])
    #expect(reloaded.linkedDock.columns.contains([.script, .summary]))
    #expect(reloaded.linkedDock.columns.contains([.coach, .questionNotes]))
    #expect(reloaded.splitDock.columns.contains([.coach, .summary]))

    // Reset restores all 2D docks to defaults
    var resetLayout = reloaded
    resetLayout.reset()
    #expect(resetLayout.presentationDock.columns == PresentationPanelKind.defaultColumns)
    #expect(resetLayout.linkedDock.columns == LinkedDockPanelKind.defaultColumns)
    #expect(resetLayout.splitDock.columns == SplitDockPanelKind.defaultColumns)

    // Legacy JSON without *Dock keys cleanly migrates summaryScriptReversed into linkedDock/splitDock
    let legacyJSON = #"{"splitOrder":["stt","translation","coach","summaryScript"],"linkedSummaryOnLeft":false,"summaryScriptReversed":true,"hiddenPanels":[]}"#.data(using: .utf8)!
    let migrated = try JSONDecoder().decode(PanelLayout.self, from: legacyJSON)
    #expect(migrated.linkedDock.columns.contains([.script, .summary]))
    #expect(migrated.splitDock.columns.contains([.script, .summary]))
    #expect(migrated.presentationDock.columns.flatMap { $0 }.contains(.flowMap))
}

@Test func cueCardQuickEditReplacesSingleCardPreservingHeadingsAndSlidePreview() {
    let original = """
    # 1. Opening [1:00]
    - Welcome everyone to our quarterly review.
    > 슬라이드 화면: Q4 Overview · Revenue
    > 천천히 시작하기

    # 2. Ontology Finance Agent [2:30]
    - Old bullet line one.
    - Old bullet line two.
    > 슬라이드 화면: Graph · Ontology · Validation
    > 수치 강조

    # 3. Closing [1:00]
    - Thank you and let's open for Q&A.
    """

    let cards = PresentationNotesParser.parse(original)
    #expect(cards.count == 3)

    // Editable text hides auto-generated `슬라이드 화면:` preview while keeping delivery notes
    let editable = PresentationNotesParser.editableNotesText(for: cards[1])
    #expect(editable.contains("Old bullet line one."))
    #expect(editable.contains("> 수치 강조"))
    #expect(!editable.contains("슬라이드 화면:"))

    // Replacing card index 1 preserves heading, duration, slide preview, and untouched cards 0 & 2
    let updated = PresentationNotesParser.replacingCardBody(
        in: original,
        at: 1,
        with: """
        Our ontology reduces hallucination by 42%.
        - Every citation links back to audited ledger rows.
        > 42%에서 잠시 멈춤
        """
    )

    let reparsed = PresentationNotesParser.parse(updated)
    #expect(reparsed.count == 3)
    #expect(reparsed[0].bodyLines == cards[0].bodyLines)
    #expect(reparsed[2].bodyLines == cards[2].bodyLines)
    #expect(reparsed[1].title == "2. Ontology Finance Agent")
    #expect(reparsed[1].plannedMinutes == 2.5)
    #expect(reparsed[1].bodyLines.count == 2)
    #expect(reparsed[1].subNotes.contains("슬라이드 화면: Graph · Ontology · Validation"))
    #expect(reparsed[1].subNotes.contains("42%에서 잠시 멈춤"))
}

@Test func speakerNotesConversionStripsMarkdownBulletsAndDetectsChangedSlides() {
    let before = """
    # 1. Intro [1분]
    - Hello everyone.
    > 슬라이드 화면: Cover Slide

    # 2. Metrics [2분]
    - Latency dropped by 35%.
    > 숫자 강조하기
    """

    let after = """
    # 1. Intro [1분]
    - Hello everyone.
    > 슬라이드 화면: Cover Slide

    # 2. Metrics [2분]
    - Latency dropped by 45% in production.
    > 숫자 강조하기
    """

    let baseline = PresentationNotesParser.speakerNotesBySlide(from: before)
    #expect(baseline[1] == "Hello everyone.")
    #expect(baseline[2] == "Latency dropped by 35%.\n> 숫자 강조하기")

    let changed = PresentationNotesParser.changedSlideNumbers(currentMarkdown: after, baselineNotesBySlide: baseline)
    #expect(changed == [2])
}

@Test func pptNotesWriteBackSerializationAndOutputParsingHandleUnicodeCleanly() {
    let updates = [
        PPTSlideSyncMonitor.SlideNoteUpdate(slideNumber: 3, noteText: "세 번째 슬라이드 \"인용\"\n두 번째 줄"),
        PPTSlideSyncMonitor.SlideNoteUpdate(slideNumber: 1, noteText: "첫 슬라이드 메모\r\n영어 line")
    ]
    let payload = PPTSlideSyncMonitor.serializeNotesWritePayload(updates)
    #expect(payload.hasPrefix("1<<<SPIK_WRITE_BODY>>>첫 슬라이드 메모\n영어 line<<<SPIK_WRITE_SLIDE>>>3<<<SPIK_WRITE_BODY>>>"))
    #expect(!payload.contains("\r"))

    let parsed = PPTSlideSyncMonitor.parseNotesWriteOutput("OK|2|16|CustomerSucess_영어_Simple.pptx", appName: "PowerPoint")
    #expect(parsed == PPTSlideSyncMonitor.NotesWriteResult(
        appName: "PowerPoint",
        presentationName: "CustomerSucess_영어_Simple.pptx",
        updatedCount: 2,
        totalSlides: 16
    ))
    #expect(PPTSlideSyncMonitor.parseNotesWriteOutput("ERROR|NO_DECK", appName: "PowerPoint") == nil)
}

@Test func pptNotesWriteBackScriptsContainPowerPointAndKeynoteHandlers() {
    let pptScript = PPTSlideSyncMonitor.buildNotesWriteScript(for: .powerPoint)
    #expect(pptScript.contains("Microsoft PowerPoint"))
    #expect(pptScript.contains("place holder 2 of notes page"))
    #expect(pptScript.contains("read (POSIX file payloadPath) as «class utf8»"))

    let keynoteScript = PPTSlideSyncMonitor.buildNotesWriteScript(for: .keynote)
    #expect(keynoteScript.contains("Keynote"))
    #expect(keynoteScript.contains("set presenter notes of slide slideNum of doc to bodyText"))
}

@Test func spokenWordRangesUnderlineSpokenEnglishWordsAndFilterUnrelatedStopwords() {
    let line = "Our AI agent achieved a 35% reduction in latency across the pipeline."
    // Speaking only generic stopwords from an earlier slide should NOT underline unrelated words here
    let unrelatedCorpus = CueCardSpeechTracker.prepareCorpus("The and in our a")
    #expect(CueCardSpeechTracker.spokenWordRanges(in: line, corpus: unrelatedCorpus).isEmpty)

    // Speaking part of the line underlines exact spoken content words, metrics, acronyms, and adjacent stopwords
    let partialCorpus = CueCardSpeechTracker.prepareCorpus("Our AI agent achieved a thirty-five percent reduction")
    let matchedWords = CueCardSpeechTracker.spokenWordRanges(in: line, corpus: partialCorpus).map { String(line[$0]) }
    #expect(matchedWords.contains("AI"))
    #expect(matchedWords.contains("agent"))
    #expect(matchedWords.contains("achieved"))
    #expect(matchedWords.contains("35%"))
    #expect(matchedWords.contains("reduction"))
    #expect(matchedWords.contains("Our"))
    #expect(matchedWords.contains("a"))
    #expect(!matchedWords.contains("latency"))
    #expect(!matchedWords.contains("pipeline"))
    #expect(!matchedWords.contains("the"))
}

@Test func spokenWordRangesMatchKoreanParticlesAndLiveInterimOverlay() {
    let line = "온톨로지 기반 금융 에이전트로 지연 시간을 35% 줄이고 정확도를 높였습니다."
    let baseCorpus = CueCardSpeechTracker.prepareCorpus("온톨로지 기반으로 금융 에이전트가")
    let interimCorpus = CueCardSpeechTracker.prepareCorpus("지연 시간을 35퍼센트")

    let matchedWords = CueCardSpeechTracker.spokenWordRanges(
        in: line,
        corpus: baseCorpus,
        liveInterimCorpus: interimCorpus
    ).map { String(line[$0]) }

    #expect(matchedWords.contains("온톨로지"))
    #expect(matchedWords.contains("기반"))
    #expect(matchedWords.contains("금융"))
    #expect(matchedWords.contains("에이전트로"))
    #expect(matchedWords.contains("지연"))
    #expect(matchedWords.contains("시간을"))
    #expect(matchedWords.contains("35%"))
    #expect(!matchedWords.contains("정확도를"))
    #expect(!matchedWords.contains("높였습니다"))
}

@Test func styledAttributedTextAppliesUnderlineOnlyToSpokenWords() {
    let corpus = CueCardSpeechTracker.prepareCorpus("We achieved 35% latency")
    let attr = CueCardReadabilityFormatter.styledAttributedText(
        "We achieved **35%** latency reduction across production.",
        fontSize: 18,
        highlightMetrics: true,
        accentColor: .purple,
        spokenCorpus: corpus
    )

    var underlinedFragments: [String] = []
    for run in attr.runs where run.underlineStyle != nil {
        underlinedFragments.append(String(attr[run.range].characters))
    }
    let joined = underlinedFragments.joined(separator: " ")
    #expect(joined.contains("achieved"))
    #expect(joined.contains("35%"))
    #expect(joined.contains("latency"))
    #expect(!joined.contains("reduction"))
    #expect(!joined.contains("production"))
}

@Test func presentationFlowAnalyzerClassifiesStagesBuildsPhasesAndBridgeHints() {
    let markdown = """
    # 1. Opening & Agenda [1분]
    - Welcome everyone to our finance AI briefing.

    # 2. The Hallucination Problem [2분]
    - Legacy RAG pipelines suffer from citation gaps and compliance risks.

    # 3. Ontology Agent Architecture [4분]
    - Our **ontology graph** enforces schema validation across every ledger query.

    # 4. Q3 Benchmark Results [3분]
    - We achieved a 42% latency reduction and 99.4% citation accuracy in Q3.

    # 5. Live Demo Walkthrough [3분]
    - Let me switch to the live demo screen.

    # 6. Summary & Q&A [2분]
    - Here are the three takeaways before we open for questions.
    """
    let cards = PresentationNotesParser.parse(markdown)
    let flow = PresentationFlowAnalyzer.analyze(
        cards: cards,
        totalTargetMinutes: 15,
        activeCardIndex: 2,
        sectionElapsed: [cards[0].id: 55, cards[1].id: 110]
    )

    #expect(flow.nodes.count == 6)
    #expect(flow.nodes.map(\.stage) == [.opening, .problem, .solution, .evidence, .demo, .closing])
    #expect(flow.phases.count == 6)
    #expect(flow.nodes[2].state == .current)
    #expect(flow.nodes[3].keyMetrics.contains("42%"))
    #expect(flow.nodes[0].transitionHint == "도입 → 문제·배경")
    #expect(flow.totalPlannedSeconds == 900)
}

@Test func presentationFlowAnalyzerTracksCoverageAndFlagsSkippedSlides() {
    let markdown = """
    # 1. Intro [1분]
    - Welcome to the ontology platform overview.

    # 2. Missed Compliance Slide [2분]
    - Zero-trust audit trails guarantee SOC2 compliance.

    # 3. Architecture [2분]
    - Now let's look at the core architecture.
    """
    let cards = PresentationNotesParser.parse(markdown)
    let corpus = CueCardSpeechTracker.prepareCorpus("Welcome to the ontology platform overview")
    var coverageByID: [String: CueCardCoverageSummary] = [:]
    for card in cards {
        coverageByID[card.id] = CueCardSpeechTracker.evaluate(
            card: card,
            corpus: corpus,
            autoMentioned: [:],
            manualOverrides: [:]
        )
    }

    let flow = PresentationFlowAnalyzer.analyze(
        cards: cards,
        totalTargetMinutes: 5,
        activeCardIndex: 2,
        sectionElapsed: [cards[0].id: 45],
        coverageByCardID: coverageByID
    )

    #expect(flow.nodes[0].state == .completed)
    #expect(flow.nodes[1].state == .skipped)
    #expect(flow.nodes[2].state == .current)
    #expect(flow.skippedCount == 1)
    #expect(flow.completedCount == 1)
}

@Test func cueCardLineByLineEditReplacesIndividualLineAndPreservesOtherLinesAndPreview() {
    let markdown = """
    # 1. Opening [1분]
    - First line stays untouched.
    - Second line needs sharper wording.
    - Third line stays untouched.
    > 슬라이드 화면: Ontology · Finance
    > 강조할 때 잠시 멈추기

    # 2. Next Slide [2분]
    - Second slide line.
    """

    let cards = PresentationNotesParser.parse(markdown)
    let editable = PresentationNotesParser.editableLines(for: cards[0])
    #expect(editable.count == 4)
    #expect(editable[0].kind == .script && editable[0].text == "First line stays untouched.")
    #expect(editable[3].kind == .stageNote && editable[3].text == "강조할 때 잠시 멈추기")

    // Single-line replacement by exact bodyLineIndex
    let replaced = PresentationNotesParser.replacingBodyLine(
        in: markdown,
        cardIndex: 0,
        bodyLineIndex: 1,
        with: "Second line is now crisp and executive-ready."
    )
    let reparsed = PresentationNotesParser.parse(replaced)
    #expect(reparsed.count == 2)
    #expect(reparsed[0].bodyLines[0].contains("First line stays untouched."))
    #expect(reparsed[0].bodyLines[1].contains("Second line is now crisp and executive-ready."))
    #expect(reparsed[0].bodyLines[2].contains("Third line stays untouched."))
    #expect(reparsed[0].subNotes.contains("슬라이드 화면: Ontology · Finance"))
    #expect(reparsed[0].subNotes.contains("강조할 때 잠시 멈추기"))
    #expect(reparsed[1].bodyLines == cards[1].bodyLines)
}

@Test func cueCardEditableLineTracksDirtyStateAndRevertCleanly() {
    var line = CueCardEditableLine(kind: .script, text: "Original spoken cue.")
    #expect(!line.isDirty)

    line.text = "Sharper spoken cue."
    #expect(line.isDirty)

    line.revert()
    #expect(!line.isDirty)
    #expect(line.text == "Original spoken cue.")

    line.kind = .stageNote
    #expect(line.isDirty)
    #expect(line.markdownLine == "> Original spoken cue.")
    line.markSaved()
    #expect(!line.isDirty)
}

@Test func cueCardPhraseSuggesterParsesJSONThinkingFencesAndPlainFallback() {
    let original = "We reduced latency by 35% in our pipeline."
    let prompt = CueCardPhraseSuggester.buildPrompt(
        line: original,
        slideTitle: "Q3 Performance",
        surroundingLines: ["Customer satisfaction rose significantly."],
        isKoreanLine: false
    )
    #expect(prompt.instructions.contains("English"))
    #expect(prompt.input.contains("Q3 Performance"))

    let fencedJSON = """
    <think>Let me craft 3 spoken options.</think>
    ```json
    {"suggestions":[
      {"style":"자연스럽게","phrase":"We cut pipeline latency by 35% across the board.","nuance":"자연스러운 구어체 표현"},
      {"style":"간결·임팩트","phrase":"Latency dropped 35% across our entire pipeline.","nuance":"수치를 앞세워 임팩트 강화"},
      {"style":"설득력·전문적","phrase":"Our architecture delivered a 35% reduction in end-to-end latency.","nuance":"성과 중심의 전문적 어조"}
    ]}
    ```
    """
    let parsed = CueCardPhraseSuggester.parseSuggestions(from: fencedJSON, originalLine: original)
    #expect(parsed.count == 3)
    #expect(parsed[0].styleLabel == "자연스럽게")
    #expect(parsed[1].phrase.contains("35%"))
    #expect(parsed[2].nuance == "성과 중심의 전문적 어조")

    // Fallback parsing when a compact local model emits numbered plain lines
    let plainFallback = """
    1. We brought latency down by 35% end-to-end.
    2. Our team achieved a 35% faster pipeline.
    """
    let fallbackParsed = CueCardPhraseSuggester.parseSuggestions(from: plainFallback, originalLine: original)
    #expect(fallbackParsed.count == 2)
    #expect(fallbackParsed[0].phrase == "We brought latency down by 35% end-to-end.")
}

@Test func cueCardSpeechTrackerEvaluatesAndPersistsCardUnitMentionedStatus() {
    let card = PresentationCueCard(
        id: "card-unit-1",
        index: 0,
        title: "핵심 성과",
        plannedMinutes: 2,
        bodyLines: [
            "- 파이프라인 응답 지연 시간을 35% 절감했습니다.",
            "- 엔터프라이즈 고객 온보딩 기간을 2주에서 하루로 단축했습니다.",
            "- 분기 고객 만족도가 역대 최고치를 기록했습니다."
        ],
        subNotes: []
    )

    // 1. Unmentioned when nothing spoken
    let emptySummary = CueCardSpeechTracker.evaluate(
        card: card,
        corpus: CueCardSpeechTracker.prepareCorpus(""),
        autoMentioned: [:],
        manualOverrides: [:]
    )
    #expect(emptySummary.cardStatus == .unmentioned)
    #expect(!emptySummary.isCardMentioned)
    #expect(emptySummary.cardProgressRatio == 0.0)

    // 2. Partial when only 1 of 3 points spoken
    let partialCorpus = CueCardSpeechTracker.prepareCorpus("파이프라인 응답 지연 시간을 35% 절감했습니다.")
    let partialSummary = CueCardSpeechTracker.evaluate(
        card: card,
        corpus: partialCorpus,
        autoMentioned: [:],
        manualOverrides: [:]
    )
    #expect(partialSummary.cardStatus == .partial)
    #expect(!partialSummary.isCardMentioned)
    #expect(partialSummary.cardProgressRatio > 0.0 && partialSummary.cardProgressRatio < 1.0)

    // 3. Card becomes mentioned once >= 65% of the card is spoken (2 of 3 points = 66.7%)
    let coveredCorpus = CueCardSpeechTracker.prepareCorpus("""
    파이프라인 응답 지연 시간을 35% 절감했습니다.
    엔터프라이즈 고객 온보딩 기간을 2주에서 하루로 단축했습니다.
    """)
    let coveredSummary = CueCardSpeechTracker.evaluate(
        card: card,
        corpus: coveredCorpus,
        autoMentioned: [:],
        manualOverrides: [:]
    )
    #expect(coveredSummary.cardStatus == .mentioned)
    #expect(coveredSummary.isCardMentioned)
    #expect(coveredSummary.cardProgressRatio == 1.0)

    let cardKey = CueCardSpeechTracker.cardCueKey(for: card)
    let detected = CueCardSpeechTracker.detectNewlyMentionedCueKeys(
        cards: [card],
        corpus: coveredCorpus,
        existingAutoMentioned: [:],
        manualOverrides: [:]
    )
    #expect(detected[cardKey] != nil)

    // 4. Manual card-level override (false forces unmentioned even if persisted/spoken; true forces mentioned even with empty speech)
    let forcedOff = CueCardSpeechTracker.evaluate(
        card: card,
        corpus: coveredCorpus,
        autoMentioned: [cardKey: Date()],
        manualOverrides: [cardKey: false]
    )
    #expect(forcedOff.cardStatus == .unmentioned)
    #expect(forcedOff.isCardManualOverride)

    let forcedOn = CueCardSpeechTracker.evaluate(
        card: card,
        corpus: CueCardSpeechTracker.prepareCorpus(""),
        autoMentioned: [:],
        manualOverrides: [cardKey: true]
    )
    #expect(forcedOn.cardStatus == .mentioned)
    #expect(forcedOn.isCardMentioned)
    #expect(forcedOn.isCardManualOverride)
}

@Test func cueCardUnitMentionedStatusHandlesBilingualSingleLanguageAndFlowMap() {
    let bilingualCard = PresentationCueCard(
        id: "card-bi-0",
        index: 0,
        title: "Overview",
        plannedMinutes: 2,
        bodyLines: [
            "- [English]",
            "- We reduced latency by 35% across the pipeline.",
            "- Enterprise onboarding dropped to one day.",
            "- [한국어]",
            "- 파이프라인 전체 지연 시간을 35% 단축했습니다.",
            "- 엔터프라이즈 온보딩을 하루로 줄였습니다."
        ],
        subNotes: []
    )
    let secondCard = PresentationCueCard(
        id: "card-bi-1",
        index: 1,
        title: "Compliance",
        plannedMinutes: 2,
        bodyLines: [
            "- Zero-trust audit trails guarantee SOC2 compliance."
        ],
        subNotes: []
    )

    // Speaking only the English section finishes the bilingual cue card as a whole.
    let englishOnlyCorpus = CueCardSpeechTracker.prepareCorpus(
        "We reduced latency by 35% across the pipeline. Enterprise onboarding dropped to one day."
    )
    let biSummary = CueCardSpeechTracker.evaluate(
        card: bilingualCard,
        corpus: englishOnlyCorpus,
        autoMentioned: [:],
        manualOverrides: [:]
    )
    #expect(biSummary.isCardMentioned)
    #expect(biSummary.cardStatus == .mentioned)

    let secondSummary = CueCardSpeechTracker.evaluate(
        card: secondCard,
        corpus: englishOnlyCorpus,
        autoMentioned: [:],
        manualOverrides: [:]
    )
    #expect(secondSummary.cardStatus == .unmentioned)

    let flow = PresentationFlowAnalyzer.analyze(
        cards: [bilingualCard, secondCard],
        totalTargetMinutes: 4,
        activeCardIndex: 1,
        sectionElapsed: [:],
        coverageByCardID: [
            bilingualCard.id: biSummary,
            secondCard.id: secondSummary
        ]
    )
    #expect(flow.mentionedCardCount == 1)
    #expect(flow.overallCoverageRatio == 0.5)
    #expect(flow.nodes[0].state == .completed)
    #expect(flow.nodes[0].isCardMentioned)
    #expect(flow.nodes[1].state == .current)
    #expect(!flow.nodes[1].isCardMentioned)
}

@Test @MainActor func presentationClockStoreAndRenderCacheAvoidRedundantWork() {
    let clock = PresentationClockStore()
    var session = PresentationSession()
    session.elapsedSeconds = 12
    session.sectionElapsed = ["card-0": 12]
    clock.sync(from: session, running: true)
    #expect(clock.elapsedSeconds == 12)
    #expect(clock.isRunning)

    clock.tick(activeCardID: "card-0")
    #expect(clock.elapsedSeconds == 13)
    #expect(clock.sectionElapsed["card-0"] == 13)

    clock.reset()
    #expect(clock.elapsedSeconds == 0)
    #expect(clock.sectionElapsed.isEmpty)

    let cache = PresentationRenderCache()
    let md = """
    # 1. Opening [1분]
    - Welcome to the architecture review.

    # 2. Results [2분]
    - We cut latency by 35% across the pipeline.
    """
    let cards1 = cache.cards(for: md)
    let cards2 = cache.cards(for: md)
    #expect(cards1 == cards2)
    #expect(cards1.count == 2)

    var convo = Conversation(title: "Test")
    convo.transcript = "Welcome to the architecture review."
    let cov1 = cache.coverageByCardID(
        markdown: md,
        conversation: convo,
        autoMentioned: [:],
        manualOverrides: [:],
        trackSpeech: true
    )
    let cov2 = cache.coverageByCardID(
        markdown: md,
        conversation: convo,
        autoMentioned: [:],
        manualOverrides: [:],
        trackSpeech: true
    )
    #expect(cov1 == cov2)
    #expect(cov1[cards1[0].id]?.isCardMentioned == true)
    #expect(cov1[cards1[1].id]?.isCardMentioned == false)

    let flow1 = cache.flowMap(
        markdown: md,
        targetMinutes: 3,
        activeIndex: 1,
        sectionElapsed: [:],
        coverageByCardID: cov1
    )
    let flow2 = cache.flowMap(
        markdown: md,
        targetMinutes: 3,
        activeIndex: 1,
        sectionElapsed: [:],
        coverageByCardID: cov2
    )
    #expect(flow1 == flow2)
    #expect(flow1.mentionedCardCount == 1)

    // Updating transcript invalidates coverage cache cleanly.
    convo.transcript += "\nWe cut latency by 35% across the pipeline."
    let cov3 = cache.coverageByCardID(
        markdown: md,
        conversation: convo,
        autoMentioned: [:],
        manualOverrides: [:],
        trackSpeech: true
    )
    #expect(cov3[cards1[1].id]?.isCardMentioned == true)
}

@MainActor @Test func focusedCueReaderSplitsSpokenSentencesAndPairsHints() {
    let blocks = [
        CueCardDisplayBlock(id: "ko", kind: .cuePoint(numberBadge: nil, leadLabel: nil, text: "시작합니다.", language: .korean), sourceLineIndex: 0),
        CueCardDisplayBlock(id: "en", kind: .cuePoint(numberBadge: nil, leadLabel: nil, text: "Welcome everyone. Let us begin.", language: .english), sourceLineIndex: 1)
    ]
    let lines = FocusedCueReader.sentences(blocks, filter: .english)
    #expect(lines.map(\.text) == ["Welcome everyone.", "Let us begin."])
    #expect(lines.allSatisfy { $0.hint == "시작합니다." && $0.blockID == "en" })
    #expect(FocusedCueReader.sentences([blocks[1]], filter: .all).first?.hint == nil)
}

@Test @MainActor func coverageFollowsSameLengthSpeechCorrections() {
    let cache = PresentationRenderCache()
    let phrase = "Welcome to the architecture review."
    let replacement = String(repeating: "x", count: phrase.count)
    let suffix = String(repeating: " filler", count: 12)
    var conversation = Conversation(title: "Speech revisions")
    func coverage() -> Bool {
        cache.coverageByCardID(markdown: "# Opening\n- " + phrase, conversation: conversation,
            autoMentioned: [:], manualOverrides: [:], trackSpeech: true).values.first?.isCardMentioned == true
    }
    conversation.transcript = phrase + suffix
    let matched = coverage()
    conversation.transcript = replacement + suffix
    let unmatched = coverage()
    #expect(matched)
    #expect(!unmatched)
    conversation.transcriptSpans = [TranscriptSpan(date: Date(), start: 0, text: phrase)]
    #expect(coverage() == matched)
    conversation.transcriptSpans?[0].text = replacement
    #expect(coverage() == unmatched)
    conversation.translations = [TranslationEntry(source: "안녕하세요", translated: phrase)]
    #expect(coverage() == matched)
    conversation.translations?[0].translated = replacement
    #expect(coverage() == unmatched)
}

@Test func previewDetectsSmallColorChanges() throws {
    func fingerprint(_ green: UInt8) throws -> UInt64 {
        var pixels = [UInt8](repeating: 255, count: 64 * 64 * 4)
        pixels[1] = green
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let image = try #require(CGImage(width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return try #require(PresentationSlidePreviewCapturer.quickFrameFingerprint(of: image))
    }
    let original = try fingerprint(255)
    #expect(try fingerprint(255) == original)
    #expect(try fingerprint(0) != original)
}
