import Foundation
import AVFoundation

public struct AudioAnalysisResult: Codable, Sendable {
    public let durationSeconds: Double
    public let sampleRate: Double
    public let waveformPeaks: [Float]
    public let pauseTimestampsSec: [Double]

    public init(
        durationSeconds: Double,
        sampleRate: Double,
        waveformPeaks: [Float],
        pauseTimestampsSec: [Double]
    ) {
        self.durationSeconds = durationSeconds
        self.sampleRate = sampleRate
        self.waveformPeaks = waveformPeaks
        self.pauseTimestampsSec = pauseTimestampsSec
    }
}

public final class AudioAnalyzer {
    public init() {}

    public func analyze(url: URL, targetPeakCount: Int = 240, silenceThresholdDB: Float = -35.0, minPauseDurationSec: Double = 0.22) throws -> AudioAnalysisResult {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        let sampleRate = format.sampleRate
        let durationSeconds = Double(frameCount) / sampleRate

        guard frameCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return AudioAnalysisResult(durationSeconds: 0, sampleRate: sampleRate, waveformPeaks: [], pauseTimestampsSec: [])
        }

        try file.read(into: buffer)
        guard let channelData = buffer.floatChannelData?[0] else {
            return AudioAnalysisResult(durationSeconds: durationSeconds, sampleRate: sampleRate, waveformPeaks: [], pauseTimestampsSec: [])
        }

        let totalSamples = Int(buffer.frameLength)
        let peakCount = max(16, targetPeakCount)
        let samplesPerPeak = max(1, totalSamples / peakCount)
        var peaks: [Float] = []
        peaks.reserveCapacity(peakCount)

        for i in 0..<peakCount {
            let start = i * samplesPerPeak
            let end = min(totalSamples, start + samplesPerPeak)
            if start >= end { break }
            var maxAmp: Float = 0
            for j in start..<end {
                let v = abs(channelData[j])
                if v > maxAmp { maxAmp = v }
            }
            peaks.append(min(1.0, maxAmp))
        }

        // Detect pauses using 20ms RMS windows
        let windowSize = max(1, Int(sampleRate * 0.02))
        let thresholdLinear = powf(10.0, silenceThresholdDB / 20.0)
        var pauses: [Double] = []
        var silentStartIdx: Int? = nil

        var idx = 0
        while idx < totalSamples {
            let end = min(totalSamples, idx + windowSize)
            var sumSq: Float = 0
            for j in idx..<end {
                let s = channelData[j]
                sumSq += s * s
            }
            let rms = sqrtf(sumSq / Float(max(1, end - idx)))

            if rms < thresholdLinear {
                if silentStartIdx == nil { silentStartIdx = idx }
            } else {
                if let startIdx = silentStartIdx {
                    let silentDur = Double(idx - startIdx) / sampleRate
                    if silentDur >= minPauseDurationSec {
                        let midpoint = (Double(startIdx) + Double(idx)) * 0.5 / sampleRate
                        pauses.append(midpoint)
                    }
                    silentStartIdx = nil
                }
            }
            idx += windowSize
        }

        return AudioAnalysisResult(
            durationSeconds: durationSeconds,
            sampleRate: sampleRate,
            waveformPeaks: peaks,
            pauseTimestampsSec: pauses
        )
    }
}
