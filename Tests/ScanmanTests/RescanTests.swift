import XCTest
@testable import Scanman

final class RescanTests: XCTestCase {
    func testRescanAsksOnlyWhenTextWouldBeLost() {
        var page = Page(fileName: "a.png")
        XCTAssertFalse(SetView.rescanLosesText(page), "recognized text comes back with the new scan")
        page.editedText = "korjattu"
        XCTAssertTrue(SetView.rescanLosesText(page))
        page.editedText = nil
        page.aiText = "tekoäly"
        XCTAssertTrue(SetView.rescanLosesText(page))
        XCTAssertFalse(SetView.rescanLosesText(nil))
    }
}
