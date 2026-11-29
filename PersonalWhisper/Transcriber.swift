import Foundation
import WhisperKit

actor Transcriber: Transcribing {
    private let modelFolder: URL
    private let tokenizerFolder: URL
    private var whisperKit: WhisperKit?
    private let decodeOptions = DecodingOptions(language: Settings.language, temperature: 0, skipSpecialTokens: true, withoutTimestamps: true)

    init(modelFolder: URL, tokenizerFolder: URL) {
        self.modelFolder = modelFolder
        self.tokenizerFolder = tokenizerFolder
    }

    func load() async throws {
        let tokenizerRepo = tokenizerFolder.appendingPathComponent(Settings.tokenizerRepoPath)
        let required = Settings.modelRequiredFiles.map { modelFolder.appendingPathComponent($0) }
            + Settings.tokenizerRequiredFiles.map { tokenizerRepo.appendingPathComponent($0) }
        let missing = required.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard missing.isEmpty else {
            Log.line("Transcriber: missing files \(missing.map(\.path))")
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: Settings.statusModelMissing])
        }

        let clock = ContinuousClock()
        let loadStart = clock.now
        let config = WhisperKitConfig(
            modelFolder: modelFolder.path,
            tokenizerFolder: tokenizerFolder,
            verbose: false,
            logLevel: .error,
            prewarm: false,
            load: true,
            download: false
        )
        let kit = try await WhisperKit(config)
        Log.line("Transcriber: model loaded in \(clock.now - loadStart)")

        let warmupStart = clock.now
        let warmup = [Float](repeating: 0, count: Int(Settings.warmupSeconds * Settings.sampleRate))
        _ = try await kit.transcribe(audioArray: warmup, decodeOptions: decodeOptions)
        Log.line("Transcriber: warmup in \(clock.now - warmupStart)")
        whisperKit = kit
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        if isSilent(samples) { return "" }
        guard let whisperKit else {
            Log.line("Transcriber: transcribe called before load")
            throw CocoaError(.featureUnsupported)
        }
        let results = try await whisperKit.transcribe(audioArray: samples, decodeOptions: decodeOptions)
        let text = results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if Settings.hallucinations.contains(normalizedForBlocklist(text)) {
            Log.line("Transcriber: dropped blocklisted text")
            return ""
        }
        return text
    }
}
