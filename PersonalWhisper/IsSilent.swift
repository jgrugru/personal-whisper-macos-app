import Foundation

func isSilent(_ samples: [Float]) -> Bool {
    let frameLength = max(1, Int(Settings.silenceFrameSeconds * Settings.sampleRate))
    var loudest: Float = 0
    for start in stride(from: 0, to: samples.count, by: frameLength) {
        let frame = samples[start..<min(start + frameLength, samples.count)]
        let rms = sqrt(frame.reduce(0) { $0 + $1 * $1 } / Float(frame.count))
        loudest = max(loudest, rms)
    }
    return loudest < Settings.silenceRmsThreshold
}
