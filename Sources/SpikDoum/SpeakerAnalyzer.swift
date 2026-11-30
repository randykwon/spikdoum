import AVFoundation
import Foundation

struct SpeakerInterval: Decodable {
    var segment: String
    var start: Double
    var end: Double
    var speaker: Int?
    var confidence: Double
}

/// Runs locally. Audio writes and model work never run on the audio render thread.
final class SpeakerAnalyzer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "SpikDoum.speaker", qos: .userInitiated)
    private let outputQueue = DispatchQueue(label: "SpikDoum.speaker.output")
    private let lock = NSLock()
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var pending = Data()
    private var stopped = false
    private var intervalHandler: ((SpeakerInterval) -> Void)?
    private var statusHandler: ((String) -> Void)?

    var onInterval: ((SpeakerInterval) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return intervalHandler }
        set { lock.lock(); intervalHandler = newValue; lock.unlock() }
    }
    var onStatus: ((String) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return statusHandler }
        set { lock.lock(); statusHandler = newValue; lock.unlock() }
    }

    func start() throws {
        guard let resources = Bundle.main.resourceURL else { throw CaptureError.message("화자 분석 리소스가 없습니다.") }
        let executable = resources.appendingPathComponent("SpeakerWorker/SpeakerWorker")
        let model = resources.appendingPathComponent("speaker.onnx")
        guard FileManager.default.isExecutableFile(atPath: executable.path), FileManager.default.fileExists(atPath: model.path) else {
            throw CaptureError.message("화자 분석 모델이 포함된 앱으로 실행해주세요.")
        }
        let task = Process()
        let stdin = Pipe(), stdout = Pipe()
        task.executableURL = executable
        task.arguments = [model.path]
        task.standardInput = stdin
        task.standardOutput = stdout
        task.standardError = FileHandle.nullDevice
        let writeHandle = stdin.fileHandleForWriting
        let readHandle = stdout.fileHandleForReading
        lock.lock()
        stopped = false
        input = writeHandle
        output = readHandle
        process = task
        lock.unlock()
        readHandle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            self?.outputQueue.async { [weak self] in self?.receive(data) }
        }
        task.terminationHandler = { [weak self] _ in
            self?.emitStatus("화자 분석이 중지되었습니다. STT는 계속 사용할 수 있습니다.")
        }
        try task.run()
        emitStatus("화자 분석 모델 준비 중…")
    }
    func reset(segment: String) {
        queue.async { [weak self] in self?.write(["kind": "reset", "segment": segment]) }
    }
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let data = Data(bytes: channel, count: Int(buffer.frameLength) * MemoryLayout<Float>.size)
        let rate = buffer.format.sampleRate
        queue.async { [weak self] in self?.write(["kind": "audio", "rate": rate, "audio": data.base64EncodedString()]) }
    }
    private func write(_ object: [String: Any]) {
        lock.lock()
        let isStopped = stopped
        let activeInput = input
        lock.unlock()
        guard !isStopped, let activeInput else { return }
        do {
            var data = try JSONSerialization.data(withJSONObject: object)
            data.append(10)
            try activeInput.write(contentsOf: data)
        } catch {
            lock.lock()
            stopped = true
            lock.unlock()
            emitStatus("화자 분석 연결이 종료되었습니다.")
        }
    }
    private func receive(_ data: Data) {
        pending.append(data)
        while let newline = pending.firstIndex(of: 10) {
            let line = Data(pending[..<newline])
            pending.removeSubrange(...newline)
            if let interval = try? JSONDecoder().decode(SpeakerInterval.self, from: line) {
                onInterval?(interval)
            } else if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                if let error = object["error"] as? String { emitStatus("화자 분석 실패: \(error)") }
                else if object["status"] as? String == "ready" { emitStatus("화자 분석 중 · 약 2초 단위 추정") }
            }
        }
    }
    private func emitStatus(_ message: String) {
        onStatus?(message)
    }
    func stop() {
        lock.lock()
        stopped = true
        let activeOutput = output
        let activeProcess = process
        let activeInput = input
        output = nil
        process = nil
        input = nil
        lock.unlock()
        activeOutput?.readabilityHandler = nil
        activeProcess?.terminationHandler = nil
        activeProcess?.terminate()
        // Terminate before closing the input so a blocked pipe write can finish.
        queue.async {
            try? activeInput?.close()
        }
    }
    deinit {
        output?.readabilityHandler = nil
        process?.terminationHandler = nil
        process?.terminate()
        try? input?.close()
    }
}
