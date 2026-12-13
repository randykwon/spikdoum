import AppKit
import SwiftUI

@MainActor
final class CueReadingPositions: ObservableObject {
    @Published private var positions: [String: Int] = [:]

    func binding(session: UUID?, card: String, filter: CueCardLanguageFilter) -> Binding<Int> {
        let key = "\(session?.uuidString ?? "")-\(card)-\(filter.rawValue)"
        return Binding(get: { self.positions[key] ?? 0 }, set: { value in
            if self.positions[key] != value { self.positions[key] = value }
        })
    }
}

@MainActor
final class PPTCueOverlay: ObservableObject {
    @Published private(set) var visible = false
    private var panel: NSPanel?

    static func makePanel() -> NSPanel {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 245),
                             styleMask: [.borderless, .nonactivatingPanel, .resizable],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.sharingType = .none
        window.minSize = NSSize(width: 410, height: 165)
        return window
    }

    func toggle(model: AppModel, positions: CueReadingPositions) {
        if visible { close(); return }
        let window = Self.makePanel()
        let content = OverlayReader(model: model, sync: model.pptSlideSync, positions: positions,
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

    func close() {
        panel?.saveFrame(usingName: "PPTCueOverlayV1")
        panel?.close()
        panel = nil
        visible = false
    }
}

private struct OverlayReader: View {
    @ObservedObject var model: AppModel
    @ObservedObject var sync: PPTSlideSyncMonitor
    @ObservedObject var positions: CueReadingPositions
    let close: () -> Void
    @AppStorage("presentationCueCardLanguageFilterV1") private var language = CueCardLanguageFilter.all.rawValue
    @AppStorage("overlayCueFont") private var size = 28.0
    @AppStorage("overlayCueOpacity") private var opacity = 0.90

    var body: some View {
        let session = model.activePresentation
        let cards = model.presentationRenderCache.cards(for: session.notesMarkdown)
        let page = min(max(0, session.activeCardIndex), max(0, cards.count - 1))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal")
                    .frame(width: 30, height: 22)
                    .contentShape(Rectangle())
                    .gesture(WindowDragGesture())
                    .help("드래그해서 위치 이동")
                if !cards.isEmpty {
                    Text("\(page + 1)/\(cards.count)").monospacedDigit().foregroundStyle(.mint)
                    Text(cards[page].title).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 0)
                Text(model.cuePageStartedAt, style: .timer).monospacedDigit().fixedSize()
                Button { size = max(18, size - 2) } label: { Image(systemName: "textformat.size.smaller") }
                    .help("글자 작게")
                Button { size = min(48, size + 2) } label: { Image(systemName: "textformat.size.larger") }
                    .help("글자 크게")
                Button { opacity = opacity > 0.95 ? 0.68 : (opacity < 0.8 ? 0.90 : 1) } label: {
                    Image(systemName: "circle.lefthalf.filled")
                }.help("배경 투명도 변경")
                Button(action: close) { Image(systemName: "xmark.circle.fill") }.help("큐카드 닫기")
            }
            .font(.system(size: 14, weight: .semibold))
            if cards.indices.contains(page) {
                let card = cards[page]
                let content = model.presentationRenderCache.formattedCard(for: card, in: session.notesMarkdown)
                let selected = CueCardLanguageFilter(rawValue: language) ?? .all
                let filter: CueCardLanguageFilter = !content.isBilingual ? .all : (selected != .all ? selected :
                    ((model.sourceLanguageSpec?.code ?? model.lastFixedLanguage).hasPrefix("ko") ? .korean : .english))
                OverlaySentences(content: content, filter: filter, size: size,
                                 position: positions.binding(session: model.selectedID, card: card.id, filter: filter),
                                 sync: sync)
                    .id("\(model.selectedID?.uuidString ?? "")-\(card.id)-\(filter.rawValue)")
            } else {
                Text("발표 자료를 가져오면 큐카드가 표시됩니다.").frame(maxHeight: .infinity)
            }
        }
        .buttonStyle(.plain)
        .allowsWindowActivationEvents()
        .foregroundStyle(.white)
        .padding(14)
        .background(Color(red: 0.055, green: 0.074, blue: 0.115).opacity(opacity), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.22)))
        .environment(\.colorScheme, .dark)
    }
}

private struct OverlaySentences: View {
    let content: CueCardFormattedContent
    let filter: CueCardLanguageFilter
    let size: CGFloat
    @Binding var position: Int
    @ObservedObject var sync: PPTSlideSyncMonitor
    @State private var lines: [FocusedCueReader.Line] = []

    var body: some View {
        VStack(spacing: 8) {
            if lines.indices.contains(position) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(lines[position].text)
                            .font(.system(size: size, weight: .semibold))
                            .lineSpacing(4)
                        if lines.indices.contains(position + 1) {
                            Text("다음   \(lines[position + 1].text)")
                                .font(.system(size: size * 0.72))
                                .foregroundStyle(.white.opacity(0.74))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(position)
                .frame(maxHeight: .infinity)
            } else {
                Text("이 페이지에 읽을 문장이 없습니다.").frame(maxHeight: .infinity)
            }
            HStack(spacing: 12) {
                Button {
                    if sync.isEnabled { sync.refreshNow() } else { sync.setEnabled(true) }
                } label: {
                    Label(sync.isEnabled ? (sync.connectedApp == nil ? "PPT 대기" : "PPT 연동 중") : "PPT 연동 켜기",
                          systemImage: "link")
                        .foregroundStyle(sync.isEnabled && sync.connectedApp != nil ? Color.mint : .secondary)
                }
                Spacer()
                if !lines.isEmpty {
                    Button("이전", systemImage: "chevron.left") { position -= 1 }.disabled(position <= 0)
                    Text("\(position + 1) / \(lines.count)").monospacedDigit()
                    Button("다음", systemImage: "chevron.right") { position += 1 }.disabled(position + 1 >= lines.count)
                }
            }
            .font(.system(size: 14, weight: .medium))
        }
        .onChange(of: content.blocks, initial: true) { _, blocks in
            lines = FocusedCueReader.sentences(blocks, filter: filter)
            if position >= lines.count { position = max(0, lines.count - 1) }
        }
    }
}
