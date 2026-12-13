import AppKit
import SwiftUI

private final class ReferenceSearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class FloatingCueReferences {
    private var panel: NSPanel?
    private let frameName = "PPTFloatingReferencesV1"

    static func makePanel() -> NSPanel {
        let window = ReferenceSearchPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 510),
                                          styleMask: [.borderless, .resizable, .nonactivatingPanel],
                                          backing: .buffered, defer: false)
        PPTCueOverlay.configure(window)
        window.minSize = NSSize(width: 310, height: 245)
        window.isMovableByWindowBackground = false
        return window
    }

    func show(model: AppModel, kind: CueReferencePanel.Kind? = nil, query: String = "") {
        if let panel, kind == nil {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        let window = panel ?? Self.makePanel()
        let reader = ReferenceReader(model: model, initialKind: kind ?? .questions, initialQuery: query,
                                     close: { [weak self] in self?.close() })
        let host = NSHostingView(rootView: reader)
        host.sizingOptions = []
        window.contentView = host
        if panel == nil, !window.setFrameUsingName(frameName) ||
            !NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: window.frame.midX, y: window.frame.maxY - 20)) }) {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let bounds = screen?.visibleFrame {
                window.setFrameTopLeftPoint(NSPoint(x: bounds.maxX - window.frame.width - 12, y: bounds.maxY - 16))
            }
        }
        panel = window
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.saveFrame(usingName: frameName)
        panel?.close()
        panel = nil
    }
}

private struct ReferenceReader: View {
    @ObservedObject var model: AppModel
    @State private var kind: CueReferencePanel.Kind?
    let initialQuery: String
    let close: () -> Void

    init(model: AppModel, initialKind: CueReferencePanel.Kind, initialQuery: String, close: @escaping () -> Void) {
        self.model = model
        _kind = State(initialValue: initialKind)
        self.initialQuery = initialQuery
        self.close = close
    }

    var body: some View {
        let session = model.activePresentation
        let count = model.presentationRenderCache.cards(for: session.notesMarkdown).count
        CueReferencePanel(cache: model.presentationRenderCache, markdown: session.notesMarkdown,
                          current: min(max(0, session.activeCardIndex), max(0, count - 1)),
                          selection: $kind, query: initialQuery)
            .environment(\.colorScheme, .dark)
            .allowsWindowActivationEvents()
            .onChange(of: kind) { _, value in
                if value == nil { close() }
            }
    }
}
