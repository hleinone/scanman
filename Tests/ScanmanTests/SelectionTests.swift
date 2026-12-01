import XCTest
@testable import Scanman

/// Where the page list's selection goes when a scan or import adds a page.
final class SelectionTests: XCTestCase {
    private let new = UUID(), other = UUID()

    func testFirstPageOfASetIsSelected() {
        XCTAssertEqual(SetView.selection(afterAdding: new, current: nil, hadPages: false), new)
        XCTAssertEqual(SetView.selection(afterAdding: new, current: other, hadPages: false), new)
    }

    func testNewPageIsSelectedWhenNothingIs() {
        XCTAssertEqual(SetView.selection(afterAdding: new, current: nil, hadPages: true), new)
    }

    func testSelectionStaysOnThePageBeingWorkedOn() {
        XCTAssertEqual(SetView.selection(afterAdding: new, current: other, hadPages: true), other)
    }
}
