protocol Transcribing: Sendable {
    func load() async throws
    func transcribe(_ samples: [Float]) async throws -> String
}
