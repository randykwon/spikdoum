import AppKit
import Testing
@testable import SpikDoum

@Test func slideCueMatchesAndRejectsAmbiguousLabels() {
    let region = SlideTextRegion(text: "Market Expansion", box: CGRect(x: 0.1, y: 0.7, width: 0.3, height: 0.1))
    let other = SlideTextRegion(text: "Revenue Growth", box: CGRect(x: 0.1, y: 0.4, width: 0.3, height: 0.1))
    let scripts = ["We will discuss market expansion.", "Revenue growth is accelerating.", "Welcome everyone."]
    let result = SlideTextRegion.match(scripts, regions: [other, region])
    #expect(result[0] == region)
    #expect(result[1] == other)
    #expect(result[2] == nil)
    #expect(SlideTextRegion.match(scripts, regions: [region, region]).isEmpty)
    #expect(SlideTextRegion.match(["25 examples"], regions: [.init(text: "25", box: .zero)]).isEmpty)
}

@Test func slideCueCoordinatesAndCollisions() {
    let frame = SlidePinLayout.screenFrame(CGRect(x: -1280, y: 100, width: 1280, height: 720), primaryHeight: 1080)
    #expect(frame.minY == 260)
    let point = CGPoint(x: 0.5, y: 0.5)
    let first = SlidePinLayout.pin(point, frame: frame, occupied: [])
    #expect(first.midX == -640 && first.midY == 620)
    let next = SlidePinLayout.pin(point, frame: frame, occupied: [first])
    #expect(!first.intersects(next))
    #expect(frame.contains(SlidePinLayout.pin(.zero, frame: frame, occupied: [])))
}

@MainActor
@Test func slideCueStablePinsAndPerRunChecks() throws {
    let card = try #require(PresentationNotesParser.parse("""
    # 발표
    Welcome again. Welcome again.
    [예상 질문 | Anticipated Questions]
    Why?
    """).first)
    let items = SlideCueItem.items(card: card, content: CueCardReadabilityFormatter.format(card), filter: .all)
    try #require(items.count == 2)
    #expect(items[0].id != items[1].id)
    var session = PresentationSession()
    session.slideCuePins = [items[0].id: CGPoint(x: 0.45, y: 0.6)]
    session.checkedSlideCues = [items[0].id]
    let saved = try JSONDecoder().decode(PresentationSession.self, from: JSONEncoder().encode(session))
    #expect(saved.slideCuePins == session.slideCuePins)
    #expect(saved.checkedSlideCues == session.checkedSlideCues)
    #expect(saved.clonedForNewRun().checkedSlideCues == nil)
    #expect(saved.clonedForNewRun().slideCuePins == saved.slideCuePins)
}

@MainActor
@Test func slideCueVisionReadsRenderedSlide() throws {
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1000, pixelsHigh: 600,
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 1000, height: 600).fill()
    ("Market Expansion" as NSString).draw(at: .init(x: 100, y: 420),
        withAttributes: [.font: NSFont.systemFont(ofSize: 52), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    let image = try #require(rep.cgImage)
    let regions = try SlideTextRegion.recognize(image)
    let match = try #require(SlideTextRegion.match(["We plan market expansion."], regions: regions)[0])
    #expect(match.box.midY > 0.5)
    #expect(match.box.minX < 0.2)
}

@Test func slideCueEdgeOrdering() {
    let frame = CGRect(x: -1280, y: 300, width: 1200, height: 700)
    let blocked = CGRect(x: -460, y: 550, width: 380, height: 450)
    for count in [0, 1, 2, 5, 10, 80] {
        let slots = SlidePinLayout.edgeSlots(count: count, frame: frame, occupied: [blocked])
        #expect(slots.count == count)
        #expect(slots.prefix(5).allSatisfy { $0.maxY == frame.maxY - 8 })
        for (i, rect) in slots.enumerated() {
            #expect(frame.contains(rect) && !rect.intersects(blocked))
            #expect(!slots.prefix(i).contains { $0.intersects(rect) })
            if i > 0 {
                let previous = slots[i-1]
                #expect(previous.midY > rect.midY || (previous.midY == rect.midY && previous.midX < rect.midX))
            }
        }
    }
}

@MainActor
@Test func slideCueAdvanceSkipsCompletedAndWraps() {
    let items = (1...4).map { SlideCueItem(id: String($0), text: "Line \($0)", hint: nil) }
    let positions = CueReadingPositions()
    let session = UUID()
    let direct = positions.binding(session: session, card: "card-0", filter: .english)
    let floating = positions.binding(session: session, card: "card-0", filter: .english)
    #expect(floating.wrappedValue == 0)
    direct.wrappedValue = SlideCueOverlay.nextUnchecked(after: 0, items: items, checked: ["1"]) ?? 0
    #expect(floating.wrappedValue == 1)
    #expect(SlideCueOverlay.nextUnchecked(after: 0, items: items, checked: ["1","2"]) == 2)
    #expect(SlideCueOverlay.nextUnchecked(after: 3, items: items, checked: ["1","3","4"]) == 1)
    #expect(SlideCueOverlay.nextUnchecked(after: 3, items: items, checked: ["1","2","3","4"]) == nil)
}

@Test func slideCueTopLeftAndRememberedLocations() throws {
    let frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
    let blocker = CGRect(x: 950, y: 300, width: 330, height: 420)
    let slots = SlidePinLayout.edgeSlots(count: 6, frame: frame, occupied: [blocker])
    try #require(slots.count == 6)
    #expect(slots[0].minX == 8 && slots[0].maxY == 712)
    #expect(slots[5].minX == 178 && slots[5].maxY == 712)
    let shifted = SlidePinLayout.edgeSlots(count: 5, frame: frame, occupied: [slots[0]])
    #expect(shifted == Array(slots.dropFirst()))

    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let path = "/tmp/example.pptx"
    let pins = ["cue": CGPoint(x: 0.6, y: 0.3)]
    SlideCuePinStore(path: path, defaults: defaults).save(pins)
    let reopened = SlideCuePinStore(path: path, defaults: defaults)
    #expect(reopened.restore(sessionPins: nil) == pins)
    #expect(SlideCuePinStore(path: "/tmp/other.pptx", defaults: defaults).restore(sessionPins: nil).isEmpty)
    reopened.save([:])
    #expect(reopened.restore(sessionPins: pins).isEmpty)
    #expect(SlideCuePinStore(path: nil, defaults: defaults).restore(sessionPins: pins) == pins)
}

@MainActor
@Test func slideCueFiveBadgeGroups() {
    #expect(SlideCueOverlay.badgeRange(current: 0, count: 0).isEmpty)
    #expect(SlideCueOverlay.badgeRange(current: 2, count: 3) == 0..<3)
    #expect(SlideCueOverlay.badgeRange(current: 4, count: 12) == 0..<5)
    #expect(SlideCueOverlay.badgeRange(current: 5, count: 12) == 5..<10)
    #expect(SlideCueOverlay.badgeRange(current: 9, count: 10) == 5..<10)
    #expect(SlideCueOverlay.badgeRange(current: 10, count: 12) == 10..<12)
    for index in 0..<80 {
        let group = SlideCueOverlay.badgeRange(current: index, count: 80)
        #expect(group.count == 5 && group.contains(index))
    }
}

@MainActor
@Test func slideCueAutoTipAndDrag() {
    let items = (1...3).map { SlideCueItem(id: String($0), text: "Line \($0)", hint: nil) }
    #expect(SlideCueOverlay.tipIndex(current: 0, preview: nil, items: items, checked: []) == 0)
    #expect(SlideCueOverlay.tipIndex(current: 1, preview: 0, items: items, checked: ["1"]) == 0)
    #expect(SlideCueOverlay.tipIndex(current: 1, preview: nil, items: items, checked: ["1"]) == 1)
    #expect(SlideCueOverlay.tipIndex(current: 2, preview: nil, items: items, checked: ["1","2","3"]) == nil)
    let frame = CGRect(x: -1200, y: 120, width: 1200, height: 800)
    let point = SlidePinLayout.normalizedCenter(CGPoint(x: -300, y: 320), in: frame)
    #expect(point == CGPoint(x: 0.75, y: 0.25))
    let restored = SlidePinLayout.pin(point, frame: CGRect(x: 0, y: 0, width: 800, height: 600), occupied: [])
    #expect(restored.midX == 600 && restored.midY == 150)
    let corner = SlidePinLayout.normalizedCenter(CGPoint(x: 300, y: -50), in: frame)
    #expect(frame.contains(SlidePinLayout.pin(corner, frame: frame, occupied: [])))
}

@MainActor
@Test func slideCueBackwardReviewKeepsChecks() {
    let items = (1...12).map { SlideCueItem(id: String($0), text: "Line \($0)", hint: nil) }
    let done: Set<String> = ["1", "2", "3", "4", "5"]
    let store = CueReadingPositions()
    let session = UUID()
    let floating = store.binding(session: session, card: "card-1", filter: .english)
    func restored() -> Int {
        SlideCueOverlay.startIndex(saved: store.savedPosition(session: session, card: "card-1", filter: .english),
                                   items: items, checked: done)
    }
    #expect(restored() == 5)
    floating.wrappedValue = 4
    #expect(restored() == 4)
    #expect(SlideCueOverlay.badgeRange(current: restored(), count: items.count) == 0..<5)
    #expect(SlideCueOverlay.tipIndex(current: restored(), preview: nil, items: items, checked: done, reviewing: true) == 4)
    floating.wrappedValue = 0
    #expect(restored() == 0)
    floating.wrappedValue = 11
    #expect(SlideCueOverlay.badgeRange(current: restored(), count: items.count) == 10..<12)
    #expect(SlideCueOverlay.startIndex(saved: 15, items: items, checked: done) == 5)
}

@MainActor
@Test func slideCuePageResetIsScoped() {
    let positions = CueReadingPositions()
    let id = UUID()
    let first = positions.binding(session: id, card: "card-1", filter: .english)
    let other = positions.binding(session: id, card: "card-10", filter: .english)
    first.wrappedValue = 7
    other.wrappedValue = 3
    positions.reset(session: id, card: "card-1")
    #expect(first.wrappedValue == 0)
    #expect(other.wrappedValue == 3)
    let checks = SlideCueOverlay.remainingChecks(["card-1-a-0","card-1-b-1","card-10-a-0"], afterResetting: "card-1")
    #expect(checks == ["card-10-a-0"])
}

@MainActor
@Test func slideCueFloatingNextImmediatelyUpdatesController() {
    let positions = CueReadingPositions()
    let direct = SlideCueOverlay()
    let session = UUID()
    let items = (1...12).map { SlideCueItem(id: String($0), text: "Line \($0)", hint: nil) }
    let floating = positions.binding(session: session, card: "card-0", filter: .english)
    direct.connect(items: items, positions: positions, session: session, card: "card-0", filter: .english)
    for number in 2...12 {
        floating.wrappedValue += 1
        #expect(direct.current + 1 == number)
    }
    floating.wrappedValue = 4
    #expect(direct.current == 4)
    direct.select(7)
    #expect(floating.wrappedValue == 7)
    direct.connect(items: items, positions: positions, session: session, card: "card-1", filter: .english)
    floating.wrappedValue += 1
    #expect(direct.current == 0)
    let next = positions.binding(session: session, card: "card-1", filter: .english)
    next.wrappedValue += 1
    #expect(direct.current == 1)
    direct.close()
    next.wrappedValue += 1
    #expect(direct.current == 1)
}

@Test func slideCueTransparencyValues() {
    #expect(SlideCueAppearance.opacity(SlideCueAppearance.badgeDefault) == 0.65)
    #expect(SlideCueAppearance.opacity(SlideCueAppearance.boxDefault) == 0.42)
    #expect(SlideCueAppearance.opacity(0) == 1)
    #expect(SlideCueAppearance.opacity(100) == 0)
    #expect(SlideCueAppearance.opacity(73) == 0.27)
}

@MainActor
@Test func directVerticalArrowsNavigateAndSpaceChecksCurrentNumber() {
    let keys = OverlayKeySet.direct
    #expect(keys.signature != OverlayKeySet.arrows.signature)
    #expect(keys.direction(code: 49, flags: []) == .check)
    #expect(keys.direction(code: 49, flags: [.shift, .capsLock]) == .shiftSpace)
    #expect(keys.direction(code: 49, flags: [.command]) == nil)
    #expect(keys.direction(code: 49, flags: [.option, .shift]) == nil)
    #expect(keys.direction(code: 123, flags: []) == nil)
    #expect(keys.direction(code: 124, flags: [.function, .numericPad]) == nil)
    #expect(keys.direction(code: 126, flags: [.function, .numericPad]) == .up)
    #expect(keys.direction(code: 125, flags: [.function, .numericPad]) == .down)
    #expect(keys.direction(code: 125, flags: [.command]) == nil)
    for code: UInt16 in [123, 124, 125, 126] {
        #expect(OverlayKeySet.arrows.direction(code: code, flags: [], directActive: true) == nil)
    }
    #expect(OverlayKeySet.arrows.direction(code: 126, flags: []) == .up)
    #expect(OverlayKeySet.arrows.direction(code: 125, flags: []) == .down)
    #expect(OverlayKeySet.arrows.direction(code: 124, flags: []) == .right)
    #expect(OverlayKeySet.arrows.direction(code: 49, flags: []) == nil)
    let positions = CueReadingPositions()
    let session = UUID()
    let direct = SlideCueOverlay()
    let floating = positions.binding(session: session, card: "card", filter: .all)
    let items = (1...6).map { SlideCueItem(id: String($0), text: String($0), hint: nil) }
    direct.connect(items: items, positions: positions, session: session, card: "card", filter: .all)
    direct.handleShortcut(.up)
    #expect(direct.current == 0)
    for index in 1...5 {
        direct.handleShortcut(.down)
        #expect(direct.current == index)
        #expect(floating.wrappedValue == index)
    }
    direct.handleShortcut(.down)
    #expect(direct.current == 5)
    direct.handleShortcut(.up)
    #expect(direct.current == 4)
    #expect(floating.wrappedValue == 4)
    #expect(direct.checked.isEmpty)
    direct.handleShortcut(.check)
    #expect(direct.checked == ["5"])
    #expect(floating.wrappedValue == 5)
    direct.handleShortcut(.up)
    #expect(direct.checked == ["5"])
    direct.handleShortcut(.check)
    #expect(direct.checked.isEmpty)
    #expect(direct.current == 4)
    direct.close()
}

@Test func automaticSlidePinPrefersWhitespaceBelowMatchedText() throws {
    let frame = CGRect(x: -1200, y: 200, width: 1000, height: 600)
    let target = SlidePinLayout.textRect(CGRect(x: 0.2, y: 0.5, width: 0.4, height: 0.1), in: frame)
    #expect(target.minY == 500)
    let first = try #require(SlidePinLayout.automaticPin(below: target, frame: frame, occupied: [target]))
    #expect(first.midX == -800)
    #expect(first.maxY == target.minY - 6)
    let caption = first.insetBy(dx: -30, dy: 0)
    let second = try #require(SlidePinLayout.automaticPin(below: target, frame: frame, occupied: [target, caption]))
    #expect(second.maxY == first.maxY)
    #expect(!second.intersects(caption))
    let third = try #require(SlidePinLayout.automaticPin(below: target, frame: frame, occupied: [caption, second]))
    #expect(!third.intersects(second) && !third.intersects(caption))
    #expect(frame.contains(third))
}

@Test func automaticSlidePinAvoidsDenseTextAndBottomEdge() throws {
    let frame = CGRect(x: 0, y: 0, width: 640, height: 360)
    let target = CGRect(x: 50, y: 50, width: 540, height: 30)
    let nextLine = CGRect(x: 0, y: 10, width: 640, height: 32)
    let side = try #require(SlidePinLayout.automaticPin(below: target, frame: frame, occupied: [nextLine]))
    #expect(!side.intersects(target) && !side.intersects(nextLine))
    let bottom = CGRect(x: 0, y: 0, width: 640, height: 28)
    let above = try #require(SlidePinLayout.automaticPin(below: bottom, frame: frame, occupied: []))
    #expect(above.minY > bottom.maxY && frame.contains(above))
    #expect(SlidePinLayout.automaticPin(below: bottom, frame: frame, occupied: [frame]) == nil)
}

@MainActor
@Test func slideCueResetAllClearsOnlyThisPresentationAndSyncsOnce() {
    let positions = CueReadingPositions()
    let session = UUID()
    let other = positions.binding(session: UUID(), card: "card-1", filter: .english)
    other.wrappedValue = 4
    let direct = SlideCueOverlay()
    let items = (1...9).map { SlideCueItem(id: String($0), text: String($0), hint: nil) }
    direct.connect(items: items, positions: positions, session: session, card: "card-1", filter: .english)
    let floating = positions.binding(session: session, card: "card-1", filter: .english)
    floating.wrappedValue = 6
    for filter in CueCardLanguageFilter.allCases {
        positions.binding(session: session, card: "card-2", filter: filter).wrappedValue = 3
    }
    #expect(direct.current == 6)
    var notifications = 0
    let subscription = positions.onPositionChange { notifications += 1 }
    positions.resetAll(session: session)
    #expect(floating.wrappedValue == 0)
    #expect(direct.current == 0)
    #expect(other.wrappedValue == 4)
    for filter in CueCardLanguageFilter.allCases {
        #expect(positions.savedPosition(session: session, card: "card-2", filter: filter) == nil)
    }
    #expect(notifications == 1)
    subscription.cancel()
    direct.close()
}

@Test func directPresentationPageDestinations() {
    #expect(SlidePageMove.first.destination(from: 8, count: 9) == 0)
    #expect(SlidePageMove.next.destination(from: 0, count: 9) == 1)
    #expect(SlidePageMove.previous.destination(from: 1, count: 9) == 0)
    #expect(SlidePageMove.middle.destination(from: 0, count: 9) == 4)
    #expect(SlidePageMove.middle.destination(from: 0, count: 10) == 4)
    #expect(SlidePageMove.last.destination(from: 1, count: 9) == 8)
    #expect(SlidePageMove.previous.destination(from: 0, count: 9) == nil)
    #expect(SlidePageMove.next.destination(from: 8, count: 9) == nil)
    #expect(SlidePageMove.middle.destination(from: 0, count: 1) == nil)
    #expect(SlidePageMove.next.destination(from: 0, count: 0) == nil)
}

@MainActor
@Test func lastCheckedBadgeOffersNextPageOnlyWhenAvailable() {
    let direct = SlideCueOverlay()
    let positions = CueReadingPositions()
    let items = (1...6).map { SlideCueItem(id: String($0), text: String($0), hint: nil) }
    direct.connect(items: items, positions: positions, session: UUID(), card: "card", filter: .all)
    for i in 0..<5 { direct.check(i) }
    #expect(direct.nextPageAnchor(page: 0, count: 2) == nil)
    direct.handleShortcut(.check)
    #expect(direct.nextPageAnchor(page: 0, count: 2) == 5)
    #expect(direct.nextPageAnchor(page: 1, count: 2) == nil)
    direct.check(5)
    #expect(direct.nextPageAnchor(page: 0, count: 2) == nil)
    direct.close()
}

@Test func nextPageButtonFitsBesideBadgeAndAvoidsText() throws {
    let frame = CGRect(x: -960, y: 100, width: 960, height: 540)
    let badge = CGRect(x: -400, y: 200, width: 28, height: 28)
    let right = try #require(SlidePinLayout.nextPageButton(beside: badge, frame: frame, occupied: [badge], text: []))
    #expect(right.minX > badge.maxX)
    let left = try #require(SlidePinLayout.nextPageButton(beside: badge, frame: frame, occupied: [badge], text: [right]))
    #expect(left.maxX < badge.minX)
    let corner = CGRect(x: -28, y: 100, width: 28, height: 28)
    let result = try #require(SlidePinLayout.nextPageButton(beside: corner, frame: frame, occupied: [corner], text: []))
    #expect(frame.contains(result) && !result.intersects(corner))
}

@MainActor
@Test func directBadgeKoreanTextFollowsScriptWithoutRepeatingMissingTranslations() throws {
    let cards = PresentationNotesParser.parse("""
    # 소개
    Welcome everyone. Let us begin.
    환영합니다. 시작하겠습니다.
    Here is the plan.
    계획을 설명하겠습니다. 첫 번째 목표입니다.
    # 별도 대본
    [English Script]
    Welcome everyone. Let us begin.
    [한국어 대본]
    환영합니다.
    [예상 질문 | Anticipated Questions]
    얼마인가요?
    # English only
    Thank you.
    """)
    try #require(cards.count == 3)
    func cues(_ card: PresentationCueCard) -> [SlideCueItem] {
        SlideCueItem.items(card: card, content: CueCardReadabilityFormatter.format(card), filter: .english)
    }
    #expect(cues(cards[0]).map(\.koreanText) == ["환영합니다.", "시작하겠습니다.", "계획을 설명하겠습니다. 첫 번째 목표입니다."])
    #expect(cues(cards[1]).map(\.koreanText) == ["환영합니다.", nil])
    #expect(cues(cards[2]).map(\.koreanText) == [nil])
}

@MainActor
@Test func slideCueTipReusesHostAndResizesForBilingualText() {
    _ = NSApplication.shared
    let short = SlideCueTip(index: 0, item: SlideCueItem(id: "1", text: "Welcome.", hint: nil), width: 430)
    let long = SlideCueTip(index: 1, item: SlideCueItem(id: "2", text: String(repeating: "A longer sentence. ", count: 10),
        hint: nil, koreanText: "발표를 시작하겠습니다."), width: 430)
    let host = short.host(reusing: nil)
    let initial = host.fittingSize
    let updated = long.host(reusing: host)
    #expect(updated === host)
    #expect(updated.rootView.index == 1)
    #expect(updated.fittingSize.height > initial.height)
    #expect(short.host(reusing: updated).fittingSize == initial)
}
