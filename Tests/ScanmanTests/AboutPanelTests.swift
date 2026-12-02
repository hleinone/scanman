import XCTest
import AppKit
@testable import Scanman

final class AboutPanelTests: XCTestCase {
    func testCreditsLinkTheLicenseAndTheWebsite() {
        let credits = AboutPanel.credits
        XCTAssertEqual(credits.string, "MIT License\ngithub.com/hleinone/scanman")
        XCTAssertEqual(credits.attribute(.link, at: 0, effectiveRange: nil) as? URL, AboutPanel.license)
        XCTAssertEqual(credits.attribute(.link, at: credits.length - 1, effectiveRange: nil) as? URL, AboutPanel.website)
    }

    func testCopyrightNamesTheAuthor() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(plist["NSHumanReadableCopyright"] as? String, "Copyright © 2026 Hannu Leinonen")
    }
}
