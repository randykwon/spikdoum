import Foundation
import AVFoundation
import Testing
@testable import SpikDoum

@Test func missingOutputDoesNotChangeSystemRouting() throws {
    let before = try AudioOutputDevices.current()
    #expect(throws: (any Error).self) { try AudioOutputDevices.setDefault(uid: "spikdoum-invalid-output-test") }
    #expect(try AudioOutputDevices.current() == before)
}

@Test func micRouteReconnectDetectsBluetoothSampleRateSwitchEvenWhileEngineRunning() {
    let now = Date()
    let snapshot = AudioInputDevices.MicRouteHealthSnapshot(
        isRunning: true,
        expectedSampleRate: 24_000,
        currentSampleRate: 8_000,
        expectedChannelCount: 1,
        currentChannelCount: 1,
        expectedDeviceID: 143,
        currentDeviceID: 143,
        explicitDeviceSelected: true,
        lastBufferAt: now.addingTimeInterval(-0.1),
        isMuted: false,
        startedAt: now.addingTimeInterval(-10)
    )
    #expect(AudioInputDevices.needsRouteReconnect(snapshot, now: now, maxStallSeconds: 1.2) == true)
}

@Test func micRouteReconnectDetectsExplicitDeviceHijackByAggregateDevice() {
    let now = Date()
    let snapshot = AudioInputDevices.MicRouteHealthSnapshot(
        isRunning: true,
        expectedSampleRate: 24_000,
        currentSampleRate: 24_000,
        expectedChannelCount: 1,
        currentChannelCount: 1,
        expectedDeviceID: 143,
        currentDeviceID: 200,
        explicitDeviceSelected: true,
        lastBufferAt: now.addingTimeInterval(-0.1),
        isMuted: false,
        startedAt: now.addingTimeInterval(-10)
    )
    #expect(AudioInputDevices.needsRouteReconnect(snapshot, now: now, maxStallSeconds: 1.2) == true)
}

@Test func micRouteReconnectDetectsSilentTapStallWhileUnmutedButIgnoresHealthyAndMuted() {
    let now = Date()
    let stalled = AudioInputDevices.MicRouteHealthSnapshot(
        isRunning: true,
        expectedSampleRate: 48_000,
        currentSampleRate: 48_000,
        expectedChannelCount: 1,
        currentChannelCount: 1,
        expectedDeviceID: 143,
        currentDeviceID: 143,
        explicitDeviceSelected: false,
        lastBufferAt: now.addingTimeInterval(-3.6),
        isMuted: false,
        startedAt: now.addingTimeInterval(-10)
    )
    #expect(AudioInputDevices.needsRouteReconnect(stalled, now: now, maxStallSeconds: 3.5) == true)

    let healthy = AudioInputDevices.MicRouteHealthSnapshot(
        isRunning: true,
        expectedSampleRate: 48_000,
        currentSampleRate: 48_000,
        expectedChannelCount: 1,
        currentChannelCount: 1,
        expectedDeviceID: 143,
        currentDeviceID: 200,
        explicitDeviceSelected: false,
        lastBufferAt: now.addingTimeInterval(-0.2),
        isMuted: false,
        startedAt: now.addingTimeInterval(-10)
    )
    #expect(AudioInputDevices.needsRouteReconnect(healthy, now: now, maxStallSeconds: 3.5) == false)

    let muted = AudioInputDevices.MicRouteHealthSnapshot(
        isRunning: true,
        expectedSampleRate: 48_000,
        currentSampleRate: 48_000,
        expectedChannelCount: 1,
        currentChannelCount: 1,
        expectedDeviceID: 143,
        currentDeviceID: 143,
        explicitDeviceSelected: true,
        lastBufferAt: now.addingTimeInterval(-5.0),
        isMuted: true,
        startedAt: now.addingTimeInterval(-10)
    )
    #expect(AudioInputDevices.needsRouteReconnect(muted, now: now, maxStallSeconds: 3.5) == false)
}

@Test func audioBufferRMSAndMeterLevelDistinguishSilenceFromSpeech() throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let silent = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
    silent.frameLength = 512
    #expect(AudioBufferUtilities.rms(of: silent) == 0)
    #expect(AudioBufferUtilities.meterLevel(fromRMS: 0) == 0)

    let voiced = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
    voiced.frameLength = 512
    let data = try #require(voiced.floatChannelData?[0])
    for i in 0..<512 {
        data[i] = Float(sin(Double(i) * 0.15) * 0.08)
    }
    let rms = AudioBufferUtilities.rms(of: voiced)
    #expect(rms > 0.04 && rms < 0.07)
    let level = AudioBufferUtilities.meterLevel(fromRMS: rms)
    #expect(level > 0.5 && level <= 1.0)
}

@Test func liveInputDeviceChangeTriggersImmediateReconnectOnSystemDefaultSwitch() {
    let airpods = AudioInputDevice(id: 143, uid: "airpods-uid", name: "AirPods Pro")
    let webcam = AudioInputDevice(id: 92, uid: "c930c-uid", name: "Logitech C930c")

    // When using system default input (""), changing macOS default input from 143 -> 92 triggers immediate reconnect
    let action = AudioInputDevices.evaluateLiveDeviceChange(
        isListening: true,
        systemAudioOnly: false,
        selectedUID: "",
        availableDevices: [airpods, webcam],
        resolvedDeviceID: 92,
        defaultDeviceID: 92,
        activeCaptureDeviceID: 143,
        missingPolls: 0
    )
    #expect(action == .reconnect(deviceID: 92, reason: "시스템 기본 마이크가 ‘Logitech C930c’(으)로 변경되어 즉시 적용합니다."))

    // Same active device -> no unnecessary restart
    let unchanged = AudioInputDevices.evaluateLiveDeviceChange(
        isListening: true,
        systemAudioOnly: false,
        selectedUID: "",
        availableDevices: [airpods, webcam],
        resolvedDeviceID: 143,
        defaultDeviceID: 143,
        activeCaptureDeviceID: 143,
        missingPolls: 0
    )
    #expect(unchanged == .none)
}

@Test func liveInputDeviceChangeFallsBackToDefaultWhenPinnedMicDisconnects() {
    let builtin = AudioInputDevice(id: 55, uid: "builtin-uid", name: "외장 마이크")

    // First transient poll waits briefly for Bluetooth HFP/A2DP re-enumeration
    let firstPoll = AudioInputDevices.evaluateLiveDeviceChange(
        isListening: true,
        systemAudioOnly: false,
        selectedUID: "airpods-uid",
        availableDevices: [builtin],
        resolvedDeviceID: nil,
        defaultDeviceID: 55,
        activeCaptureDeviceID: 143,
        missingPolls: 1
    )
    #expect(firstPoll == .none)

    // Confirmed disconnect falls back to current default mic instead of stopping capture
    let secondPoll = AudioInputDevices.evaluateLiveDeviceChange(
        isListening: true,
        systemAudioOnly: false,
        selectedUID: "airpods-uid",
        availableDevices: [builtin],
        resolvedDeviceID: nil,
        defaultDeviceID: 55,
        activeCaptureDeviceID: 143,
        missingPolls: 2
    )
    #expect(secondPoll == .fallbackToDefault(fallbackName: "외장 마이크"))
}

@Test func liveInputDeviceChangeReconnectsWhenExplicitMicReceivesNewCoreAudioID() {
    let airpodsReconnected = AudioInputDevice(id: 215, uid: "airpods-uid", name: "AirPods Pro")
    let action = AudioInputDevices.evaluateLiveDeviceChange(
        isListening: true,
        systemAudioOnly: false,
        selectedUID: "airpods-uid",
        availableDevices: [airpodsReconnected],
        resolvedDeviceID: 215,
        defaultDeviceID: 55,
        activeCaptureDeviceID: 143,
        missingPolls: 0
    )
    #expect(action == .reconnect(deviceID: 215, reason: "입력 마이크 ‘AirPods Pro’ 연결이 갱신되어 즉시 재연결합니다."))
}
