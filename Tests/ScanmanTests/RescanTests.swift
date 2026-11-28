import XCTest
@testable import Scanman

final class RescanTests: XCTestCase {
    func testRescanAsksOnlyWhenTextWouldBeLost() {
        var page = Page(fileName: "a.png")
        XCTAssertFalse(DocumentSet.rescanLosesText(page), "recognized text comes back with the new scan")
        page.editedText = "korjattu"
        XCTAssertTrue(DocumentSet.rescanLosesText(page))
        page.editedText = nil
        page.aiText = "tekoäly"
        XCTAssertTrue(DocumentSet.rescanLosesText(page))
        XCTAssertFalse(DocumentSet.rescanLosesText(nil))
    }
}
