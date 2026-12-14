import SwiftUI
import Carbon.HIToolbox

enum OverlayShortcut: UInt32, Hashable {
    case check = 49, shiftSpace = 50
    case left = 123, right = 124, down = 125, up = 126

    func destination(position: Int, count: Int, page: Int, pages: Int) -> (sentence: Int?, page: Int?) {
        switch self {
        case .check: return (nil, nil)
        case .left, .right, .shiftSpace:
            let next = position + (self == .right ? 1 : -1)
            return ((0..<count).contains(next) ? next : nil, nil)
        case .up, .down:
            let next = page + (self == .up ? -1 : 1)
            return (nil, (0..<pages).contains(next) ? next : nil)
        }
    }
}

enum OverlayKeySet {
    case arrows, direct

    var signature: OSType { self == .arrows ? 0x53444355 : 0x53444353 }

    func shortcuts(directActive: Bool) -> [OverlayShortcut] {
        switch self {
        case .arrows: return directActive ? [.up, .down] : [.left, .right, .up, .down]
        case .direct: return [.left, .right, .check, .shiftSpace]
        }
    }

    func direction(code: UInt16, flags: NSEvent.ModifierFlags, directActive: Bool = false) -> OverlayShortcut? {
        if code == kVK_Space && self == .direct {
            let modifiers = flags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
            if modifiers.isEmpty { return .check }
            return modifiers == .shift ? .shiftSpace : nil
        }
        guard flags.intersection([.command, .control, .option, .shift]).isEmpty else { return nil }
        return shortcuts(directActive: directActive).first { $0 != .shiftSpace && $0.rawValue == UInt32(code) }
    }
}

// Only reserve keys while the slide show is frontmost.
// Local events stay with text editors, sheets and the reference search window.
struct OverlayArrowKeys: NSViewRepresentable {
    let slideShowApp: String?
    var keySet: OverlayKeySet = .arrows
    let move: (OverlayShortcut) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(keySet: keySet) }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(on: view)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.move = move
        context.coordinator.slideShowApp = slideShowApp
        context.coordinator.refresh()
    }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.remove() }

    @MainActor final class Coordinator: NSObject {
        var move: ((OverlayShortcut) -> Void)?
        var slideShowApp: String?
        private var local: Any?
        private var handler: EventHandlerRef?
        // Only one overlay owns horizontal arrows at a time, regardless of opening order.
        private static weak var direct: Coordinator?
        private static weak var floating: Coordinator?
        private var keys: [OverlayShortcut: EventHotKeyRef] = [:]
        private var held = Set<OverlayShortcut>()

        let keySet: OverlayKeySet
        private weak var host: NSView?

        init(keySet: OverlayKeySet) { self.keySet = keySet }

        func install(on view: NSView) {
            host = view
            if keySet == .direct { Self.direct = self } else { Self.floating = self }
            local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = event.window ?? NSApp.keyWindow,
                      !(window is NSPanel) || (self.keySet == .direct && window === self.host?.window),
                      NSApp.modalWindow == nil, window.attachedSheet == nil,
                      let arrow = self.keySet.direction(code: event.keyCode, flags: event.modifierFlags, directActive: Self.direct != nil) else { return event }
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
                      let arrow = OverlayShortcut(rawValue: key.id)
                else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                return MainActor.assumeIsolated {
                    let owner = Unmanaged<Coordinator>.fromOpaque(data).takeUnretainedValue()
                    guard key.signature == owner.keySet.signature else { return OSStatus(eventNotHandledErr) }
                    if !pressed { owner.held.remove(arrow) }
                    else if owner.keys[arrow] != nil && owner.held.insert(arrow).inserted { owner.move?(arrow) }
                    return noErr
                }
            }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }

        private var canRegister: Bool {
            guard let slideShowApp, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == slideShowApp,
                  handler != nil, NSApp.modalWindow == nil else { return false }
            return !(NSApp.keyWindow is NSPanel) || (keySet == .direct && NSApp.keyWindow === host?.window)
        }

        @objc func refresh() {
            let directActive = Self.direct?.canRegister == true
            // Relinquish shared keys before the new owner tries to register them.
            if directActive { Self.floating?.updateKeys(directActive: true) }
            Self.direct?.updateKeys(directActive: directActive)
            if !directActive { Self.floating?.updateKeys(directActive: false) }
        }

        private func updateKeys(directActive: Bool) {
            let desired = canRegister ? keySet.shortcuts(directActive: directActive) : []
            for shortcut in keys.keys.filter({ !desired.contains($0) }) {
                if let key = keys.removeValue(forKey: shortcut) { UnregisterEventHotKey(key) }
                held.remove(shortcut)
            }
            for shortcut in desired where keys[shortcut] == nil {
                let id = EventHotKeyID(signature: keySet.signature, id: shortcut.rawValue)
                let code = shortcut == .shiftSpace ? UInt32(kVK_Space) : shortcut.rawValue
                let modifiers = shortcut == .shiftSpace ? UInt32(shiftKey) : 0
                var key: EventHotKeyRef?
                if RegisterEventHotKey(code, modifiers, id, GetApplicationEventTarget(), 0, &key) == noErr,
                   let key { keys[shortcut] = key }
            }
        }

        func remove() {
            if Self.direct === self { Self.direct = nil }
            if Self.floating === self { Self.floating = nil }
            for key in keys.values { UnregisterEventHotKey(key) }
            keys.removeAll()
            held.removeAll()
            refresh()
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
