import Foundation
import AVFoundation

/// Shared off-render-thread audio buffer helpers used across capture, STT, and recording pipelines.
enum AudioBufferUtilities {
    /// Deep-copies an `AVAudioPCMBuffer` so audio tap buffers can safely outlive the render callback.
    static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let target = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (input, output) in zip(source, target) {
            if let from = input.mData, let to = output.mData {
                memcpy(to, from, Int(min(input.mDataByteSize, output.mDataByteSize)))
            }
        }
        return copy
    }

    /// Converts an arbitrary input PCM buffer into clamped mono Float32 samples at `targetFormat`.
    static func convertToMonoFloat(
        _ buffer: AVAudioPCMBuffer,
        targetFormat: AVAudioFormat,
        cached: inout (format: AVAudioFormat, converter: AVAudioConverter)?
    ) -> [Float]? {
        let converter: AVAudioConverter
        if let existing = cached, existing.format == buffer.format {
            converter = existing.converter
        } else {
            guard let created = AVAudioConverter(from: buffer.format, to: targetFormat) else { return nil }
            cached = (buffer.format, created)
            converter = created
        }
        let ratio = targetFormat.sampleRate / max(1, buffer.format.sampleRate)
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: max(1, capacity)) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return nil }
        var result = [Float]()
        result.reserveCapacity(Int(output.frameLength))
        for i in 0..<Int(output.frameLength) {
            let sample = channel[i]
            result.append(sample.isFinite ? max(-1.0, min(1.0, sample)) : 0)
        }
        return result
    }

    /// Computes RMS amplitude (0.0...1.0) of the first audio channel without allocating.
    static func rms(of buffer: AVAudioPCMBuffer) -> Double {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        var sumSquares: Double = 0
        if let floatData = buffer.floatChannelData?[0] {
            for i in 0..<frames {
                let sample = Double(floatData[i])
                if sample.isFinite { sumSquares += sample * sample }
            }
        } else if let int16Data = buffer.int16ChannelData?[0] {
            let scale = 1.0 / 32768.0
            for i in 0..<frames {
                let sample = Double(int16Data[i]) * scale
                sumSquares += sample * sample
            }
        } else if let int32Data = buffer.int32ChannelData?[0] {
            let scale = 1.0 / 2_147_483_648.0
            for i in 0..<frames {
                let sample = Double(int32Data[i]) * scale
                sumSquares += sample * sample
            }
        } else {
            return 0
        }
        return min(1.0, sqrt(sumSquares / Double(frames)))
    }

    /// Maps raw RMS into a perceptually responsive 0.0...1.0 meter level for UI indicators.
    static func meterLevel(fromRMS rms: Double) -> Double {
        guard rms.isFinite, rms > 0.002 else { return 0 }
        return min(1.0, pow(rms / 0.12, 0.55))
    }
}
