import Foundation
import XCTest
@testable import PersonalWhisper

@MainActor final class TranscriptHistoryTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("history.json")

    func testTrimsKeepsNewestFirstAndSurvivesReload() {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let history = TranscriptHistory(fileURL: file)
        XCTAssertTrue(history.entries.isEmpty)
        let texts = (1...(Settings.historyCount + 3)).map { "transcript \($0)" }
        for (index, text) in texts.enumerated() {
            history.add(text, date: Date(timeIntervalSince1970: Double(index)))
        }
        let expected = Array(texts.reversed().prefix(Settings.historyCount))
        XCTAssertEqual(history.entries.map(\.text), expected)

        let reloaded = TranscriptHistory(fileURL: file)
        XCTAssertEqual(reloaded.entries, history.entries)
    }
}
