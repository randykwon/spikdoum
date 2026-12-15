import AppKit
import Combine
import SwiftUI

@MainActor
final class CueReadingPositions: ObservableObject {
    @Published private var positions: [String: Int] = [:]

    // Send after the write so other windows can read the new position synchronously.
    private let changes = PassthroughSubject<Void, Never>()

    func onPositionChange(_ action: @escaping () -> Void) -> AnyCancellable {
        changes.sink { action() }
    }

    func reset(session: UUID?, card: String) {
        for filter in CueCardLanguageFilter.allCases {
            binding(session: session, card: card, filter: filter).wrappedValue = 0
        }
    }

    func resetAll(session: UUID) {
        let prefix = session.uuidString + "-"
        let remaining = positions.filter { !$0.key.hasPrefix(prefix) }
        guard remaining.count != positions.count else { return }
        positions = remaining
        changes.send()
    }

    func savedPosition(session: UUID?, card: String, filter: CueCardLanguageFilter) -> Int? {
        positions["\(session?.uuidString ?? "")-\(card)-\(filter.rawValue)"]
    }

    func binding(session: UUID?, card: String, filter: CueCardLanguageFilter) -> Binding<Int> {
        let key = "\(session?.uuidString ?? "")-\(card)-\(filter.rawValue)"
        return Binding(get: { self.positions[key] ?? 0 }, set: { value in
            guard self.positions[key] != value else { return }
            self.positions[key] = value
            self.changes.send()
        })
    }
}

@MainActor
final class PPTCueOverlay: ObservableObject {
    @Published private(set) var visible = false
    private var panel: NSPanel?
    let references = FloatingCueReferences()

    static func makePanel() -> NSPanel {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
                             styleMask: [.borderless, .nonactivatingPanel, .resizable],
                             backing: .buffered, defer: false)
        configure(window)
        window.minSize = NSSize(width: 410, height: 165)
        return window
    }

    static func configure(_ window: NSPanel) {
        window.isReleasedWhenClosed = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isMovable = true
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.sharingType = .none
    }

    func toggle(model: AppModel, positions: CueReadingPositions, direct: SlideCueOverlay) {
        if visible { close(); return }
        let window = Self.makePanel()
        let content = OverlayReader(model: model, sync: model.pptSlideSync, positions: positions, direct: direct,
                                    resetPage: { [weak direct] in direct?.resetPage(model: model, positions: positions) },
                                    openDirect: { [weak direct] in direct?.toggle(model, positions: positions) },
                                    openReferences: { [weak self] in self?.references.show(model: model) },
                                    moveScreen: { [weak self] in self?.moveToNextScreen() },
                                    close: { [weak self] in self?.close() })
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        window.contentView = host
        if !window.setFrameUsingName("PPTCueOverlayV1") ||
            !NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: window.frame.midX, y: window.frame.maxY - 20)) }) {
            if let screen = NSScreen.main {
                window.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.midX - window.frame.width / 2,
                                                    y: screen.visibleFrame.maxY - 16))
            }
        }
        panel = window
        visible = true
        window.orderFrontRegardless()
    }

    private func moveToNextScreen() {
        let screens = NSScreen.screens
        guard let panel, let screen = panel.screen, let index = screens.firstIndex(of: screen),
              screens.count > 1 else { return }
        let bounds = screens[(index + 1) % screens.count].visibleFrame.insetBy(dx: 12, dy: 12)
        let width = min(panel.frame.width, bounds.width)
        let height = min(panel.frame.height, bounds.height)
        panel.setFrame(NSRect(x: bounds.midX - width / 2, y: bounds.maxY - height,
                              width: width, height: height), display: true)
        panel.orderFrontRegardless()
    }

    func close() {
        panel?.saveFrame(usingName: "PPTCueOverlayV1")
        panel?.close()
        panel = nil
        visible = false
    }
}

struct PanelDragArea: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}
}

private struct OverlayReader: View {
    @ObservedObject var model: AppModel
    @ObservedObject var sync: PPTSlideSyncMonitor
    let positions: CueReadingPositions
    let direct: SlideCueOverlay
    let resetPage: () -> Void
    let openDirect: () -> Void
    let openReferences: () -> Void
    let moveScreen: () -> Void
    let close: () -> Void
    @AppStorage("presentationCueCardLanguageFilterV1") private var language = CueCardLanguageFilter.all.rawValue
    @AppStorage("overlayCueFont") private var size = 28.0
    @AppStorage("overlayCueOpacity") private var opacity = 0.90

    @AppStorage("overlayShowKorean") private var showKorean = true
    @State private var adjustingOpacity = false

    private var transparency: Binding<Double> {
        Binding(get: { ((1 - opacity) * 100).rounded() },
                set: { opacity = 1 - min(100, max(0, $0.rounded())) / 100 })
    }

    private var opacityControls: some View {
        HStack(spacing: 8) {
            Text("배경 투명도 \(Int(transparency.wrappedValue))%").monospacedDigit()
            Button { transparency.wrappedValue -= 1 } label: { Image(systemName: "minus.circle") }
                .help("투명도 1% 줄이기")
            Slider(value: transparency, in: 0...100)
                .controlSize(.small)
                .accessibilityLabel("배경 투명도")
                .accessibilityValue("\(Int(transparency.wrappedValue))%")
            Button { transparency.wrappedValue += 1 } label: { Image(systemName: "plus.circle") }
                .help("투명도 1% 높이기")
            Button("기본값") { opacity = 0.90 }
            Button("완료") { adjustingOpacity = false }.foregroundStyle(.mint)
        }
        .padding(.horizontal, 6)
    }

    var body: some View {
        let session = model.activePresentation
        let cards = model.presentationRenderCache.cards(for: session.notesMarkdown)
        let page = min(max(0, session.activeCardIndex), max(0, cards.count - 1))
        let content = cards.indices.contains(page)
            ? model.presentationRenderCache.formattedCard(for: cards[page], in: session.notesMarkdown) : nil
        let selected = CueCardLanguageFilter(rawValue: language) ?? .all
        let filter: CueCardLanguageFilter = content?.isBilingual != true ? .all : (selected != .all ? selected :
            ((model.sourceLanguageSpec?.code ?? model.lastFixedLanguage).hasPrefix("ko") ? .korean : .english))
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if adjustingOpacity {
                    opacityControls
                } else {
                    HStack(spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                            if !cards.isEmpty {
                                Text("\(page + 1)/\(cards.count)").monospacedDigit().foregroundStyle(.mint)
                                Text(cards[page].title).lineLimit(1).truncationMode(.tail)
                            }
                            Spacer(minLength: 0)
                            Text(model.cuePageStartedAt, style: .timer).monospacedDigit().fixedSize()
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(PanelDragArea())
                        .help("이 영역을 드래그해 다른 창이나 모니터 위로 이동")
                        if NSScreen.screens.count > 1 {
                            Button(action: moveScreen) { Image(systemName: "display.2") }
                                .help("다음 모니터로 이동")
                        }
                        if let content, content.isBilingual, filter == .english {
                            Button { showKorean.toggle() } label: {
                                Text("한글")
                                    .foregroundStyle(showKorean ? Color.mint : .white)
                                    .padding(.horizontal, 5)
                                    .frame(height: 22)
                                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                            }
                            .help(showKorean ? "한국어 대본 숨기기" : "오른쪽에 한국어 대본 표시")
                        }
                        Button { size = max(18, size - 2) } label: { Image(systemName: "textformat.size.smaller") }
                            .help("글자 작게")
                        Button { size = min(48, size + 2) } label: { Image(systemName: "textformat.size.larger") }
                            .help("글자 크게")
                        Button { sync.perform(.togglePointer) } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "cursorarrow")
                                Text(sync.pointerVisible.map { $0 ? "ON" : "OFF" } ?? "포인터")
                            }
                            .padding(.horizontal, 5)
                            .frame(height: 22)
                            .background(sync.pointerVisible == true ? Color.indigo : .white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                        }
                        .disabled(sync.isSendingCommand)
                        .help("PowerPoint 슬라이드 쇼 화살표 포인터 표시 또는 숨기기")
                        Button(action: resetPage) {
                            Image(systemName: "arrow.counterclockwise").frame(width: 22, height: 22).contentShape(Rectangle())
                        }
                        .disabled(cards.isEmpty || model.current?.archivedAt != nil)
                        .accessibilityLabel("현재 페이지 리셋")
                        .help("현재 페이지의 완료 체크를 지우고 첫 문장으로 이동")
                        Button(action: openDirect) { Image(systemName: "scope") }
                            .disabled(model.current?.archivedAt != nil)
                            .help("슬라이드 직접 발표 · 위치 지정 및 문장별 체크")
                        Button(action: openReferences) { Image(systemName: "book.fill") }
                            .help("예상 질문과 약어 설명을 별도 창에서 보기")
                        Button { adjustingOpacity = true } label: {
                            Image(systemName: "circle.lefthalf.filled")
                        }.help("배경 투명도 변경")
                        Button(action: close) { Image(systemName: "xmark.circle.fill") }.help("큐카드 닫기")
                    }
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(height: 22)
            .background(.black.opacity(0.55 * (1 - opacity)), in: RoundedRectangle(cornerRadius: 7))
            if let error = sync.lastControlError {
                Button { sync.lastControlError = nil } label: {
                    Label(error, systemImage: "xmark.circle").font(.caption).lineLimit(2).foregroundStyle(.orange)
                }
            }
            if let content {
                let card = cards[page]
                OverlaySentences(content: content, filter: filter, size: size, showKorean: showKorean,
                                 positions: positions, position: positions.binding(session: model.selectedID, card: card.id, filter: filter),
                                 sync: sync, page: page, pageCount: cards.count, directActive: direct.visible && !direct.items.isEmpty) { target in
                    if sync.isEnabled && sync.autoSyncCueCardsToPPT && sync.connectedApp != nil {
                        sync.perform(.goToSlide(target + 1))
                    } else {
                        model.updatePresentation { $0.activeCardIndex = target }
                    }
                }
                    .id("\(model.selectedID?.uuidString ?? "")-\(card.id)-\(filter.rawValue)")
            } else {
                Text("발표 자료를 가져오면 큐카드가 표시됩니다.").frame(maxHeight: .infinity)
            }
        }
        .buttonStyle(.plain)
        .allowsWindowActivationEvents()
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 3)
        .background(Color(red: 0.055, green: 0.074, blue: 0.115).opacity(opacity), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.22)))
        .environment(\.colorScheme, .dark)
    }
}

struct OverlayKoreanNotes {
    let sentences: [String]
    let paired: Bool
    let anchors: [Int]

    @MainActor
    init(blocks: [CueCardDisplayBlock], lines: [FocusedCueReader.Line]) {
        let korean = blocks.filter { block in
            if case .cuePoint(_, _, _, .korean) = block.kind { return true }
            return false
        }
        let translated = FocusedCueReader.sentences(korean, filter: .korean)
        sentences = translated.map(\.text)
        paired = !lines.isEmpty && lines.allSatisfy { $0.hint != nil }
        // Match interleaved paragraphs by their order, even when the same text is repeated.
        // Separate language sections have no pairing metadata, so follow sentence order.
        if paired {
            let counts = Dictionary(grouping: translated, by: \.blockID).mapValues(\.count)
            var paragraph = 0
            var start = 0
            var within = 0
            var indices: [Int] = []
            for (i, line) in lines.enumerated() {
                if i > 0 && lines[i - 1].blockID != line.blockID {
                    if korean.indices.contains(paragraph) { start += counts[korean[paragraph].id] ?? 0 }
                    paragraph += 1
                    within = 0
                }
                let count = korean.indices.contains(paragraph) ? counts[korean[paragraph].id] ?? 0 : 0
                indices.append(start + min(within, max(0, count - 1)))
                within += 1
            }
            anchors = indices
        } else {
            anchors = Array(lines.indices)
        }
    }

    func anchor(for position: Int) -> Int {
        let target = anchors.indices.contains(position) ? anchors[position] : 0
        return min(target, max(0, sentences.count - 1))
    }
}

private struct KoreanSentenceColumn: View {
    let notes: OverlayKoreanNotes
    let position: Int
    let size: CGFloat
    @State private var offset = 0

    var body: some View {
        let base = notes.anchor(for: position)
        let current = min(notes.sentences.count - 1, max(0, base + offset))
        let font = min(19, max(13, size * 0.55))
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text("한국어").foregroundStyle(.mint)
                Spacer(minLength: 0)
                Button { offset = 0 } label: {
                    Text("\(current + 1)/\(notes.sentences.count)").monospacedDigit()
                    if offset != 0 { Image(systemName: "arrow.counterclockwise") }
                }
                .foregroundStyle(offset == 0 ? Color.secondary : .mint)
                .help("영어 대본 위치에 다시 맞추기")
            }
            .font(.caption.bold())
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(FocusedCueReader.contextRange(position: current, count: notes.sentences.count), id: \.self) { index in
                            let selected = index == current
                            Button { offset = index - base } label: {
                                Text(notes.sentences[index])
                                    .font(.system(size: selected ? font + 1 : font, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Color.mint : .white.opacity(index < current ? 0.62 : 0.86))
                                    .lineSpacing(3)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(4)
                                    .background(Color.mint.opacity(selected ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                            }
                            .id(index)
                            .help("한국어 위치만 이 문장에 맞추기")
                        }
                    }
                }
                .onChange(of: current, initial: true) { _, index in
                    proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.32))
                }
            }
        }
        .padding(6)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
        .onChange(of: notes.sentences) { _, _ in offset = 0 }
        .onChange(of: position) { _, _ in
            if notes.paired { offset = 0 }
        }
    }
}

private struct OverlaySentences: View {
    private let footerHeight: CGFloat = 18
    let content: CueCardFormattedContent
    let filter: CueCardLanguageFilter
    let size: CGFloat
    let showKorean: Bool
    @ObservedObject var positions: CueReadingPositions
    @Binding var position: Int
    @ObservedObject var sync: PPTSlideSyncMonitor
    let page: Int
    let pageCount: Int
    let directActive: Bool
    let selectPage: (Int) -> Void
    @State private var lines: [FocusedCueReader.Line] = []
    @State private var notes: OverlayKoreanNotes?

    var body: some View {
        VStack(spacing: 2) {
            if lines.indices.contains(position) {
                GeometryReader { geometry in
                    HStack(spacing: 8) {
                        script
                        if showKorean, let notes, !notes.sentences.isEmpty {
                            KoreanSentenceColumn(notes: notes, position: position, size: size)
                                .frame(width: min(300, geometry.size.width * 0.30))
                        }
                    }
                }
            } else {
                Text("이 페이지에 읽을 문장이 없습니다.").frame(maxHeight: .infinity)
            }
            ViewThatFits(in: .horizontal) {
                controls(compact: false).fixedSize(horizontal: true, vertical: false)
                controls(compact: true)
            }
            .frame(maxWidth: .infinity)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .frame(height: footerHeight)
            .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 6))
        }
        .background {
            OverlayArrowKeys(slideShowApp: sync.isEnabled && sync.isSlideShowRunning
                ? sync.connectedApp.flatMap { PPTProviderApp(rawValue: $0)?.bundleIdentifier } : nil) { arrow in
                let target = arrow.destination(position: position, count: lines.count, page: page, pages: pageCount)
                if let sentence = target.sentence { position = sentence }
                if let page = target.page, !sync.isSendingCommand { selectPage(page) }
            }
        }
        .onChange(of: content.blocks, initial: true) { _, blocks in
            lines = FocusedCueReader.sentences(blocks, filter: filter)
            notes = filter == .english ? OverlayKoreanNotes(blocks: blocks, lines: lines) : nil
            if position >= lines.count { position = max(0, lines.count - 1) }
        }
    }

    private func controls(compact: Bool) -> some View {
        HStack(spacing: compact ? 4 : 8) {
            Button {
                if sync.isEnabled { sync.refreshNow() } else { sync.setEnabled(true) }
            } label: {
                Image(systemName: "link")
                    .foregroundStyle(sync.isEnabled && sync.connectedApp != nil ? Color.mint : .secondary)
                    .frame(width: 22, height: footerHeight).contentShape(Rectangle())
            }
            .help(sync.isEnabled ? sync.statusLabel : "PPT 연동 켜기")
            pageButton(-1, compact: compact)
            pageButton(1, compact: compact)
            Divider().frame(height: 16)
            if lines.count > 1 {
                jump("처음", to: 0)
                if lines.count > 2 { jump("중간", to: (lines.count - 1) / 2) }
                jump("끝", to: lines.count - 1)
            }
            if !lines.isEmpty {
                Divider().frame(height: 16)
                Button { position -= 1 } label: {
                    Image(systemName: "chevron.left").frame(width: 26, height: footerHeight)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .disabled(position <= 0)
                .help(directActive ? "이전 문장 (↑)" : "이전 문장 (←)")
                Text("\(position + 1)/\(lines.count)").monospacedDigit().fixedSize()
                Button { position += 1 } label: {
                    HStack(spacing: 4) {
                        Text(compact ? "다음" : "다음 문장")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: compact ? 62 : 104, height: footerHeight)
                    .background(Color.indigo, in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .disabled(position + 1 >= lines.count)
                .help(directActive ? "다음 문장 (↓)" : "다음 문장 (→)")
            }
        }
    }

    private func pageButton(_ direction: Int, compact: Bool) -> some View {
        let target = page + direction
        let name = direction < 0 ? "이전 페이지" : "다음 페이지"
        return Button { selectPage(target) } label: {
            HStack(spacing: 4) {
                Image(systemName: direction < 0 ? "backward.end.fill" : "forward.end.fill")
                if !compact { Text(name) }
            }
            .frame(width: compact ? 30 : 86, height: footerHeight)
            .background(Color.teal.opacity(0.34), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .help(directActive ? (direction < 0 ? "이전 페이지" : "다음 페이지") : (direction < 0 ? "이전 페이지 (↑)" : "다음 페이지 (↓)"))
        .disabled(sync.isSendingCommand || !(0..<pageCount).contains(target))
    }

    private var script: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(FocusedCueReader.contextRange(position: position, count: lines.count), id: \.self) { index in
                        sentence(index).id(index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: position, initial: true) { _, index in
                proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.32))
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func jump(_ label: String, to target: Int) -> some View {
        Button { position = target } label: {
            Text(label)
                .frame(minWidth: 32, minHeight: footerHeight)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
        }
        .disabled(position == target)
        .help("\(target + 1)번째 문장으로 이동")
    }

    private func sentence(_ index: Int) -> some View {
        let current = index == position
        let previous = index < position
        return Button { position = index } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(index + 1)")
                    .font(.caption.monospacedDigit().bold())
                    .foregroundStyle(current ? Color.mint : Color.white.opacity(0.6))
                    .frame(minWidth: 22, alignment: .trailing)
                Text(lines[index].text)
                    .font(.system(size: current ? size : max(14, size * (previous ? 0.59 : 0.70)),
                                  weight: current ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(current ? 1 : (previous ? 0.60 : 0.85)))
                    .lineSpacing(current ? 4 : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, current ? 8 : 2)
            .background(Color.mint.opacity(current ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .help("이 문장으로 이동")
    }

}
