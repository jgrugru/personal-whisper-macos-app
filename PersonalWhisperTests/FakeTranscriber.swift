import Foundation
@testable import PersonalWhisper

actor FakeTranscriber: Transcribing {
    private let text: String
    private let loadError: Error?
    private let transcribeError: Error?
    private let transcribeSeconds: Double
    private(set) var loadCount = 0
    private(set) var transcribeCount = 0

    init(text: String = "", loadError: Error? = nil, transcribeError: Error? = nil, transcribeSeconds: Double = 0) {
        self.text = text
        self.loadError = loadError
        self.transcribeError = transcribeError
        self.transcribeSeconds = transcribeSeconds
    }

    func load() async throws {
        loadCount += 1
        if let loadError { throw loadError }
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        transcribeCount += 1
        try? await Task.sleep(for: .seconds(transcribeSeconds))
        if let transcribeError { throw transcribeError }
        return text
    }
}
