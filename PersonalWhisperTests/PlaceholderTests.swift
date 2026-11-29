import XCTest
@testable import PersonalWhisper

final class PlaceholderTests: XCTestCase {
    func testSettingsLoad() {
        XCTAssertFalse(Settings.modelName.isEmpty)
    }
}
