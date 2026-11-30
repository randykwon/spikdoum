import Foundation
import AVFoundation

struct AudioClipRecord: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var filename: String
    var startedAt: Date
    var endedAt: Date
    var duration: Double
    var sourceSummary: String
}

enum RecordingStorage {
    static func recordingsRoot(nextTo conversationsFile: URL) -> URL {
        conversationsFile.deletingLastPathComponent().appendingPathComponent("Recordings", isDirectory: true)
    }

    static func conversationFolder(for conversationID: UUID, root: URL) -> URL {
        root.appendingPathComponent(conversationID.uuidString, isDirectory: true)
    }

    static func clipURL(conversationID: UUID, filename: String, root: URL) -> URL {
        conversationFolder(for: conversationID, root: root).appendingPathComponent(filename)
    }
}

/// Records microphone and/or Mac system playback audio into a compact AAC (.m4a) file off the audio render thread.
/// Mixes dual sources into a single time-aligned mono track and finalizes synchronously on stop so clips are never corrupted.
final class ConversationAudioRecorder: @unchecked Sendable {
    enum Source { case mic, system }

    private static let sampleRate: Double = 24000
    private static let canonicalFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!

    private let queue = DispatchQueue(label: "SpikDoum.AudioRecorder", qos: .userInitiated)
    private var active = false
    private var dualSource = false
    private var file: AVAudioFile?
    private var clipID = UUID()
    private var filename = ""
    private var fileURL: URL?
    private var startedAt = Date()
    private var sourceSummary = ""
    private var writtenFrames: Int64 = 0
    private var converters: [Source: (format: AVAudioFormat, converter: AVAudioConverter)] = [:]
    private var micQueue: [Float] = []
    private var micHead = 0
    private var systemQueue: [Float] = []
    private var systemHead = 0

    func start(conversationID: UUID, recordingsRoot: URL, dualSource: Bool, sourceSummary: String) throws {
        var startupError: Error?
        queue.sync {
            self.resetState()
            let folder = RecordingStorage.conversationFolder(for: conversationID, root: recordingsRoot)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let id = UUID()
                let name = "\(id.uuidString).m4a"
                let url = folder.appendingPathComponent(name)
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: Self.sampleRate,
                    AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 64000
                ]
                let audioFile = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                self.file = audioFile
                self.clipID = id
                self.filename = name
                self.fileURL = url
                self.startedAt = Date()
                self.dualSource = dualSource
                self.sourceSummary = sourceSummary
                self.writtenFrames = 0
                self.active = true
            } catch {
                startupError = error
            }
        }
        if let startupError { throw startupError }
    }

    func append(_ buffer: AVAudioPCMBuffer, source: Source) {
        guard let copy = AudioBufferUtilities.copy(buffer) else { return }
        queue.async { [weak self] in
            self?.consume(copy, source: source)
        }
    }

    func stopAndFinalize() -> AudioClipRecord? {
        queue.sync {
            guard active else { return nil }
            active = false
            if dualSource {
                flushDual(drainAll: true)
            }
            let frames = writtenFrames
            let url = fileURL
            let id = clipID
            let name = filename
            let start = startedAt
            let summary = sourceSummary
            // Closing AVAudioFile flushes the AAC encoder and writes the MP4 moov atom.
            file = nil
            resetState()

            let duration = Double(frames) / Self.sampleRate
            guard duration >= 0.25, let url, FileManager.default.fileExists(atPath: url.path) else {
                if let url { try? FileManager.default.removeItem(at: url) }
                return nil
            }
            return AudioClipRecord(
                id: id,
                filename: name,
                startedAt: start,
                endedAt: start.addingTimeInterval(duration),
                duration: duration,
                sourceSummary: summary
            )
        }
    }

    private func consume(_ buffer: AVAudioPCMBuffer, source: Source) {
        guard active, file != nil else { return }
        guard let samples = convertToMono(buffer, source: source), !samples.isEmpty else { return }

        if !dualSource {
            padGapIfNeeded(beforeAdding: samples.count)
            writeSamples(samples)
        } else {
            let pendingCount = max(micQueue.count - micHead, systemQueue.count - systemHead)
            if pendingCount == 0 {
                padGapIfNeeded(beforeAdding: samples.count)
            }
            if source == .mic { micQueue.append(contentsOf: samples) }
            else { systemQueue.append(contentsOf: samples) }
            flushDual(drainAll: false)
        }
    }

    private func padGapIfNeeded(beforeAdding incomingCount: Int) {
        let elapsed = Date().timeIntervalSince(startedAt)
        let expectedFrames = Int64(elapsed * Self.sampleRate)
        let gap = expectedFrames - writtenFrames - Int64(incomingCount)
        // Pad gaps > 200ms (e.g. paused media or device switch) up to 30s so audio stays wall-clock aligned with events.
        let minGap = Int64(Self.sampleRate * 0.20)
        let maxPad = Int64(Self.sampleRate * 30.0)
        guard gap >= minGap else { return }
        var remaining = Int(min(gap, maxPad))
        let silenceChunk = [Float](repeating: 0, count: 4096)
        while remaining > 0 {
            let chunk = min(remaining, silenceChunk.count)
            writeSamples(Array(silenceChunk.prefix(chunk)))
            remaining -= chunk
        }
    }

    private func flushDual(drainAll: Bool) {
        let micAvailable = micQueue.count - micHead
        let sysAvailable = systemQueue.count - systemHead
        let overlap = min(micAvailable, sysAvailable)
        if overlap > 0 {
            var mixed = [Float]()
            mixed.reserveCapacity(overlap)
            for i in 0..<overlap {
                let value = (micQueue[micHead + i] + systemQueue[systemHead + i]) * 0.85
                mixed.append(max(-1.0, min(1.0, value)))
            }
            micHead += overlap
            systemHead += overlap
            writeSamples(mixed)
        }
        let maxLead = drainAll ? 0 : Int(Self.sampleRate * 0.15)
        let micRemaining = micQueue.count - micHead
        if micRemaining > maxLead {
            let count = micRemaining - maxLead
            writeSamples(Array(micQueue[micHead..<(micHead + count)]))
            micHead += count
        }
        let sysRemaining = systemQueue.count - systemHead
        if sysRemaining > maxLead {
            let count = sysRemaining - maxLead
            writeSamples(Array(systemQueue[systemHead..<(systemHead + count)]))
            systemHead += count
        }
        compactQueuesIfNeeded()
    }

    private func compactQueuesIfNeeded() {
        if micHead >= micQueue.count {
            micQueue.removeAll(keepingCapacity: true)
            micHead = 0
        } else if micHead >= 16384 {
            micQueue.removeFirst(micHead)
            micHead = 0
        }
        if systemHead >= systemQueue.count {
            systemQueue.removeAll(keepingCapacity: true)
            systemHead = 0
        } else if systemHead >= 16384 {
            systemQueue.removeFirst(systemHead)
            systemHead = 0
        }
    }

    private func convertToMono(_ buffer: AVAudioPCMBuffer, source: Source) -> [Float]? {
        var entry = converters[source]
        let samples = AudioBufferUtilities.convertToMonoFloat(buffer, targetFormat: Self.canonicalFormat, cached: &entry)
        converters[source] = entry
        return samples
    }

    private func writeSamples(_ samples: [Float]) {
        guard let file, !samples.isEmpty else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: Self.canonicalFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let destination = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress {
                memcpy(destination, base, samples.count * MemoryLayout<Float>.size)
            }
        }
        do {
            try file.write(from: buffer)
            writtenFrames += Int64(samples.count)
        } catch {
            // Do not crash live STT if disk fills up; stop recording quietly.
            active = false
        }
    }

    private func resetState() {
        file = nil
        fileURL = nil
        converters.removeAll()
        micQueue.removeAll()
        micHead = 0
        systemQueue.removeAll()
        systemHead = 0
        writtenFrames = 0
    }
}
