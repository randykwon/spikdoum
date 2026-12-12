import Foundation
import Translation

@MainActor
final class AppleSentenceTranslator {
    private var sessions: [String: TranslationSession] = [:]

    func reset() { sessions.removeAll() }

    func translate(_ text: String, sourceCode: String, targetCode: String) async throws -> String {
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)
        let key = "\(sourceCode)->\(targetCode)"
        if let cached = sessions[key] {
            do { return try await cached.translate(text).targetText }
            catch { sessions[key] = nil }
        }
        try Task.checkCancellation()
        if #available(macOS 26.4, *) {
            let korean = sourceCode == "ko" || targetCode == "ko"
            let strategies: [TranslationSession.Strategy] = korean ? [.highFidelity, .lowLatency] : [.lowLatency, .highFidelity]
            for strategy in strategies {
                let availability = LanguageAvailability(preferredStrategy: strategy)
                guard await availability.status(from: source, to: target) == .installed else { continue }
                try Task.checkCancellation()
                let session = TranslationSession(installedSource: source, target: target, preferredStrategy: strategy)
                do {
                    let output = try await session.translate(text).targetText
                    try Task.checkCancellation()
                    sessions[key] = session
                    return output
                } catch { try Task.checkCancellation() }
            }
        }
        // The system default also covers older macOS and models installed during the check.
        try Task.checkCancellation()
        let session = TranslationSession(installedSource: source, target: target)
        let output = try await session.translate(text).targetText
        try Task.checkCancellation()
        sessions[key] = session
        return output
    }
}
