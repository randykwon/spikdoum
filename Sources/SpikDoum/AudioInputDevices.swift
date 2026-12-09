import Foundation
import CoreAudio
import AudioToolbox
import AVFoundation
import ObjCExceptionCatcher

struct AudioInputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

enum AudioInputDevices {
    static func list(scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeInput) throws -> [AudioInputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size))
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard !ids.isEmpty else { return [] }
        let status = ids.withUnsafeMutableBytes { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!) }
        try check(status)
        return ids.compactMap { id in
            guard hasChannels(id, scope: scope), let uid = string(id, selector: kAudioDevicePropertyDeviceUID) else { return nil }
            return AudioInputDevice(id: id, uid: uid, name: string(id, selector: kAudioObjectPropertyName) ?? "입력 장치 \(id)")
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func effectiveSelection(preferredUID: String, available: [AudioInputDevice]) -> (uid: String, fellBackToDefault: Bool) {
        guard !preferredUID.isEmpty else { return ("", false) }
        if available.contains(where: { $0.uid == preferredUID }) { return (preferredUID, false) }
        return available.isEmpty ? (preferredUID, false) : ("", true)
    }

    enum LiveInputDeviceAction: Equatable, Sendable {
        case none
        case reconnect(deviceID: AudioDeviceID, reason: String)
        case fallbackToDefault(fallbackName: String?)
    }

    /// Evaluates whether a live capture session should immediately reconnect or fall back when
    /// macOS default input changes, a device re-enumerates with a new `AudioDeviceID`, or a selected mic disconnects.
    static func evaluateLiveDeviceChange(
        isListening: Bool,
        systemAudioOnly: Bool,
        selectedUID: String,
        availableDevices: [AudioInputDevice],
        resolvedDeviceID: AudioDeviceID?,
        defaultDeviceID: AudioDeviceID?,
        activeCaptureDeviceID: AudioDeviceID?,
        missingPolls: Int
    ) -> LiveInputDeviceAction {
        guard isListening, !systemAudioOnly else { return .none }
        if !selectedUID.isEmpty && !availableDevices.contains(where: { $0.uid == selectedUID }) {
            if missingPolls >= 2 && !availableDevices.isEmpty {
                let fallbackName = defaultDeviceID.flatMap { id in availableDevices.first(where: { $0.id == id })?.name }
                    ?? availableDevices.first?.name
                return .fallbackToDefault(fallbackName: fallbackName)
            }
            return .none
        }
        if let resolvedDeviceID,
           resolvedDeviceID != kAudioObjectUnknown,
           let activeCaptureDeviceID,
           activeCaptureDeviceID != kAudioObjectUnknown,
           resolvedDeviceID != activeCaptureDeviceID {
            let deviceName = availableDevices.first(where: { $0.id == resolvedDeviceID })?.name ?? "새 마이크"
            let reason = selectedUID.isEmpty
                ? "시스템 기본 마이크가 ‘\(deviceName)’(으)로 변경되어 즉시 적용합니다."
                : "입력 마이크 ‘\(deviceName)’ 연결이 갱신되어 즉시 재연결합니다."
            return .reconnect(deviceID: resolvedDeviceID, reason: reason)
        }
        return .none
    }
    static func resolve(uid: String) throws -> AudioDeviceID {
        if !uid.isEmpty {
            guard let device = try list().first(where: { $0.uid == uid }) else { throw CaptureError.message("선택한 입력 디바이스가 연결되어 있지 않습니다. 장치를 다시 선택해주세요.") }
            return device.id
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id))
        guard id != kAudioObjectUnknown else { throw CaptureError.message("기본 입력 디바이스가 없습니다.") }
        return id
    }
    static func isValidAudioFormat(_ format: AVAudioFormat) -> Bool {
        format.sampleRate.isFinite && format.sampleRate > 0 && format.channelCount > 0 && format.channelCount <= 64
    }

    static func configuredEngine(uid: String) throws -> (engine: AVAudioEngine, format: AVAudioFormat, deviceID: AudioDeviceID) {
        var id = try resolve(uid: uid)
        var engineResult: AVAudioEngine?
        var formatResult: AVAudioFormat?
        var swiftError: Error?
        var objcError: NSError?

        let ok = SpikDoumTryObjC({
            let engine = AVAudioEngine()
            let input = engine.inputNode
            guard let unit = input.audioUnit else {
                swiftError = CaptureError.message("오디오 입력 장치 초기화 실패")
                return
            }
            let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout.size(ofValue: id)))
            guard status == noErr else {
                swiftError = CaptureError.message("입력 디바이스 연결 실패 (\(status))")
                return
            }
            let outputFormat = input.outputFormat(forBus: 0)
            let inputFormat = input.inputFormat(forBus: 0)
            let chosenFormat = isValidAudioFormat(outputFormat) ? outputFormat : inputFormat
            guard isValidAudioFormat(chosenFormat), isValidAudioFormat(inputFormat) else {
                swiftError = CaptureError.message("사용 가능한 마이크 형식이 준비되지 않았습니다. 잠시 후 다시 시도해주세요.")
                return
            }
            engineResult = engine
            formatResult = chosenFormat
        }, &objcError)

        if !ok {
            let reason = objcError?.localizedDescription ?? "오디오 입력 초기화 예외"
            throw CaptureError.message("마이크 초기화 실패: \(reason)")
        }
        if let swiftError { throw swiftError }
        guard let engine = engineResult, let format = formatResult else {
            throw CaptureError.message("사용 가능한 마이크가 없습니다.")
        }
        return (engine, format, id)
    }

    /// Safely installs an `AVAudioNode` tap inside an Objective-C `@try / @catch` guard so CoreAudio/AVFAudio
    /// format-change or device-disconnect `NSException`s can never unwind through Swift Concurrency and crash the app.
    /// Passes `format: nil` by default so AVAudioEngine uses the node's live hardware format cleanly.
    static func safeInstallTap(
        on input: AVAudioNode,
        bus: AVAudioNodeBus = 0,
        bufferSize: AVAudioFrameCount = 512,
        format: AVAudioFormat? = nil,
        block: @escaping AVAudioNodeTapBlock
    ) throws {
        var objcError: NSError?
        let ok = SpikDoumTryObjC({
            input.removeTap(onBus: bus)
            input.installTap(onBus: bus, bufferSize: bufferSize, format: format, block: block)
        }, &objcError)
        if !ok {
            let reason = objcError?.localizedDescription ?? "AVAudioNode installTap 예외"
            throw CaptureError.message("마이크 오디오 탭 설치 실패: \(reason)")
        }
    }

    /// Safely prepares and starts an `AVAudioEngine`, converting any Objective-C `NSException` into a Swift `Error`.
    static func safeStartEngine(_ engine: AVAudioEngine) throws {
        var swiftError: Error?
        var objcError: NSError?
        let ok = SpikDoumTryObjC({
            engine.prepare()
            do {
                try engine.start()
            } catch {
                swiftError = error
            }
        }, &objcError)
        if !ok {
            let reason = objcError?.localizedDescription ?? "AVAudioEngine start 예외"
            throw CaptureError.message("마이크 오디오 엔진 시작 실패: \(reason)")
        }
        if let swiftError { throw swiftError }
    }

    /// Safely stops an `AVAudioEngine` and removes bus 0 tap without ever throwing an Objective-C `NSException`.
    static func safeStopEngine(_ engine: AVAudioEngine?, removeTap: Bool = true) {
        guard let engine else { return }
        var ignoredError: NSError?
        _ = SpikDoumTryObjC({
            if removeTap {
                engine.inputNode.removeTap(onBus: 0)
            }
            engine.stop()
        }, &ignoredError)
    }

    static func currentInputDeviceID(of engine: AVAudioEngine) -> AudioDeviceID? {
        var result: AudioDeviceID? = nil
        var ignoredError: NSError?
        _ = SpikDoumTryObjC({
            guard let unit = engine.inputNode.audioUnit else { return }
            var deviceID: AudioDeviceID = 0
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            let status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &deviceID, &size)
            if status == noErr, deviceID != kAudioObjectUnknown {
                result = deviceID
            }
        }, &ignoredError)
        return result
    }

    struct MicRouteHealthSnapshot: Equatable, Sendable {
        let isRunning: Bool
        let expectedSampleRate: Double
        let currentSampleRate: Double
        let expectedChannelCount: AVAudioChannelCount
        let currentChannelCount: AVAudioChannelCount
        let expectedDeviceID: AudioDeviceID
        let currentDeviceID: AudioDeviceID?
        let explicitDeviceSelected: Bool
        let lastBufferAt: Date
        let isMuted: Bool
        let startedAt: Date
    }

    static func routeSnapshot(
        engine: AVAudioEngine,
        expectedFormat: AVAudioFormat,
        expectedDeviceID: AudioDeviceID,
        explicitDeviceSelected: Bool,
        lastBufferAt: Date,
        isMuted: Bool,
        startedAt: Date
    ) -> MicRouteHealthSnapshot {
        var currentSampleRate: Double = 0
        var currentChannelCount: AVAudioChannelCount = 0
        var isRunning = false
        var ignoredError: NSError?
        _ = SpikDoumTryObjC({
            let currentFormat = engine.inputNode.outputFormat(forBus: 0)
            currentSampleRate = currentFormat.sampleRate
            currentChannelCount = currentFormat.channelCount
            isRunning = engine.isRunning
        }, &ignoredError)
        return MicRouteHealthSnapshot(
            isRunning: isRunning,
            expectedSampleRate: expectedFormat.sampleRate,
            currentSampleRate: currentSampleRate,
            expectedChannelCount: expectedFormat.channelCount,
            currentChannelCount: currentChannelCount,
            expectedDeviceID: expectedDeviceID,
            currentDeviceID: currentInputDeviceID(of: engine),
            explicitDeviceSelected: explicitDeviceSelected,
            lastBufferAt: lastBufferAt,
            isMuted: isMuted,
            startedAt: startedAt
        )
    }

    /// Detects silent CoreAudio tap stalls, Bluetooth sample-rate switches (e.g. 24kHz <-> 8kHz),
    /// and AUHAL aggregate device hijacks even when `engine.isRunning` still reports `true`.
    static func needsRouteReconnect(
        _ snapshot: MicRouteHealthSnapshot,
        now: Date = Date(),
        maxStallSeconds: TimeInterval = 1.2
    ) -> Bool {
        if !snapshot.isRunning { return true }
        if snapshot.currentSampleRate <= 0 || snapshot.currentChannelCount == 0 { return true }
        if abs(snapshot.currentSampleRate - snapshot.expectedSampleRate) > 1.0 { return true }
        if snapshot.currentChannelCount != snapshot.expectedChannelCount { return true }
        if snapshot.explicitDeviceSelected,
           let currentID = snapshot.currentDeviceID,
           currentID != 0,
           snapshot.expectedDeviceID != 0,
           currentID != snapshot.expectedDeviceID {
            return true
        }
        if !snapshot.isMuted,
           now.timeIntervalSince(snapshot.startedAt) >= maxStallSeconds,
           now.timeIntervalSince(snapshot.lastBufferAt) >= maxStallSeconds {
            return true
        }
        return false
    }
    private static func string(_ id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
    private static func hasChannels(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size >= MemoryLayout<AudioBufferList>.size else { return false }
        let storage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, storage) == noErr else { return false }
        return UnsafeMutableAudioBufferListPointer(storage.assumingMemoryBound(to: AudioBufferList.self)).contains { $0.mNumberChannels > 0 }
    }
    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw CaptureError.message("입력 디바이스 조회 실패 (\(status))") }
    }
}

/// Event-driven CoreAudio hardware observer replacing periodic polling for device plug/unplug and default-route changes.
final class AudioHardwareMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "SpikDoum.AudioHardwareMonitor", qos: .utility)
    private let lock = NSLock()
    private var started = false
    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private let selectors: [AudioObjectPropertySelector] = [
        kAudioHardwarePropertyDevices,
        kAudioHardwarePropertyDefaultInputDevice,
        kAudioHardwarePropertyDefaultOutputDevice
    ]

    func start(onChange: @escaping @Sendable () -> Void) {
        lock.lock()
        guard !started else { lock.unlock(); return }
        started = true
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            onChange()
        }
        listenerBlock = block
        lock.unlock()

        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                queue,
                block
            )
        }
    }

    func stop() {
        lock.lock()
        guard started, let block = listenerBlock else { lock.unlock(); return }
        started = false
        listenerBlock = nil
        lock.unlock()

        for selector in selectors {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                queue,
                block
            )
        }
    }

    deinit {
        stop()
    }
}

/// Thread-safe timestamp & meter throttle tracker updated on CoreAudio's tap callback.
final class MicTapHealthTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var lastBufferAt: Date = Date()
    private var lastMeterPushAt: Date = .distantPast

    func reset(at now: Date = Date()) {
        lock.lock()
        lastBufferAt = now
        lastMeterPushAt = .distantPast
        lock.unlock()
    }

    func recordBuffer(at now: Date = Date()) {
        lock.lock()
        lastBufferAt = now
        lock.unlock()
    }

    func lastBufferDate() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return lastBufferAt
    }

    func shouldPushMeter(at now: Date = Date(), minInterval: TimeInterval = 0.08) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard now.timeIntervalSince(lastMeterPushAt) >= minInterval else { return false }
        lastMeterPushAt = now
        return true
    }
}
