import XCTest
@testable import Scanman

final class DismissTests: XCTestCase {
    func testDismissedIssuesDontCount() {
        var check = PageCheck()
        check.issues = [
            .init(severity: .error, kind: .textAtEdge, edge: .top),
            .init(severity: .warning, kind: .inkAtEdge, edge: .right),
        ]
        XCTAssertEqual(check.worst, .error)
        check.setDismissed(true, at: 0)
        XCTAssertEqual(check.worst, .warning)
        XCTAssertEqual(check.flaggedEdges, [.right])
        check.setDismissed(true, at: 1)
        XCTAssertEqual(check.worst, .ok)
        XCTAssertEqual(check.flaggedEdges, [])
        XCTAssertEqual(check.dismissedCount, 2)
        check.setDismissed(false, at: 0)
        XCTAssertEqual(check.worst, .error)
        check.setDismissed(true, at: 9) // out of range: ignored
    }

    func testOldIssueDecodesAndIsRecognized() throws {
        let json = #"{"severity":"warning","message":"The text was hard to read, which is common for handwriting. Check and correct the text below."}"#
        let issue = try JSONDecoder().decode(PageCheck.Issue.self, from: Data(json.utf8))
        XCTAssertFalse(issue.dismissed)
        XCTAssertNil(issue.kind)
        XCTAssertTrue(issue.displayMessage.hasSuffix("on the right."), issue.displayMessage)

        let finnish = #"{"severity":"warning","message":"Tekstiä oli vaikea lukea, mikä on tavallista käsialalle. Tarkista ja korjaa teksti alla."}"#
        XCTAssertTrue(try JSONDecoder().decode(PageCheck.Issue.self, from: Data(finnish.utf8)).displayMessage.hasSuffix("on the right."))

        let tilted = #"{"severity":"warning","message":"Sivu on noin 4° vinossa. Suorista se skannerin kulmamerkkiä vasten ja skannaa uudelleen."}"#
        XCTAssertTrue(try JSONDecoder().decode(PageCheck.Issue.self, from: Data(tilted.utf8)).displayMessage.contains("about 4°"))

        let edge = #"{"severity":"warning","message":"There is ink right at the left edge. Check that nothing is cut off there.","edge":"left"}"#
        let edgeIssue = try JSONDecoder().decode(PageCheck.Issue.self, from: Data(edge.utf8))
        XCTAssertEqual(edgeIssue.displayMessage, "There is ink right at the left edge. Check that nothing is cut off there.")

        let unknown = #"{"severity":"warning","message":"Something else entirely."}"#
        XCTAssertEqual(try JSONDecoder().decode(PageCheck.Issue.self, from: Data(unknown.utf8)).displayMessage, "Something else entirely.")
    }

    func testDismissalRoundTrips() throws {
        var issue = PageCheck.Issue(severity: .warning, kind: .tilted, degrees: 3)
        issue.dismissed = true
        let decoded = try JSONDecoder().decode(PageCheck.Issue.self, from: JSONEncoder().encode(issue))
        XCTAssertEqual(decoded, issue)
        XCTAssertTrue(decoded.displayMessage.contains("about 3°"))
    }
}
