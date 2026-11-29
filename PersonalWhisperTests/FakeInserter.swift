@testable import PersonalWhisper

@MainActor final class FakeInserter: Inserting {
    private(set) var inserted: [String] = []
    private(set) var copied: [String] = []

    func insert(_ text: String) async {
        inserted.append(text)
    }

    func copyOnly(_ text: String) {
        copied.append(text)
    }
}
