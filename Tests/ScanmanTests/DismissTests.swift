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

    /// An issue saved by an earlier version also has its message as it was then: ignored.
    func testAnIssueWithItsOldMessageDecodes() throws {
        let json = #"{"severity":"warning","kind":"inkAtEdge","edge":"left","message":"Something said then."}"#
        let issue = try JSONDecoder().decode(PageCheck.Issue.self, from: Data(json.utf8))
        XCTAssertEqual(issue, PageCheck.Issue(severity: .warning, kind: .inkAtEdge, edge: .left))
        XCTAssertEqual(issue.message, "There is ink right at the left edge. Check that nothing is cut off there.")
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(issue)) as? [String: Any])
        XCTAssertNil(saved["message"])
    }

    func testDismissalRoundTrips() throws {
        var issue = PageCheck.Issue(severity: .warning, kind: .tilted, degrees: 3)
        issue.dismissed = true
        let decoded = try JSONDecoder().decode(PageCheck.Issue.self, from: JSONEncoder().encode(issue))
        XCTAssertEqual(decoded, issue)
        XCTAssertTrue(decoded.message.contains("about 3°"))
    }
}
