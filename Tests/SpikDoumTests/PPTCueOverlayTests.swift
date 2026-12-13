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
