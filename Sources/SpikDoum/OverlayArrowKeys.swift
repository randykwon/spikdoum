import SwiftUI
import Carbon.HIToolbox

enum OverlayArrow: UInt32, CaseIterable {
    case left = 123, right = 124, down = 125, up = 126

    func destination(position: Int, count: Int, page: Int, pages: Int) -> (sentence: Int?, page: Int?) {
        switch self {
        case .left, .right:
            let next = position + (self == .left ? -1 : 1)
            return ((0..<count).contains(next) ? next : nil, nil)
        case .up, .down:
            let next = page + (self == .up ? -1 : 1)
            return (nil, (0..<pages).contains(next) ? next : nil)
        }
    }
}

private let overlaySignature: OSType = 0x53444355

// Only reserve the four unmodified keys while the linked slide show is frontmost.
// Local events stay with text editors, sheets and the reference search window.
struct OverlayArrowKeys: NSViewRepresentable {
    let slideShowApp: String?
    let move: (OverlayArrow) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        context.coordinator.install()
        return NSView()
    }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.move = move
        context.coordinator.slideShowApp = slideShowApp
        context.coordinator.refresh()
    }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.remove() }

    @MainActor final class Coordinator: NSObject {
        var move: ((OverlayArrow) -> Void)?
        var slideShowApp: String?
        private var local: Any?
        private var handler: EventHandlerRef?
        private var keys: [EventHotKeyRef] = []
        private var held = Set<OverlayArrow>()

        func install() {
            local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = event.window ?? NSApp.keyWindow,
                      !(window is NSPanel), NSApp.modalWindow == nil, window.attachedSheet == nil,
                      event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                      let arrow = OverlayArrow(rawValue: UInt32(event.keyCode)) else { return event }
                let responder = window.firstResponder
                if let editor = responder as? NSTextView, editor.isEditable { return event }
                if let field = responder as? NSTextField, field.isEditable { return event }
                if let control = responder as? NSControl, control.currentEditor() != nil { return event }
                if let input = responder as? NSTextInputClient, input.hasMarkedText() { return event }
                if !event.isARepeat { self.move?(arrow) }
                return nil
            }
            let workspace = NSWorkspace.shared.notificationCenter
            workspace.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didActivateApplicationNotification, object: nil)
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
            }
            var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
            InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
                guard let event, let data else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                      key.signature == overlaySignature, let arrow = OverlayArrow(rawValue: key.id)
                else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                MainActor.assumeIsolated {
                    let owner = Unmanaged<Coordinator>.fromOpaque(data).takeUnretainedValue()
                    if !pressed { owner.held.remove(arrow) }
                    else if !owner.keys.isEmpty && owner.held.insert(arrow).inserted { owner.move?(arrow) }
                }
                return noErr
            }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }

        @objc func refresh() {
            let active = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            guard let slideShowApp, active == slideShowApp, handler != nil,
                  !(NSApp.keyWindow is NSPanel), NSApp.modalWindow == nil else {
                releaseKeys()
                return
            }
            guard keys.isEmpty else { return }
            for arrow in OverlayArrow.allCases {
                let id = EventHotKeyID(signature: overlaySignature, id: arrow.rawValue)
                var key: EventHotKeyRef?
                guard RegisterEventHotKey(arrow.rawValue, 0, id, GetApplicationEventTarget(), 0, &key) == noErr,
                      let key else { releaseKeys(); return }
                keys.append(key)
            }
        }

        private func releaseKeys() {
            for key in keys { UnregisterEventHotKey(key) }
            keys.removeAll()
            held.removeAll()
        }

        func remove() {
            releaseKeys()
            if let handler { RemoveEventHandler(handler) }
            handler = nil
            if let local { NSEvent.removeMonitor(local) }
            local = nil
            NotificationCenter.default.removeObserver(self)
            NSWorkspace.shared.notificationCenter.removeObserver(self)
            move = nil
        }
    }
}
