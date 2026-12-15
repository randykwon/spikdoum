import AppKit
import Testing
@testable import SpikDoum

@MainActor
@Test func pptOverlayPanelConfiguration() {
    _ = NSApplication.shared
    let panel = PPTCueOverlay.makePanel()
    defer { panel.close() }
    #expect(panel.styleMask.contains([.resizable, .nonactivatingPanel]))
    #expect(!panel.hidesOnDeactivate)
    #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]))
    #expect(panel.level.rawValue > NSWindow.Level.normal.rawValue)
    #expect(panel.sharingType == .none)
}

@MainActor
@Test func pptOverlaySharesSentencePosition() {
    let positions = CueReadingPositions()
    let id = UUID()
    let main = positions.binding(session: id, card: "card-1", filter: .korean)
    let overlay = positions.binding(session: id, card: "card-1", filter: .korean)
    main.wrappedValue = 3
    #expect(overlay.wrappedValue == 3)
    overlay.wrappedValue = 4
    #expect(main.wrappedValue == 4)
    #expect(positions.binding(session: id, card: "card-2", filter: .korean).wrappedValue == 0)
    #expect(positions.binding(session: id, card: "card-1", filter: .english).wrappedValue == 0)
    #expect(positions.binding(session: UUID(), card: "card-1", filter: .korean).wrappedValue == 0)
}

@MainActor
@Test func pptOverlayContextRange() {
    #expect(FocusedCueReader.contextRange(position: 0, count: 0) == 0..<0)
    #expect(FocusedCueReader.contextRange(position: 0, count: 12) == 0..<6)
    #expect(FocusedCueReader.contextRange(position: 5, count: 12) == 2..<11)
    #expect(FocusedCueReader.contextRange(position: 11, count: 12) == 8..<12)
    #expect(FocusedCueReader.contextRange(position: 1, count: 3) == 0..<3)
}

@MainActor
@Test func pptOverlayKoreanColumn() throws {
    let cards = PresentationNotesParser.parse("""
    # 소개
    Welcome to the event.
    행사에 오신 것을 환영합니다.
    Let us start.
    시작하겠습니다.
    # 구분
    [English Script]
    Welcome to the event.
    [한국어 대본]
    오늘은 발표를 시작합니다.
    [예상 질문 | Anticipated Questions]
    얼마인가요?
    """)
    let first = CueCardReadabilityFormatter.format(try #require(cards.first))
    let lines = FocusedCueReader.sentences(first.blocks, filter: .english)
    #expect(OverlayKoreanNotes(blocks: first.blocks, lines: lines).paired)
    #expect(lines.compactMap(\.hint) == ["행사에 오신 것을 환영합니다.", "시작하겠습니다."])
    let last = CueCardReadabilityFormatter.format(try #require(cards.last))
    let reference = OverlayKoreanNotes(blocks: last.blocks, lines: FocusedCueReader.sentences(last.blocks, filter: .english))
    #expect(!reference.paired)
    #expect(reference.sentences == ["오늘은 발표를 시작합니다."])
}

@MainActor
@Test func pptOverlayReferenceSearchPanel() {
    _ = NSApplication.shared
    let window = FloatingCueReferences.makePanel()
    defer { window.close() }
    #expect(window.canBecomeKey)
    #expect(!window.hidesOnDeactivate)
    #expect(window.styleMask.contains([.nonactivatingPanel, .resizable]))
    #expect(window.collectionBehavior.contains([.fullScreenAuxiliary, .canJoinAllSpaces]))
    #expect(window.sharingType == .none)
}

@Test func pptOverlayPointerSnapshots() {
    let on = PPTSlideSyncMonitor.parseSnapshot("PowerPoint|3|20|1|black:pointer-on|Deck.pptx")
    #expect(on?.pointerVisible == true)
    #expect(on?.screenMode == .black)
    #expect(on?.presentationName == "Deck.pptx")
    #expect(PPTSlideSyncMonitor.parseSnapshot("PowerPoint|3|20|1|normal:pointer-off|Deck.pptx")?.pointerVisible == false)
    #expect(PPTSlideSyncMonitor.parseSnapshot("PowerPoint|3|20|0|normal|Deck.pptx")?.pointerVisible == nil)
    let script = PPTSlideSyncMonitor.buildControlScript(for: .togglePointer)
    #expect(script.contains("set pointer type of ssv to slide show pointer always hidden"))
    #expect(script.contains("set pointer type of ssv to slide show pointer arrow"))
}

@MainActor
@Test func pptOverlayKoreanSentenceContext() throws {
    let card = try #require(PresentationNotesParser.parse("""
    # 테스트
    We are ready. Let us begin.
    준비됐습니다.
    Here is the plan.
    계획을 설명하겠습니다. 첫 번째 목표입니다.
    Thank you.
    감사합니다.
    """).first)
    let blocks = CueCardReadabilityFormatter.format(card).blocks
    let english = FocusedCueReader.sentences(blocks, filter: .english)
    let notes = OverlayKoreanNotes(blocks: blocks, lines: english)
    #expect(notes.paired)
    #expect(notes.sentences == ["준비됐습니다.", "계획을 설명하겠습니다.", "첫 번째 목표입니다.", "감사합니다."])
    #expect(notes.anchors == [0, 0, 1, 3])
    #expect(notes.anchor(for: 3) == 3)
}

@Test func pptOverlayArrowNavigation() {
    func move(_ code: UInt32, from index: Int = 2) -> (sentence: Int?, page: Int?) {
        OverlayShortcut(rawValue: code)!.destination(position: index, count: 5, page: index, pages: 5)
    }
    #expect(move(123).sentence == 1)
    #expect(move(124).sentence == 3)
    #expect(move(125).page == 3)
    #expect(move(126).page == 1)
    #expect(move(123).page == nil)
    #expect(move(125).sentence == nil)
    #expect(move(123, from: 0).sentence == nil)
    #expect(move(124, from: 4).sentence == nil)
    #expect(move(125, from: 4).page == nil)
    #expect(move(126, from: 0).page == nil)
}

@Test func directPointerRestoresOnlyOncePerShowAndPreservesManualOverride() {
    var state = SlidePointerRestore()
    func check(showing: Bool, busy: Bool, canConfirmEnd: Bool) -> Bool {
        state.shouldRestore(showing: showing, busy: busy, canConfirmEnd: canConfirmEnd)
    }
    #expect(!check(showing: false, busy: false, canConfirmEnd: false))
    #expect(!check(showing: true, busy: true, canConfirmEnd: false))
    #expect(check(showing: true, busy: false, canConfirmEnd: false))
    #expect(!check(showing: true, busy: false, canConfirmEnd: false))
    #expect(!check(showing: false, busy: false, canConfirmEnd: false))
    #expect(!check(showing: true, busy: false, canConfirmEnd: false))
    #expect(!check(showing: false, busy: false, canConfirmEnd: true))
    #expect(check(showing: true, busy: false, canConfirmEnd: false))

    let script = PPTSlideSyncMonitor.buildControlScript(for: .restorePointer)
    #expect(script.contains("pointerMode is slide show pointer always hidden or pointerMode is slide show pointer none"))
    #expect(script.contains("set pointer type of ssv to slide show pointer arrow"))
    #expect(!script.contains("set pointer type of ssv to slide show pointer always hidden"))
    #expect(!script.contains("go to slide"))
}
