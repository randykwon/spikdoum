import Foundation
import Vision

struct SlideTextRegion: Sendable, Equatable {
    let text: String
    // Normalized coordinates, origin at the bottom left of the captured window.
    let box: CGRect

    static func recognize(_ image: CGImage) throws -> [Self] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ko-KR", "en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first,
                  candidate.confidence >= 0.4 else { return nil }
            return Self(text: candidate.string, box: observation.boundingBox)
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(CueCardSpeechTracker.extractCueKeywords(from: text).map(\.normalized))
    }

    static func match(_ scripts: [String], regions: [Self]) -> [Int: Self] {
        let labels = regions.map { words($0.text) }
        var result: [Int: Self] = [:]
        for (index, script) in scripts.enumerated() {
            let terms = words(script)
            guard !terms.isEmpty else { continue }
            var best = 0.0
            var second = 0.0
            var candidate: Self?
            for (row, tokens) in labels.enumerated() {
                let common = terms.intersection(tokens)
                guard !common.isEmpty else { continue }
                let coverage = Double(common.count) / Double(tokens.count)
                // Short, ambiguous labels and lone numbers require a manual pin.
                let distinctive = tokens.count == 1 && common.contains { $0.count >= 5 && $0.contains(where: \.isLetter) }
                guard coverage >= 0.5, common.count >= 2 || distinctive else { continue }
                let score = Double(common.count) + coverage
                if score > best {
                    second = best
                    best = score
                    candidate = regions[row]
                } else {
                    second = max(second, score)
                }
            }
            if best - second > 0.15 { result[index] = candidate }
        }
        return result
    }
}

struct SlideCueItem: Identifiable, Equatable {
    let id: String
    let text: String
    let hint: String?
    // Keep the original paragraph hint for OCR and use sentence-level text for display.
    var koreanText: String? = nil

    @MainActor
    static func items(card: PresentationCueCard, content: CueCardFormattedContent,
                      filter: CueCardLanguageFilter) -> [Self] {
        let lines = FocusedCueReader.sentences(content.blocks, filter: filter)
        let notes = filter == .english ? OverlayKoreanNotes(blocks: content.blocks, lines: lines) : nil
        var occurrences: [String: Int] = [:]
        return lines.enumerated().map { index, line in
            let fingerprint = PresentationSession.notesFingerprint("\(card.title)\n\(line.text)")
            let ordinal = occurrences[fingerprint, default: 0]
            occurrences[fingerprint] = ordinal + 1
            var item = Self(id: "\(card.id)-\(fingerprint)-\(ordinal)", text: line.text, hint: line.hint)
            if let notes, notes.sentences.indices.contains(notes.anchors[index]) {
                let start = notes.anchors[index]
                // Include any extra Korean sentences belonging to the same paired paragraph.
                let next = notes.anchors.indices.contains(index + 1) ? notes.anchors[index + 1] : notes.sentences.count
                let end = notes.paired ? min(notes.sentences.count, max(start + 1, next)) : start + 1
                item.koreanText = notes.sentences[start..<end].joined(separator: " ")
            }
            return item
        }
    }
}

enum SlidePinLayout {
    static func screenFrame(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    static func textRect(_ box: CGRect, in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX + box.minX * frame.width, y: frame.minY + box.minY * frame.height,
               width: box.width * frame.width, height: box.height * frame.height)
    }

    // Vision and AppKit both use a bottom-left origin. Keep the badge outside
    // the highlight and slide it along the lower edge before trying other sides.
    static func automaticPin(below target: CGRect, frame: CGRect, occupied: [CGRect]) -> CGRect? {
        guard frame.width >= 28, frame.height >= 28 else { return nil }
        func candidate(_ x: CGFloat, _ y: CGFloat) -> CGRect? {
            let rect = CGRect(x: x, y: y, width: 28, height: 28)
            let padded = rect.insetBy(dx: -3, dy: -3)
            guard frame.contains(rect), !padded.intersects(target),
                  !occupied.contains(where: { $0.intersects(padded) }) else { return nil }
            return rect
        }
        let center = min(max(target.midX - 14, frame.minX), frame.maxX - 28)
        let below = target.minY - 34
        func row(_ y: CGFloat) -> CGRect? {
            guard y >= frame.minY, y + 28 <= frame.maxY else { return nil }
            if let rect = candidate(center, y) { return rect }
            for offset in stride(from: CGFloat(6), through: target.width / 2 + 36, by: 6) {
                if let rect = candidate(center - offset, y) ?? candidate(center + offset, y) { return rect }
            }
            return nil
        }
        if let rect = row(below) { return rect }
        let sideY = min(max(target.midY - 14, frame.minY), frame.maxY - 28)
        if let rect = candidate(target.minX - 34, sideY) ?? candidate(target.maxX + 6, sideY) { return rect }
        return row(target.maxY + 6)
    }

    static func nextPageButton(beside badge: CGRect, frame: CGRect, occupied: [CGRect], text: [CGRect]) -> CGRect? {
        let width: CGFloat = 112, height: CGFloat = 32
        guard frame.width >= width, frame.height >= height else { return nil }
        let x = min(max(frame.minX, badge.midX - width / 2), frame.maxX - width)
        let y = min(max(frame.minY, badge.midY - height / 2), frame.maxY - height)
        var fallback: CGRect?
        for gap in stride(from: CGFloat(6), through: 150, by: 36) {
            let origins = [
                CGPoint(x: badge.maxX + gap, y: y), CGPoint(x: badge.minX - width - gap, y: y),
                CGPoint(x: x, y: badge.minY - height - gap), CGPoint(x: x, y: badge.maxY + gap)
            ]
            for origin in origins {
                let rect = CGRect(origin: origin, size: CGSize(width: width, height: height))
                let padded = rect.insetBy(dx: -2, dy: -2)
                guard frame.contains(rect), !occupied.contains(where: { $0.intersects(padded) }) else { continue }
                if !text.contains(where: { $0.intersects(padded) }) { return rect }
                if fallback == nil { fallback = rect }
            }
        }
        return fallback
    }

    // Place unmatched cues in reading order, skipping pins and the control panel.
    static func edgeSlots(count: Int, frame: CGRect, occupied: [CGRect]) -> [CGRect] {
        guard count > 0, frame.width >= 44, frame.height >= 44 else { return [] }
        var result: [CGRect] = []
        for y in stride(from: frame.maxY - 36, through: frame.minY + 8, by: -34) {
            for x in stride(from: frame.minX + 8, through: frame.maxX - 36, by: 34) {
                let rect = CGRect(x: x, y: y, width: 28, height: 28)
                if occupied.contains(where: { $0.intersects(rect.insetBy(dx: -2, dy: -2)) }) { continue }
                result.append(rect)
                if result.count == count { return result }
            }
        }
        return result
    }

    static func normalizedCenter(_ center: CGPoint, in frame: CGRect) -> CGPoint {
        guard frame.width >= 28, frame.height >= 28 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(max(center.x - frame.minX, 14), frame.width - 14) / frame.width,
                       y: min(max(center.y - frame.minY, 14), frame.height - 14) / frame.height)
    }

    static func pin(_ point: CGPoint, frame: CGRect, occupied: [CGRect]) -> CGRect {
        let side: CGFloat = 28
        let x = min(max(frame.minX, frame.minX + point.x * frame.width - side/2), frame.maxX - side)
        let y = min(max(frame.minY, frame.minY + point.y * frame.height - side/2), frame.maxY - side)
        for step in 0...occupied.count {
            for sign in [1.0, -1.0] {
                let rect = CGRect(x: x, y: y + CGFloat(step) * 30 * sign, width: side, height: side)
                if frame.contains(rect), !occupied.contains(where: { $0.intersects(rect) }) { return rect }
            }
        }
        return CGRect(x: x, y: y, width: side, height: side)
    }
}

// Keep expensive first-use Vision work off the main actor. A page change discards stale requests.
struct SlideCueRecognition: Sendable {
    var matches: [Int: SlideTextRegion] = [:]
    var textBoxes: [CGRect] = []
}

actor SlideCueRecognizer {
    static let shared = SlideCueRecognizer()

    func match(_ scripts: [String], image: CGImage) throws -> SlideCueRecognition {
        try Task.checkCancellation()
        let regions = try SlideTextRegion.recognize(image)
        try Task.checkCancellation()
        return SlideCueRecognition(matches: SlideTextRegion.match(scripts, regions: regions),
                                   textBoxes: regions.map(\.box))
    }
}

// Reuse manual positions when the same file is opened in another presentation.
// Keep only normalized positions and opaque cue IDs, never slide text or images.
struct SlideCuePinStore {
    let defaults: UserDefaults
    private let key: String?

    init(path: String?, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = path.flatMap { $0.isEmpty ? nil : "slideCuePins.v1." + PresentationSession.notesFingerprint($0) }
    }

    func restore(sessionPins: [String: CGPoint]?) -> [String: CGPoint] {
        guard let key, let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode([String: CGPoint].self, from: data) else {
            return sessionPins ?? [:]
        }
        return stored
    }

    func save(_ pins: [String: CGPoint]) {
        guard let key, let data = try? JSONEncoder().encode(pins) else { return }
        defaults.set(data, forKey: key)
    }
}
