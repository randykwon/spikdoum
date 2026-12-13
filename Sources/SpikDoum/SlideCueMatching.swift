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

    @MainActor
    static func items(card: PresentationCueCard, content: CueCardFormattedContent,
                      filter: CueCardLanguageFilter) -> [Self] {
        let lines = FocusedCueReader.sentences(content.blocks, filter: filter)
        var occurrences: [String: Int] = [:]
        return lines.map { line in
            let fingerprint = PresentationSession.notesFingerprint("\(card.title)\n\(line.text)")
            let ordinal = occurrences[fingerprint, default: 0]
            occurrences[fingerprint] = ordinal + 1
            return Self(id: "\(card.id)-\(fingerprint)-\(ordinal)", text: line.text, hint: line.hint)
        }
    }
}

enum SlidePinLayout {
    static func screenFrame(_ frame: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    // Number from left to right, filling the top half before the bottom half.
    static func edgeSlots(count: Int, frame: CGRect, occupied: [CGRect]) -> [CGRect] {
        guard count > 0, frame.width >= 44, frame.height >= 44 else { return [] }
        let columns = Int((frame.width - 10) / 34)
        let rows = Int((frame.height - 10) / 34)
        let x0 = frame.midX - CGFloat(columns - 1) * 17 - 14
        func slots(top: Bool, limit: Int) -> [CGRect] {
            var result: [CGRect] = []
            for row in 0..<(top ? (rows + 1) / 2 : rows / 2) {
                guard result.count < limit else { break }
                let y = top ? frame.maxY - 36 - CGFloat(row * 34) : frame.minY + 8 + CGFloat(row * 34)
                let available = (0..<columns).compactMap { column -> CGRect? in
                    let rect = CGRect(x: x0 + CGFloat(column * 34), y: y, width: 28, height: 28)
                    return occupied.contains { $0.intersects(rect.insetBy(dx: -2, dy: -2)) } ? nil : rect
                }
                let n = min(available.count, limit - result.count)
                let start = (available.count - n) / 2
                result += available[start..<(start + n)]
            }
            return result
        }
        var top = slots(top: true, limit: (count + 1) / 2)
        let bottom = slots(top: false, limit: count - top.count)
        if top.count + bottom.count < count {
            top = slots(top: true, limit: count - bottom.count)
        }
        return top + bottom.sorted { $0.minY == $1.minY ? $0.minX < $1.minX : $0.minY > $1.minY }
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
actor SlideCueRecognizer {
    static let shared = SlideCueRecognizer()

    func match(_ scripts: [String], image: CGImage) throws -> [Int: SlideTextRegion] {
        try Task.checkCancellation()
        let regions = try SlideTextRegion.recognize(image)
        try Task.checkCancellation()
        return SlideTextRegion.match(scripts, regions: regions)
    }
}
