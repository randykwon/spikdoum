import AppKit
import SwiftUI
import ScreenCaptureKit

@MainActor
final class SlideCueOverlay: ObservableObject {
    @Published private(set) var visible = false
    @Published private(set) var items: [SlideCueItem] = []
    @Published private(set) var matches: [Int: SlideTextRegion] = [:]
    @Published private(set) var status = "PowerPoint 창을 찾는 중…"
    @Published private(set) var windows: [ShareableWindowInfo] = []
    @Published private(set) var activeID: CGWindowID?
    @Published private(set) var placing: Int?
    @Published private(set) var current = 0
    @Published private(set) var checked = Set<String>()
    @Published private(set) var pins: [String: CGPoint] = [:]
    @Published private(set) var manualScreen = false
    private weak var model: AppModel?
    private var control: NSPanel?
    private var badges: [Int: NSPanel] = [:]
    private var tip: NSPanel?
    private var highlight: NSPanel?
    private var placement: NSPanel?
    private var hovered: Int?
    private var frame = CGRect.zero
    private var pinnedWindow: CGWindowID?
    private var scan: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var tracking: Task<Void, Never>?
    private var hidden = false
    private var generation = UUID()
    private var currentPage = 0

    func toggle(_ model: AppModel) {
        if visible { close(); return }
        self.model = model
        visible = true
        let window = panel(size: NSSize(width: 365, height: 440), resizable: true)
        window.minSize = NSSize(width: 320, height: 250)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        let host = NSHostingView(rootView: SlideCueControls(controller: self, model: model, sync: model.pptSlideSync))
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
        items = []
        matches = [:]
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

    func load(page: Int, items: [SlideCueItem]) {
        guard visible, let session = model?.activePresentation else { return }
        currentPage = page
        self.items = items
        pins = session.slideCuePins ?? [:]
        checked = session.checkedSlideCues ?? []
        current = items.firstIndex { !checked.contains($0.id) } ?? 0
        if manualScreen { redraw() } else { reload() }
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
        matches = [:]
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
            matches = [:]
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
            matches = [:]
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
                matches = result
                status = "자동 연결 \(result.count)/\(scripts.count) · 위치를 직접 조정할 수 있습니다."
                if placing == nil { redraw() }
            } catch {
                guard !Task.isCancelled, self?.generation == token else { return }
                self?.status = "문구 인식 실패 · 위치 버튼으로 직접 지정하세요."
            }
        }
    }

    func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        current = index
        redraw()
    }

    func check(_ index: Int) {
        guard items.indices.contains(index), let model, model.activePresentation.activeCardIndex == currentPage else { return }
        let id = items[index].id
        if checked.contains(id) {
            checked.remove(id)
            current = index
        } else {
            checked.insert(id)
            current = items.indices.first { $0 > index && !checked.contains(items[$0].id) }
                ?? items.firstIndex { !checked.contains($0.id) } ?? index
        }
        model.updatePresentation(saveImmediately: true) { $0.checkedSlideCues = checked }
        redraw()
    }

    func resetChecks() {
        checked.subtract(items.map(\.id))
        current = 0
        model?.updatePresentation(saveImmediately: true) { $0.checkedSlideCues = checked }
        redraw()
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

    func setPin(_ index: Int, point: CGPoint?) {
        guard items.indices.contains(index), model?.activePresentation.activeCardIndex == currentPage else { return }
        pins[items[index].id] = point
        model?.updatePresentation(saveImmediately: true) { $0.slideCuePins = pins }
        current = index
        redraw()
    }

    private func clearMarkers() {
        for window in badges.values { window.close() }
        badges.removeAll()
        highlight?.close()
        highlight = nil
        tip?.close()
        tip = nil
        hovered = nil
        placement?.close()
        placement = nil
        placing = nil
    }

    func redraw() {
        clearMarkers()
        guard !frame.isEmpty, !hidden else { return }
        var occupied: [CGRect] = []
        for (index, item) in items.enumerated() {
            let point: CGPoint
            if let pin = pins[item.id] {
                point = pin
            } else if let box = matches[index]?.box {
                point = CGPoint(x: box.minX - 18 / frame.width, y: box.midY)
            } else { continue }
            let rect = SlidePinLayout.pin(point, frame: frame, occupied: occupied)
            occupied.append(rect)
            let badge = panel(size: rect.size)
            badge.setFrame(rect, display: false)
            let done = checked.contains(item.id)
            let color: Color = done ? .green : (index == current ? .teal : (index < current ? .orange : .indigo))
            let view = SlideBadgeView(frame: CGRect(origin: .zero, size: rect.size))
            view.click = { [weak self] in self?.check(index) }
            view.label = done ? "✓" : "\(index + 1)"
            view.tint = NSColor(color)
            badge.contentView = view
            badges[index] = badge
            badge.orderFrontRegardless()
        }
    }

    private func trackPointer() {
        guard !frame.isEmpty else { return }
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let shouldHide = app != Bundle.main.bundleIdentifier && app != PPTProviderApp.powerPoint.bundleIdentifier
        if hidden != shouldHide {
            hidden = shouldHide
            redraw()
        }
        guard !hidden, placing == nil else { return }
        let point = NSEvent.mouseLocation
        let index = badges.first(where: { $0.value.frame.contains(point) })?.key ??
            items.indices.first { i in
                guard pins[items[i].id] == nil, let box = matches[i]?.box else { return false }
                return box.contains(CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height))
            }
        if hovered == index { return }
        hovered = index
        highlight?.close()
        highlight = nil
        tip?.close()
        tip = nil
        guard let index, let badge = badges[index], items.indices.contains(index) else { return }
        let item = items[index]
        if pins[item.id] == nil, let box = matches[index]?.box {
            let target = CGRect(x: frame.minX + box.minX * frame.width, y: frame.minY + box.minY * frame.height,
                                width: box.width * frame.width, height: box.height * frame.height).insetBy(dx: -3, dy: -3)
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
        let content = VStack(alignment: .leading, spacing: 6) {
            Text("\(index + 1) · 번호 클릭으로 완료 / 취소").font(.caption.bold()).foregroundStyle(.mint)
            Text(item.text).font(.system(size: 19, weight: .semibold))
            if let hint = item.hint { Text(hint).font(.system(size: 15)).foregroundStyle(.white.opacity(0.8)) }
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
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
    var label = ""
    var tint = NSColor.systemIndigo
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with event: NSEvent) { click?() }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        tint.setFill()
        path.fill()
        NSColor.white.setStroke()
        path.stroke()
        let text = NSAttributedString(string: label, attributes: [.foregroundColor: NSColor.white, .font: NSFont.boldSystemFont(ofSize: 13)])
        let size = text.size()
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}
