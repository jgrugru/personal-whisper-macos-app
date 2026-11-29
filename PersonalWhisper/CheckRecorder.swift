import AVFoundation

enum CheckRecorder {
    static func run() async throws {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        Log.line("CheckRecorder: microphone access \(granted ? "granted" : "denied")")
        guard granted else { return }

        let recorder = Recorder()
        Log.line("CheckRecorder: recording ambient sound, stay quiet")
        try await record(recorder, label: "ambient")
        Log.line("CheckRecorder: speak now")
        try await record(recorder, label: "speech")
    }

    private static func record(_ recorder: Recorder, label: String) async throws {
        // Recorder expects start/stop and its configuration-change handler on the main thread.
        try await MainActor.run { try recorder.start() }
        try await Task.sleep(for: .seconds(Settings.checkRecorderSeconds))
        let samples = await MainActor.run { recorder.stop() }

        let peak = samples.map(abs).max() ?? 0
        let frameLength = Int(Settings.silenceFrameSeconds * Settings.sampleRate)
        var loudestRms: Float = 0
        for start in stride(from: 0, to: samples.count, by: frameLength) {
            let frame = samples[start..<min(start + frameLength, samples.count)]
            let rms = (frame.reduce(0) { $0 + $1 * $1 } / Float(frame.count)).squareRoot()
            loudestRms = max(loudestRms, rms)
        }
        Log.line("CheckRecorder: \(label) samples=\(samples.count) seconds=\(Double(samples.count) / Settings.sampleRate) peak=\(peak) loudestFrameRms=\(loudestRms)")
    }
}
