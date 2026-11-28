import XCTest
@testable import Scanman

final class MedianTests: XCTestCase {
    func testMedian() {
        XCTAssertNil([Int]().median)
        XCTAssertEqual([3].median, 3)
        XCTAssertEqual([5, 1, 3].median, 3)
        XCTAssertEqual([4, 1, 3, 2].median, 3, "the upper middle for an even count, as before")
    }
}
