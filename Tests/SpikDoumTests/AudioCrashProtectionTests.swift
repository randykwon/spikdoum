import Foundation
import AVFoundation
import Testing
import ObjCExceptionCatcher
@testable import SpikDoum

@Test func objcExceptionCatcherConvertsNSExceptionIntoNSErrorWithoutCrashing() {
    var error: NSError?
    let ok = SpikDoumTryObjC({
        NSException(
            name: .invalidArgumentException,
            reason: "required condition is false: IsFormatSampleRateAndChannelCountValid(format)",
            userInfo: nil
        ).raise()
    }, &error)

    #expect(ok == false)
    #expect(error != nil)
    #expect(error?.localizedDescription.contains("IsFormatSampleRateAndChannelCountValid") == true)
    #expect(error?.userInfo["NSExceptionName"] as? String == NSExceptionName.invalidArgumentException.rawValue)

    var cleanError: NSError?
    let cleanOK = SpikDoumTryObjC({ }, &cleanError)
    #expect(cleanOK == true)
    #expect(cleanError == nil)
}

@Test func audioInputDevicesSafeInstallTapConvertsAVAudioEngineExceptionIntoSwiftError() {
    // Installing a tap with an invalid format on an unattached mixer node normally throws an uncaught ObjC NSException
    // from AVAudioEngineGraph::InstallTapOnNode — safeInstallTap must convert it into a catchable Swift Error.
    let node = AVAudioMixerNode()
    let validFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    #expect(AudioInputDevices.isValidAudioFormat(validFormat) == true)

    var caughtError: Error?
    do {
        try AudioInputDevices.safeInstallTap(on: node, bus: 0, bufferSize: 512, format: validFormat) { _, _ in }
    } catch {
        caughtError = error
    }
    #expect(caughtError != nil)

    // Stopping a fresh/unstarted engine must never throw or crash.
    let engine = AVAudioEngine()
    AudioInputDevices.safeStopEngine(engine)
}
