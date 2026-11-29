@testable import PersonalWhisper

final class FakeRecorder: Recording {
    var samples: [Float] = []
    var startError: Error?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    func start() throws {
        startCount += 1
        if let startError { throw startError }
    }

    func stop() -> [Float] {
        stopCount += 1
        return samples
    }

    func snapshot() -> [Float] {
        samples
    }
}
