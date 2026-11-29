import Foundation
import WhisperKit

enum SelfTest {
    static func run() async throws {
        let clock = ContinuousClock()
        let wav = FileManager.default.temporaryDirectory.appendingPathComponent(Settings.selfTestWavName)
        let say = Process()
        say.executableURL = URL(fileURLWithPath: Settings.sayPath)
        say.arguments = ["-o", wav.path, Settings.sayDataFormat, Settings.selfTestPhrase]
        try say.run()
        say.waitUntilExit()
        try check(say.terminationStatus == 0, "say exited \(say.terminationStatus)")
        let speech = try AudioProcessor.loadAudioAsFloatArray(fromPath: wav.path)
        Log.line("SelfTest: say audio \(speech.count) samples")

        let zeros = [Float](repeating: 0, count: Settings.selfTestSilenceSamples)
        let amplitude = Settings.selfTestNoiseAmplitude
        let noise = (0..<Settings.selfTestSilenceSamples).map { _ in Float.random(in: -amplitude...amplitude) }
        try check(isSilent(zeros), "isSilent(zeros) is false")
        try check(isSilent(noise), "isSilent(noise) is false")
        try check(!isSilent(speech), "isSilent(speech) is true")

        let transcriber = Transcriber(modelFolder: Settings.modelFolder, tokenizerFolder: Settings.tokenizerFolder)
        let loadTime = try await clock.measure { try await transcriber.load() }
        Log.line("SelfTest: load() took \(loadTime)")

        var text = ""
        let speechTime = try await clock.measure { text = try await transcriber.transcribe(speech) }
        Log.line("SelfTest: transcribe(speech) took \(speechTime): \(text)")
        try check(text.lowercased().contains(Settings.selfTestExpected.lowercased()), "missing expected phrase")
        try check(!text.contains(Settings.selfTestForbiddenText), "special tokens in text")

        var silentText = "-"
        let silenceTime = try await clock.measure { silentText = try await transcriber.transcribe(zeros) }
        Log.line("SelfTest: transcribe(zeros) took \(silenceTime): \"\(silentText)\"")
        try check(silentText.isEmpty, "silence was not empty")
        Log.line("SelfTest: passed")
    }

    private static func check(_ ok: Bool, _ message: String) throws {
        guard !ok else { return }
        Log.line("SelfTest: FAILED \(message)")
        throw CocoaError(.validationMultipleErrors, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
