import SwiftUI

/// Dedicated ultra-lightweight observable clock for Presentation Mode's 1-second timer.
/// Updating this store redraws ONLY the tiny countdown/pace-bar leaf views instead of mutating
/// `AppModel.conversations` every second and invalidating the entire window & all presentation panels.
@MainActor
final class PresentationClockStore: ObservableObject {
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var sectionElapsed: [String: TimeInterval] = [:]
    @Published var isRunning: Bool = false

    func sync(from session: PresentationSession, running: Bool) {
        if elapsedSeconds != session.elapsedSeconds {
            elapsedSeconds = session.elapsedSeconds
        }
        if sectionElapsed != session.sectionElapsed {
            sectionElapsed = session.sectionElapsed
        }
        if isRunning != running {
            isRunning = running
        }
    }

    func tick(activeCardID: String?) {
        elapsedSeconds += 1
        if let activeCardID {
            sectionElapsed[activeCardID, default: 0] += 1
        }
    }

    func reset() {
        if elapsedSeconds != 0 { elapsedSeconds = 0 }
        if !sectionElapsed.isEmpty { sectionElapsed = [:] }
    }
}
