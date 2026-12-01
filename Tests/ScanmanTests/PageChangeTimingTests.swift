import XCTest
@testable import Scanman

/// When the scan goes on to the page the text has scrolled to (`DocumentViewSync`): once the
/// scrolling settles for 120 ms, at the latest 300 ms after the reading line left the page,
/// at once when it was at the page's edge; a scroll back first cancels it. Timed by a clock
/// moved on by hand.
@MainActor
final class PageChangeTimingTests: XCTestCase {
    private func point(_ page: Int, _ fraction: Double = 0.5, map: ScrollSync.PageMap? = nil) -> ScrollSync.FollowPoint {
        .init(position: .init(page: page, fraction: fraction), line: 1.0 / 3, map: map)
    }

    private func onPageOne() -> (ManualClock, DocumentViewSync) {
        let clock = ManualClock()
        let sync = DocumentViewSync(clock: clock)
        sync.textScrolled(to: point(1, 0.5))
        return (clock, sync)
    }

    func testTheScanChangesPageOnceTheScrollingSettles() async {
        let (clock, sync) = onPageOne()
        sync.textScrolled(to: point(2, 0.1))
        XCTAssertEqual(sync.page, 1)
        await clock.advance(by: .milliseconds(119))
        XCTAssertEqual(sync.page, 1, "not yet")
        await clock.advance(by: .milliseconds(2))
        XCTAssertEqual(sync.page, 2, "settled for 120 ms")
        XCTAssertEqual(sync.target?.point.position, .init(page: 2, fraction: 0.1))
    }

    func testSteadyScrollingChangesPageAtTheLatestAfter300ms() async {
        let (clock, sync) = onPageOne()
        // A scroll every 50 ms, from 0 to 250 ms: the scrolling never settles for 120 ms.
        for step in 0..<6 {
            sync.textScrolled(to: point(2, Double(step) / 100))
            await clock.advance(by: .milliseconds(50))
        }
        // Now at 300 ms; the last scroll was at 250 ms, so its wait ends at 300 ms, not 370.
        XCTAssertEqual(sync.page, 2)
        XCTAssertEqual(sync.target?.point.position.fraction, 0.05)

        let (later, other) = onPageOne()
        for step in 0..<5 {
            other.textScrolled(to: point(2, Double(step) / 100))
            await later.advance(by: .milliseconds(50))
        }
        other.textScrolled(to: point(2, 0.05))   // at 250 ms
        await later.advance(by: .milliseconds(49))
        XCTAssertEqual(other.page, 1, "299 ms after leaving the page")
        await later.advance(by: .milliseconds(2))
        XCTAssertEqual(other.page, 2, "301 ms after leaving the page")
    }

    func testAtThePagesEdgeTheScanChangesPageAtOnce() async {
        // The clock never moves here.
        let sync = DocumentViewSync(clock: ManualClock())
        let edge = ScrollSync.PageMap(knots: [.init(y: 0, anchor: .pageTop), .init(y: 200, anchor: .pageBottom)], y: 190, page: 1)
        sync.textScrolled(to: point(1, 0.99, map: edge))
        sync.textScrolled(to: point(2, 0))
        XCTAssertEqual(sync.page, 2, "no waiting")
    }

    func testScrollingBackCancelsThePageChange() async {
        let (clock, sync) = onPageOne()
        sync.textScrolled(to: point(2, 0.1))
        await clock.advance(by: .milliseconds(100))
        sync.textScrolled(to: point(1, 0.9))
        XCTAssertEqual(sync.page, 1)
        await clock.advance(by: .milliseconds(500))
        XCTAssertEqual(sync.page, 1, "the waiting change was cancelled")
        XCTAssertEqual(sync.target?.point.position, .init(page: 1, fraction: 0.9))
    }
}
