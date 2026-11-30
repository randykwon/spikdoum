import Foundation
import Testing
@testable import SpikDoum

@Test func editableLinesExtractScriptAndStageNotesWhileHidingSlidePreview() {
    let markdown = """
    # 오프닝 & 배경 [2분]
    - 첫 번째 발표 문장입니다.
    - 두 번째 핵심 포인트입니다.
    > 첫 문장은 천천히 강조하기
    > 슬라이드 화면: Background • Goals • Timeline

    # 다음 슬라이드 [3분]
    - Next slide content.
    """
    let cards = PresentationNotesParser.parse(markdown)
    #expect(cards.count == 2)

    let lines = PresentationNotesParser.editableLines(for: cards[0])
    #expect(lines.count == 3)
    #expect(lines[0].kind == .script)
    #expect(lines[0].text == "첫 번째 발표 문장입니다.")
    #expect(lines[1].kind == .script)
    #expect(lines[1].text == "두 번째 핵심 포인트입니다.")
    #expect(lines[2].kind == .stageNote)
    #expect(lines[2].text == "첫 문장은 천천히 강조하기")
    #expect(!lines.contains(where: { $0.text.contains("슬라이드 화면:") }))
}

@Test func committedLinesSnapshotAppliesSingleLineWithoutCommittingOtherDrafts() {
    var line1 = CueCardEditableLine(kind: .script, text: "Original 1")
    var line2 = CueCardEditableLine(kind: .script, text: "Original 2")
    var newLine = CueCardEditableLine(kind: .script, text: "", savedKind: .script, savedText: "", isNewLine: true)

    // User edits all three lines, then applies ONLY line1
    line1.text = "Edited 1"
    line2.text = "Unsaved Draft 2"
    newLine.text = "Unsaved New Line"

    let snapshot = PresentationNotesParser.committedLinesSnapshot(
        from: [line1, line2, newLine],
        applyingLineID: line1.id
    )
    #expect(snapshot.count == 2)
    #expect(snapshot[0].text == "Edited 1")
    #expect(snapshot[1].text == "Original 2")

    // Reverting a new unsaved line clears its text cleanly without injecting any sentinel string
    newLine.revert()
    #expect(newLine.text.isEmpty)
    #expect(!newLine.isDirty)
}

@Test func replacingSingleBodyLinePreservesOtherLinesStageNotesAndSlidePreview() {
    let markdown = """
    # 핵심 성과 [5분]
    - We achieved a 35% reduction in latency across the pipeline.
    - Customer satisfaction improved significantly in Q3.
    > 수치 강조할 때 잠깐 멈추기
    > 슬라이드 화면: Latency -35% / CSAT Q3

    # 마무리 [2분]
    - Thank you for listening.
    """

    let updated = PresentationNotesParser.replacingBodyLine(
        in: markdown,
        cardIndex: 0,
        bodyLineIndex: 0,
        with: "We cut end-to-end pipeline latency by 35%."
    )

    let cards = PresentationNotesParser.parse(updated)
    #expect(cards.count == 2)
    #expect(cards[0].title == "핵심 성과")
    #expect(cards[0].plannedMinutes == 5)
    #expect(cards[0].bodyLines == [
        "- We cut end-to-end pipeline latency by 35%.",
        "- Customer satisfaction improved significantly in Q3."
    ])
    #expect(cards[0].subNotes == [
        "수치 강조할 때 잠깐 멈추기",
        "슬라이드 화면: Latency -35% / CSAT Q3"
    ])
    #expect(cards[1].bodyLines == ["- Thank you for listening."])
}

@Test func cueCardFormatterPreservesExactSourceLineIndexForCuePoints() {
    let markdown = """
    # 데모 [3분]
    - 예상 배분 시간: 3:00
    - [English Script]
    - 1. 핵심: Let me walk you through the live demo.
    - Notice how updates appear immediately.
    """
    let card = PresentationNotesParser.parse(markdown)[0]
    let formatted = CueCardReadabilityFormatter.format(card)
    let cuePoints = formatted.blocks.filter(\.isCuePoint)

    #expect(cuePoints.count == 2)
    #expect(cuePoints[0].sourceLineIndex == 2)
    #expect(cuePoints[1].sourceLineIndex == 3)
}

@Test func cueCardPhraseSuggesterParsesJSONThinkingBlocksAndFallbacks() {
    let original = "We achieved a 35% reduction in latency across the pipeline."

    let rawWithThinkAndFence = """
    <think>Let me craft 3 spoken presentation options keeping 35%.</think>
    ```json
    {
      "suggestions": [
        {"style": "자연스럽게", "phrase": "We managed to cut pipeline latency by 35%.", "nuance": "구어체로 자연스럽게 전달"},
        {"style": "간결·임팩트", "phrase": "Pipeline latency dropped by 35%.", "nuance": "짧고 임팩트 있게 강조"},
        {"style": "설득력·전문적", "phrase": "Our optimization delivered a 35% drop in end-to-end latency.", "nuance": "성과 중심의 신뢰감 있는 톤"},
        {"style": "중복", "phrase": "We achieved a 35% reduction in latency across the pipeline.", "nuance": "원문과 동일해 제외되어야 함"}
      ]
    }
    ```
    """

    let parsed = CueCardPhraseSuggester.parseSuggestions(from: rawWithThinkAndFence, originalLine: original)
    #expect(parsed.count == 3)
    #expect(parsed[0].styleLabel == "자연스럽게")
    #expect(parsed[0].phrase == "We managed to cut pipeline latency by 35%.")
    #expect(parsed[1].styleLabel == "간결·임팩트")
    #expect(parsed[2].styleLabel == "설득력·전문적")

    let plainFallback = """
    1. 전체 파이프라인 지연을 35% 줄였습니다.
    2. 파이프라인 응답 속도가 35% 빨라졌습니다.
    3. 최적화 덕분에 지연을 35% 단축했습니다.
    """
    let fallbackParsed = CueCardPhraseSuggester.parseSuggestions(from: plainFallback, originalLine: "지연이 35% 감소했습니다.")
    #expect(fallbackParsed.count == 3)
    #expect(fallbackParsed[0].phrase == "전체 파이프라인 지연을 35% 줄였습니다.")
}

@Test func cueCardPhraseSuggesterApplyingSuggestionPreservesNumberAndLeadWithoutDuplication() {
    let applied1 = CueCardPhraseSuggester.applyingSuggestion(
        "파이프라인 지연을 35% 단축했습니다.",
        numberBadge: "1",
        leadLabel: "핵심"
    )
    #expect(applied1 == "1. 핵심: 파이프라인 지연을 35% 단축했습니다.")

    let applied2 = CueCardPhraseSuggester.applyingSuggestion(
        "핵심: 파이프라인 지연을 35% 단축했습니다.",
        numberBadge: "1",
        leadLabel: "핵심"
    )
    #expect(applied2 == "1. 핵심: 파이프라인 지연을 35% 단축했습니다.")

    let applied3 = CueCardPhraseSuggester.applyingSuggestion(
        "1. 핵심: 파이프라인 지연을 35% 단축했습니다.",
        numberBadge: "1",
        leadLabel: "핵심"
    )
    #expect(applied3 == "1. 핵심: 파이프라인 지연을 35% 단축했습니다.")

    let appliedPlain = CueCardPhraseSuggester.applyingSuggestion(
        "We cut latency by 35%.",
        numberBadge: nil,
        leadLabel: nil
    )
    #expect(appliedPlain == "We cut latency by 35%.")
}

@Test func slideWindowSelectorPrioritizesSlideShowOverPresenterViewAndRespectsManualPin() {
    let presenterView = ShareableWindowInfo(
        id: 101,
        appName: "Microsoft PowerPoint",
        bundleID: "com.microsoft.Powerpoint",
        title: "발표자 도구 - Q3_Review.pptx",
        width: 1440,
        height: 900
    )
    let editWindow = ShareableWindowInfo(
        id: 102,
        appName: "Microsoft PowerPoint",
        bundleID: "com.microsoft.Powerpoint",
        title: "Q3_Review.pptx",
        width: 1440,
        height: 900
    )
    let slideShowWindow = ShareableWindowInfo(
        id: 103,
        appName: "Microsoft PowerPoint",
        bundleID: "com.microsoft.Powerpoint",
        title: "PowerPoint 슬라이드 쇼 - [Q3_Review.pptx]",
        width: 1280,
        height: 720
    )
    let googleSlides = ShareableWindowInfo(
        id: 104,
        appName: "Google Chrome",
        bundleID: "com.google.Chrome",
        title: "Q3 Review - Google Slides",
        width: 1440,
        height: 900
    )
    let randomBrowser = ShareableWindowInfo(
        id: 105,
        appName: "Google Chrome",
        bundleID: "com.google.Chrome",
        title: "Inbox - Gmail",
        width: 1440,
        height: 900
    )

    // Slide show window wins over Presenter View and Edit Window
    let chosen = PresentationSlideWindowSelector.preferredWindow(
        from: [randomBrowser, presenterView, editWindow, slideShowWindow, googleSlides],
        connectedApp: "PowerPoint",
        presentationName: "Q3_Review.pptx",
        linkedDeckName: "Q3_Review.pptx",
        manualWindowID: nil
    )
    #expect(chosen?.id == 103)

    // Manual pin overrides auto selection
    let manual = PresentationSlideWindowSelector.preferredWindow(
        from: [randomBrowser, presenterView, editWindow, slideShowWindow, googleSlides],
        connectedApp: "PowerPoint",
        presentationName: "Q3_Review.pptx",
        linkedDeckName: "Q3_Review.pptx",
        manualWindowID: 104
    )
    #expect(manual?.id == 104)

    // Without PowerPoint, Google Slides wins over generic browser tabs
    let webOnly = PresentationSlideWindowSelector.preferredWindow(
        from: [randomBrowser, googleSlides],
        connectedApp: nil,
        presentationName: nil,
        linkedDeckName: nil,
        manualWindowID: nil
    )
    #expect(webOnly?.id == 104)
}

@Test func slidePreviewPanelDefaultsToRightmostColumnAndMigratesCleanly() throws {
    let dock = DockColumnLayout(columns: PresentationPanelKind.defaultColumns)
    #expect(dock.columns.last == [.slidePreview])

    // Hidden before presentation starts -> right column omitted
    let beforeStart = dock.visibleColumns(including: [.flowMap, .cueCards, .liveSTT, .tools])
    #expect(beforeStart == [[.flowMap], [.cueCards], [.liveSTT, .tools]])

    // Visible once presentation starts -> appears on the right
    let afterStart = dock.visibleColumns(including: Set(PresentationPanelKind.allCases))
    #expect(afterStart.last == [.slidePreview])

    // Legacy saved dock without slidePreview appends it to the rightmost column on load
    let normalized = DockColumnLayout.normalized(
        [[.flowMap], [.cueCards], [.liveSTT, .tools]],
        allPanels: PresentationPanelKind.allCases,
        defaultColumns: PresentationPanelKind.defaultColumns
    )
    #expect(normalized.columns.last == [.slidePreview])
}

