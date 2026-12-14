import AppKit
import Combine
import SwiftUI
import ScreenCaptureKit

@MainActor
final class SlideCueOverlay: ObservableObject {
    @Published private(set) var visible = false
    @Published private(set) var items: [SlideCueItem] = []
    @Published private var recognition = SlideCueRecognition()
    var matches: [Int: SlideTextRegion] { recognition.matches }
    @Published private(set) var status = "PowerPoint 창을 찾는 중…"
    @Published private(set) var windows: [ShareableWindowInfo] = []
    @Published private(set) var activeID: CGWindowID?
    @Published private(set) var placing: Int?
    private var readingPosition: Binding<Int>?
    private var positionSubscription: AnyCancellable?
    private var sharedPosition: Int? { readingPosition?.wrappedValue }
    private var reviewing = false
    @Published private(set) var current = 0 {
        didSet {
            if items.indices.contains(current), sharedPosition != current { readingPosition?.wrappedValue = current }
        }
    }
    @Published private(set) var checked = Set<String>()
    @Published private(set) var pins: [String: CGPoint] = [:]
    @Published private(set) var manualScreen = false
    private weak var model: AppModel?
    private var control: NSPanel?
    private var badges: [Int: NSPanel] = [:]
    private var nextPagePanel: NSPanel?
    private var pageCount = 0
    private var tip: NSPanel?
    private var highlight: NSPanel?
    private var placement: NSPanel?
    private var displayedTip: Int?
    private var dragging: Int?
    private var restingPointer: CGPoint?
    private var badgeOpacity = SlideCueAppearance.opacity(SlideCueAppearance.badgeDefault)

    func applyBadgeTransparency(_ value: Int) {
        badgeOpacity = SlideCueAppearance.opacity(value)
        for panel in badges.values {
            guard let view = panel.contentView as? SlideBadgeView else { continue }
            view.tint = view.tint.withAlphaComponent(badgeOpacity)
            view.needsDisplay = true
        }
    }

    private let completedAlpha: CGFloat = 0.22
    private var lastControlFrame: CGRect = .zero
    private var frame = CGRect.zero
    private var pinnedWindow: CGWindowID?
    private var scan: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var tracking: Task<Void, Never>?
    private var hidden = false
    private var generation = UUID()
    private var currentPage = 0

    func toggle(_ model: AppModel, positions: CueReadingPositions) {
        if visible { close(); return }
        self.model = model
        visible = true
        let window = panel(size: NSSize(width: 365, height: 440), resizable: true)
        window.minSize = NSSize(width: 320, height: 250)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        let host = NSHostingView(rootView: SlideCueControls(controller: self, positions: positions, model: model, sync: model.pptSlideSync))
        host.sizingOptions = []
        window.contentView = host
        if !window.setFrameUsingName("SlideCueControlsV1") ||
            !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) {
            if let bounds = NSScreen.main?.visibleFrame {
                window.setFrameTopLeftPoint(CGPoint(x: bounds.maxX - window.frame.width - 16, y: bounds.maxY - 20))
            }
        }
        control = window
        window.orderFrontRegardless()
        tracking = Task { [weak self] in
            while !Task.isCancelled {
                self?.trackPointer()
                try? await Task.sleep(for: .milliseconds(90))
            }
        }
    }

    func close() {
        generation = UUID()
        watcher?.cancel()
        tracking?.cancel()
        scan?.cancel()
        clearMarkers()
        control?.saveFrame(usingName: "SlideCueControlsV1")
        control?.close()
        control = nil
        visible = false
        model = nil
        positionSubscription = nil
        readingPosition = nil
        items = []
        recognition = SlideCueRecognition()
        checked = []
        pins = [:]
        activeID = nil
        frame = .zero
        manualScreen = false
        hidden = false
        pinnedWindow = nil
        windows = []
    }

    private func panel(size: CGSize, resizable: Bool = false) -> NSPanel {
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                             styleMask: resizable ? [.borderless, .nonactivatingPanel, .resizable] : [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        PPTCueOverlay.configure(window)
        window.isMovableByWindowBackground = false
        window.hasShadow = resizable
        return window
    }

    func load(page: Int, pageCount: Int = 0, items: [SlideCueItem], positions: CueReadingPositions,
              card: String? = nil, filter: CueCardLanguageFilter = .all) {
        guard visible, let session = model?.activePresentation else { return }
        currentPage = page
        self.pageCount = pageCount
        pins = SlideCuePinStore(path: session.linkedDeckPath).restore(sessionPins: session.slideCuePins)
        checked = session.checkedSlideCues ?? []
        connect(items: items, positions: positions, session: model?.selectedID, card: card, filter: filter)
        if manualScreen { redraw() } else { reload() }
    }

    func connect(items: [SlideCueItem], positions: CueReadingPositions, session: UUID?,
                 card: String?, filter: CueCardLanguageFilter) {
        positionSubscription = nil
        readingPosition = nil
        self.items = items
        guard let card else { current = 0; return }
        readingPosition = positions.binding(session: session, card: card, filter: filter)
        let saved = positions.savedPosition(session: session, card: card, filter: filter)
        let initial = Self.startIndex(saved: saved, items: items, checked: checked)
        reviewing = items.indices.contains(initial) && checked.contains(items[initial].id) &&
            items.contains { !checked.contains($0.id) }
        current = initial
        positionSubscription = positions.onPositionChange { [weak self] in
            guard let self, let index = self.sharedPosition, index != self.current,
                  self.items.indices.contains(index) else { return }
            self.select(index)
        }
    }

    func autoSelect() {
        pinnedWindow = nil
        reload()
    }

    func reload(window: CGWindowID? = nil) {
        if let window { pinnedWindow = window }
        manualScreen = false
        resetTarget()
        status = "PowerPoint 창을 찾는 중…"
        let token = generation
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                    guard !Task.isCancelled, self?.generation == token else { return }
                    self?.updateWindows(content.windows)
                } catch {
                    guard !Task.isCancelled, self?.generation == token else { return }
                    self?.lostWindow("화면 기록 권한을 확인하거나 ‘수동 화면’을 선택하세요.")
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func resetTarget() {
        generation = UUID()
        watcher?.cancel()
        scan?.cancel()
        activeID = nil
        frame = .zero
        recognition = SlideCueRecognition()
        clearMarkers()
    }

    func useScreen(_ screen: NSScreen) {
        resetTarget()
        manualScreen = true
        frame = screen.frame
        status = "수동 배치 · 문장 옆의 위치 버튼을 누르세요."
        redraw()
    }

    private func lostWindow(_ message: String) {
        if activeID != nil {
            scan?.cancel()
            clearMarkers()
            activeID = nil
            recognition = SlideCueRecognition()
            frame = .zero
        }
        if status != message { status = message }
    }

    private func updateWindows(_ candidates: [SCWindow]) {
        let ppt = candidates.filter {
            $0.owningApplication?.bundleIdentifier == PPTProviderApp.powerPoint.bundleIdentifier &&
            $0.frame.width >= 320 && $0.frame.height >= 180 && $0.isOnScreen
        }
        let list = ppt.map { window in
            ShareableWindowInfo(id: window.windowID, appName: "PowerPoint",
                bundleID: PPTProviderApp.powerPoint.bundleIdentifier, title: window.title ?? "",
                width: Int(window.frame.width), height: Int(window.frame.height))
        }
        let sorted = PresentationSlideWindowSelector.sortedCandidates(from: list, connectedApp: "PowerPoint",
            presentationName: model?.pptSlideSync.presentationName, linkedDeckName: model?.activePresentation.linkedDeckName)
        if windows != sorted { windows = sorted }
        if let pinnedWindow, !list.contains(where: { $0.id == pinnedWindow }) { self.pinnedWindow = nil }
        guard let id = pinnedWindow ?? sorted.first?.id, let target = ppt.first(where: { $0.windowID == id }),
              let height = NSScreen.screens.first?.frame.height else {
            lostWindow("PPT 창 대기 중 · 수동 화면도 사용할 수 있습니다.")
            return
        }
        let nextFrame = SlidePinLayout.screenFrame(target.frame, primaryHeight: height)
        guard activeID != id || frame != nextFrame else { return }
        let needsScan = activeID != id || frame.size != nextFrame.size
        activeID = id
        frame = nextFrame
        if needsScan {
            recognition = SlideCueRecognition()
            recognize(target)
        }
        redraw()
    }

    private func recognize(_ window: SCWindow) {
        scan?.cancel()
        status = "슬라이드 문구 인식 중…"
        let scripts = items.map { [$0.text, $0.hint].compactMap { $0 }.joined(separator: " ") }
        let token = generation
        scan = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(400))
                let config = SCStreamConfiguration()
                let scale = min(2, 1920 / window.frame.width)
                config.width = Int(window.frame.width * scale)
                config.height = Int(window.frame.height * scale)
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
                try Task.checkCancellation()
                let result = try await SlideCueRecognizer.shared.match(scripts, image: image)
                guard !Task.isCancelled, let self, self.generation == token else { return }
                recognition = result
                status = "자동 연결 \(result.matches.count)/\(scripts.count) · 위치를 직접 조정할 수 있습니다."
                if placing == nil && dragging == nil { redraw() }
            } catch {
                guard !Task.isCancelled, self?.generation == token else { return }
                self?.status = "문구 인식 실패 · 위치 버튼으로 직접 지정하세요."
            }
        }
    }

    static func startIndex(saved: Int?, items: [SlideCueItem], checked: Set<String>) -> Int {
        if let saved, items.indices.contains(saved) { return saved }
        return items.firstIndex { !checked.contains($0.id) } ?? 0
    }

    func handleShortcut(_ direction: OverlayShortcut) {
        guard placing == nil, dragging == nil, items.indices.contains(current),
              model == nil || model?.activePresentation.activeCardIndex == currentPage else { return }
        switch direction {
        case .up, .shiftSpace: select(current - 1)
        case .down: select(current + 1)
        case .check: check(current)
        case .left, .right: break
        }
    }

    func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        let previousRange = visibleIndices
        reviewing = checked.contains(items[index].id)
        current = index
        refreshSelection(previousRange: previousRange)
    }

    static func badgeRange(current: Int, count: Int) -> Range<Int> {
        guard count > 0, (0..<count).contains(current) else { return 0..<0 }
        let start = current / 5 * 5
        return start..<min(start + 5, count)
    }

    private var visibleIndices: Range<Int> {
        Self.badgeRange(current: current, count: items.count)
    }

    static func nextUnchecked(after index: Int, items: [SlideCueItem], checked: Set<String>) -> Int? {
        items.indices.first { $0 > index && !checked.contains(items[$0].id) }
            ?? items.firstIndex { !checked.contains($0.id) }
    }

    func check(_ index: Int) {
        guard items.indices.contains(index), model == nil || model?.activePresentation.activeCardIndex == currentPage else { return }
        let previousRange = visibleIndices
        reviewing = false
        let id = items[index].id
        if checked.contains(id) {
            checked.remove(id)
            current = index
        } else {
            checked.insert(id)
            // Keep the last badge on screen even when earlier cues were skipped.
            if index == items.count - 1 && currentPage + 1 < pageCount {
                current = index
            } else {
                current = Self.nextUnchecked(after: index, items: items, checked: checked) ?? index
            }
        }
        model?.updatePresentation(saveImmediately: true) { $0.checkedSlideCues = checked }
        refreshSelection(previousRange: previousRange)
    }

    private func refreshSelection(previousRange: Range<Int>) {
        guard previousRange == visibleIndices, placing == nil, dragging == nil,
              !badges.isEmpty else { redraw(); return }
        // Preserve panel positions and pulse layers when navigating within five cues.
        for (number, badge) in badges {
            guard items.indices.contains(number), let view = badge.contentView as? SlideBadgeView else { continue }
            let done = checked.contains(items[number].id)
            let active = number == current && (!done || reviewing)
            guard view.done != done || view.current != active || displayedTip == number else { continue }
            view.done = done
            view.current = active
            view.needsDisplay = true
            updateOpacity(number, hovering: false)
        }
        restingPointer = NSEvent.mouseLocation
        dismissTip()
        updateNextPageButton()
    }

    static func remainingChecks(_ checks: Set<String>, afterResetting card: String) -> Set<String> {
        checks.filter { !$0.hasPrefix(card + "-") }
    }

    func resetPage(model: AppModel, positions: CueReadingPositions) {
        resetProgress(model: model, positions: positions, allPages: false)
    }

    func resetAll(model: AppModel, positions: CueReadingPositions) {
        resetProgress(model: model, positions: positions, allPages: true)
    }

    private func resetProgress(model: AppModel, positions: CueReadingPositions, allPages: Bool) {
        let session = model.activePresentation
        let cards = model.presentationRenderCache.cards(for: session.notesMarkdown)
        guard !cards.isEmpty, let conversation = model.current, conversation.archivedAt == nil else { return }
        let card = cards[min(max(0, session.activeCardIndex), cards.count - 1)]
        let remaining: Set<String> = allPages ? [] : Self.remainingChecks(session.checkedSlideCues ?? [], afterResetting: card.id)
        model.updatePresentation(saveImmediately: true) { $0.checkedSlideCues = remaining }
        if allPages {
            positions.resetAll(session: conversation.id)
        } else {
            positions.reset(session: conversation.id, card: card.id)
        }
        if visible && currentPage == card.index {
            reviewing = false
            checked = remaining
            current = 0
            redraw()
        }
    }

    func beginPlacement(_ index: Int) {
        guard !frame.isEmpty, items.indices.contains(index) else { return }
        clearMarkers()
        placing = index
        let window = panel(size: frame.size)
        window.setFrame(frame, display: false)
        let view = SlidePlacementView(frame: CGRect(origin: .zero, size: frame.size))
        view.onClick = { [weak self] point in self?.setPin(index, point: point) }
        view.cancel = { [weak self] in self?.redraw() }
        window.contentView = view
        window.backgroundColor = NSColor.systemTeal.withAlphaComponent(0.09)
        placement = window
        window.orderFrontRegardless()
    }

    func setPin(_ index: Int, point: CGPoint?, selectAfterMove: Bool = true) {
        guard items.indices.contains(index), model?.activePresentation.activeCardIndex == currentPage else { return }
        pins[items[index].id] = point
        SlideCuePinStore(path: model?.activePresentation.linkedDeckPath).save(pins)
        model?.updatePresentation(saveImmediately: true) { $0.slideCuePins = pins }
        if selectAfterMove {
            reviewing = checked.contains(items[index].id)
            current = index
        }
        redraw()
    }

    private func removeNextPageButton() {
        nextPagePanel?.close()
        nextPagePanel = nil
    }

    private func clearMarkers() {
        removeNextPageButton()
        for window in badges.values { window.close() }
        badges.removeAll()
        dismissTip()
        dragging = nil
        restingPointer = NSEvent.mouseLocation
        placement?.close()
        placement = nil
        placing = nil
    }

    func redraw() {
        clearMarkers()
        guard !frame.isEmpty, !hidden else { return }
        var occupied: [CGRect] = []
        var rects: [Int: CGRect] = [:]
        var missing: [Int] = []
        lastControlFrame = control?.frame ?? .zero
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
        let safeFrame = screen.map { frame.intersection($0.visibleFrame) } ?? frame
        let textRects = recognition.textBoxes.map { SlidePinLayout.textRect($0, in: frame) }
        // Explicitly placed badges stay where the presenter put them.
        for index in visibleIndices {
            guard let point = pins[items[index].id] else { continue }
            let rect = SlidePinLayout.pin(point, frame: frame, occupied: occupied)
            guard !occupied.contains(where: { $0.intersects(rect) }) else {
                missing.append(index)
                continue
            }
            occupied.append(rect)
            rects[index] = rect
        }
        occupied.append(lastControlFrame)
        for index in visibleIndices where pins[items[index].id] == nil {
            guard let box = matches[index]?.box,
                  let rect = SlidePinLayout.automaticPin(below: SlidePinLayout.textRect(box, in: frame),
                                                         frame: safeFrame, occupied: occupied + textRects) else {
                missing.append(index)
                continue
            }
            occupied.append(rect)
            rects[index] = rect
        }
        var slots = SlidePinLayout.edgeSlots(count: missing.count, frame: safeFrame, occupied: occupied + textRects)
        // On a completely packed slide keep every cue accessible even if no clear spot remains.
        if slots.count < missing.count {
            slots += SlidePinLayout.edgeSlots(count: missing.count - slots.count, frame: safeFrame,
                                              occupied: occupied + slots)
            slots.sort { $0.minY == $1.minY ? $0.minX < $1.minX : $0.minY > $1.minY }
        }
        for (index, rect) in zip(missing.sorted(), slots) { rects[index] = rect }
        for index in visibleIndices {
            guard let rect = rects[index] else { continue }
            let item = items[index]
            let badge = panel(size: rect.size)
            badge.setFrame(rect, display: false)
            let done = checked.contains(item.id)
            let progress = CGFloat(index) / CGFloat(max(1, items.count - 1))
            let view = SlideBadgeView(frame: CGRect(origin: .zero, size: rect.size))
            view.click = { [weak self] in self?.check(index) }
            view.beginMove = { [weak self] in
                self?.removeNextPageButton()
                self?.dragging = index
                self?.dismissTip()
            }
            view.move = { [weak self, weak badge] center, finished in
                guard let self, let badge, self.dragging == index, self.badges[index] === badge else { return }
                let point = SlidePinLayout.normalizedCenter(center, in: self.frame)
                let rect = SlidePinLayout.pin(point, frame: self.frame, occupied: [])
                badge.setFrameOrigin(rect.origin)
                if finished {
                    self.dragging = nil
                    self.setPin(index, point: point, selectAfterMove: false)
                }
            }
            view.cancelMove = { [weak self] in self?.redraw() }
            view.label = "\(index + 1)"
            view.done = done
            view.current = index == current && (!done || reviewing)
            view.tint = NSColor(srgbRed: 0.02 + 0.42 * progress, green: 0.51 - 0.36 * progress,
                                blue: 0.56 + 0.21 * progress, alpha: badgeOpacity)
            badge.contentView = view
            badge.alphaValue = done && !view.current ? completedAlpha : 1
            badges[index] = badge
            badge.orderFrontRegardless()
        }
        updateNextPageButton()
    }

    func nextPageAnchor(page: Int, count: Int) -> Int? {
        guard SlidePageMove.next.destination(from: page, count: count) != nil,
              let last = items.indices.last, visibleIndices.contains(last),
              checked.contains(items[last].id) else { return nil }
        return last
    }

    private func updateNextPageButton() {
        guard let model, let last = nextPageAnchor(page: currentPage, count: pageCount),
              let badge = badges[last] else { removeNextPageButton(); return }
        guard nextPagePanel == nil else { return }
        let bounds = badge.screen.map { frame.intersection($0.visibleFrame) } ?? frame
        let occupied = badges.values.map(\.frame) + [lastControlFrame]
        let text = recognition.textBoxes.map { SlidePinLayout.textRect($0, in: frame) }
        guard let rect = SlidePinLayout.nextPageButton(beside: badge.frame, frame: bounds,
                                                      occupied: occupied, text: text) else { return }
        let window = panel(size: rect.size)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.setFrame(rect, display: false)
        let button = SlidePageButton(title: "다음 페이지", move: .next, index: currentPage, count: pageCount,
                                     model: model, sync: model.pptSlideSync, besideBadge: true)
            .buttonStyle(.plain)
            .allowsWindowActivationEvents()
        let host = NSHostingView(rootView: button)
        host.sizingOptions = []
        window.contentView = host
        nextPagePanel = window
        window.orderFrontRegardless()
    }

    private func dismissTip() {
        displayedTip = nil
        highlight?.close()
        highlight = nil
        tip?.close()
        tip = nil
    }

    private func updateOpacity(_ index: Int, hovering: Bool) {
        guard let badge = badges[index], items.indices.contains(index) else { return }
        let fade = checked.contains(items[index].id) && !hovering && !(reviewing && current == index)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fade ? 0.35 : 0.12
            badge.animator().alphaValue = fade ? completedAlpha : 1
        }
    }

    static func tipIndex(current: Int, preview: Int?, items: [SlideCueItem], checked: Set<String>, reviewing: Bool = false) -> Int? {
        if let preview, items.indices.contains(preview) { return preview }
        guard items.indices.contains(current), reviewing || !checked.contains(items[current].id) else { return nil }
        return current
    }

    private func trackPointer() {
        guard !frame.isEmpty else { return }
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let shouldHide = app != Bundle.main.bundleIdentifier && app != PPTProviderApp.powerPoint.bundleIdentifier
        if hidden != shouldHide {
            hidden = shouldHide
            redraw()
        }
        guard !hidden, placing == nil, dragging == nil else { return }
        if let control, lastControlFrame != control.frame, !control.inLiveResize {
            redraw()
        }
        let point = NSEvent.mouseLocation
        let hit = badges.first(where: { $0.value.frame.contains(point) })?.key ??
            visibleIndices.first { i in
                guard pins[items[i].id] == nil, let box = matches[i]?.box else { return false }
                return box.contains(CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height))
            }
        if let restingPointer, hypot(point.x - restingPointer.x, point.y - restingPointer.y) > 4 {
            self.restingPointer = nil
        }
        let preview = restingPointer == nil ? hit : nil
        let index = Self.tipIndex(current: current, preview: preview, items: items, checked: checked, reviewing: reviewing)
        if displayedTip == index { return }
        if let previous = displayedTip { updateOpacity(previous, hovering: false) }
        dismissTip()
        guard let index, let badge = badges[index], items.indices.contains(index) else { return }
        displayedTip = index
        updateOpacity(index, hovering: true)
        let item = items[index]
        if pins[item.id] == nil, let box = matches[index]?.box {
            let target = SlidePinLayout.textRect(box, in: frame).insetBy(dx: -3, dy: -3)
            let outline = panel(size: target.size)
            outline.ignoresMouseEvents = true
            outline.setFrame(target, display: false)
            let border = NSView(frame: CGRect(origin: .zero, size: target.size))
            border.wantsLayer = true
            border.layer?.borderWidth = 2
            border.layer?.borderColor = NSColor.systemTeal.cgColor
            border.layer?.cornerRadius = 5
            outline.contentView = border
            highlight = outline
            outline.orderFrontRegardless()
        }
        let width = min(430, frame.width - 16)
        let sentenceSize: CGFloat = 20
        let content = VStack(alignment: .leading, spacing: 6) {
            Text("\(index + 1) · 클릭으로 체크 · ⇧ 드래그로 이동").font(.caption.bold()).foregroundStyle(.mint)
            Text(item.text).font(.system(size: sentenceSize, weight: .semibold))
            if let korean = item.koreanText {
                Text(korean)
                    .font(.system(size: sentenceSize / 2, weight: .medium))
                    .lineSpacing(2)
                    .foregroundStyle(.white.opacity(0.95))
            } else if let hint = item.hint {
                Text(hint).font(.system(size: 15)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
        .background(SlideCueTipBackground())
        let host = NSHostingView(rootView: content)
        let size = host.fittingSize
        let window = panel(size: size)
        window.ignoresMouseEvents = true
        window.contentView = host
        let x = min(max(frame.minX, badge.frame.minX), frame.maxX - width)
        let y = badge.frame.minY - size.height - 6
        window.setFrameOrigin(CGPoint(x: x, y: y < frame.minY ? min(frame.maxY - size.height, badge.frame.maxY + 6) : y))
        tip = window
        window.orderFrontRegardless()
    }
}

private final class SlidePlacementView: NSView {
    var onClick: ((CGPoint) -> Void)?
    var cancel: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func rightMouseDown(with event: NSEvent) { cancel?() }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onClick?(CGPoint(x: point.x / bounds.width, y: point.y / bounds.height))
    }
}

private final class SlideBadgeView: NSView {
    var click: (() -> Void)?
    var beginMove: (() -> Void)?
    var move: ((CGPoint, Bool) -> Void)?
    var cancelMove: (() -> Void)?
    private var dragOffset: CGPoint?
    private var moved = false
    var label = ""
    var current = false {
        didSet {
            if current != oldValue { updatePulse() }
        }
    }

    private var pulse: CAShapeLayer?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePulse()
    }

    private func updatePulse() {
        pulse?.removeFromSuperlayer()
        pulse = nil
        needsDisplay = true
        guard current, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        wantsLayer = true
        let ring = CAShapeLayer()
        ring.frame = bounds
        ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 3, dy: 3), transform: nil)
        ring.strokeColor = NSColor.systemYellow.cgColor
        ring.fillColor = NSColor.systemYellow.withAlphaComponent(0.24).cgColor
        ring.lineWidth = 4
        ring.shadowColor = NSColor.systemYellow.cgColor
        ring.shadowOpacity = 1
        ring.shadowRadius = 3
        ring.shadowOffset = .zero
        let blink = CABasicAnimation(keyPath: "opacity")
        blink.fromValue = 0.05
        blink.toValue = 1
        blink.duration = 0.62
        blink.autoreverses = true
        blink.repeatCount = .infinity
        blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.addSublayer(ring)
        ring.add(blink, forKey: "currentSentence")
        pulse = ring
    }
    var done = false
    var tint = NSColor.systemIndigo
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with event: NSEvent) {
        guard event.modifierFlags.contains(.shift), let window else { click?(); return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        dragOffset = CGPoint(x: window.frame.midX - point.x, y: window.frame.midY - point.y)
        moved = false
        beginMove?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let offset = dragOffset, let window else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        moved = true
        move?(CGPoint(x: point.x + offset.x, y: point.y + offset.y), false)
    }

    override func mouseUp(with event: NSEvent) {
        guard let offset = dragOffset, let window else { return }
        dragOffset = nil
        guard moved else { cancelMove?(); return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        move?(CGPoint(x: point.x + offset.x, y: point.y + offset.y), true)
    }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
        tint.setFill()
        path.fill()
        (current ? NSColor.systemYellow : NSColor.white).setStroke()
        path.lineWidth = current ? 3 : 1
        path.stroke()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.9)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        let text = NSAttributedString(string: label, attributes: [
            .foregroundColor: NSColor.white, .font: NSFont.boldSystemFont(ofSize: 13), .shadow: shadow
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
        if done {
            NSColor.systemGreen.setFill()
            NSBezierPath(ovalIn: CGRect(x: 16, y: 0, width: 12, height: 12)).fill()
            let tick = NSBezierPath()
            tick.move(to: CGPoint(x: 19, y: 6))
            tick.line(to: CGPoint(x: 21, y: 4))
            tick.line(to: CGPoint(x: 25, y: 8))
            NSColor.white.setStroke()
            tick.lineWidth = 1.8
            tick.stroke()
        }
    }
}
