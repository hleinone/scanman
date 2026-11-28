import XCTest
@testable import Scanman

final class PageCheckTests: XCTestCase {
    func testCleanPageHasNoIssues() {
        var m = PageAnalyzer.Measurements()
        m.textBoxes = [CGRect(x: 0.1, y: 0.8, width: 0.7, height: 0.02),
                       CGRect(x: 0.1, y: 0.7, width: 0.7, height: 0.02),
                       CGRect(x: 0.1, y: 0.6, width: 0.7, height: 0.02)]
        m.meanConfidence = 0.95
        m.darkRatio = 0.03
        m.skewDegrees = 0.3
        XCTAssertEqual(PageAnalyzer.evaluate(m).worst, .ok)
    }

    func testTextAtEdgeIsAnError() {
        var m = PageAnalyzer.Measurements()
        m.textBoxes = [CGRect(x: 0.1, y: 0.99, width: 0.5, height: 0.01)]
        m.meanConfidence = 0.9
        m.darkRatio = 0.02
        let check = PageAnalyzer.evaluate(m)
        XCTAssertEqual(check.worst, .error)
        XCTAssertEqual(check.flaggedEdges, [.top])
    }

    func testInkAtEdgeIsAWarning() {
        var m = PageAnalyzer.Measurements()
        m.textBoxes = [CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.02)]
        m.meanConfidence = 0.9
        m.darkRatio = 0.02
        m.edgeInk = [.right: 0.05]
        let check = PageAnalyzer.evaluate(m)
        XCTAssertEqual(check.worst, .warning)
        XCTAssertEqual(check.flaggedEdges, [.right])
    }

    func testBlankPage() {
        let check = PageAnalyzer.evaluate(PageAnalyzer.Measurements())
        XCTAssertEqual(check.worst, .warning)
        XCTAssertTrue(check.issues.contains { $0.message.contains("blank") })
    }

    func testTiltedPage() {
        var m = PageAnalyzer.Measurements()
        m.textBoxes = [CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.02)]
        m.meanConfidence = 0.9
        m.darkRatio = 0.02
        m.skewDegrees = 4
        XCTAssertEqual(PageAnalyzer.evaluate(m).worst, .warning)
    }

    func testInkStatsFindsDarkEdge() {
        let w = 100, h = 100
        var pixels = [UInt8](repeating: 255, count: w * h)
        for y in 0..<h { pixels[y * w + 0] = 0; pixels[y * w + 1] = 0 } // dark left edge
        let stats = PageAnalyzer.inkStats(pixels: pixels, width: w, height: h)
        XCTAssertGreaterThan(stats.edges[.left] ?? 0, 0.5)
        XCTAssertEqual(stats.edges[.right] ?? 1, 0)
    }
}
