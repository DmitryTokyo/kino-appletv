import XCTest

final class BuildStampTests: XCTestCase {
    func testFormatsVersionAndBuild() {
        let info: [String: Any] = [
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "202612061259-24ba969",
        ]
        XCTAssertEqual(BuildStamp.text(info), "1.0 (202612061259-24ba969)")
        XCTAssertTrue(BuildStamp.isStamped(info))
    }

    func testXcodeBuildHasNoStamp() {
        let info: [String: Any] = [
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
        ]
        XCTAssertEqual(BuildStamp.text(info), "1.0 (1)")
        XCTAssertFalse(BuildStamp.isStamped(info))
    }

    func testMissingKeysDoNotCrash() {
        XCTAssertEqual(BuildStamp.text([:]), "? (?)")
        XCTAssertFalse(BuildStamp.isStamped([:]))
    }
}
