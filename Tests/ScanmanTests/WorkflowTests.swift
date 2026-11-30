import XCTest
@testable import Scanman

final class WorkflowTests: XCTestCase {
    func testTheCurrentStep() {
        XCTAssertEqual(WorkflowStep.current(pageCount: 0, allPagesChecked: false, combined: false), .scan)
        XCTAssertEqual(WorkflowStep.current(pageCount: 3, allPagesChecked: false, combined: false), .check)
        XCTAssertEqual(WorkflowStep.current(pageCount: 3, allPagesChecked: true, combined: false), .combine)
        XCTAssertEqual(WorkflowStep.current(pageCount: 3, allPagesChecked: false, combined: true), .finish)
        XCTAssertEqual(WorkflowStep.current(pageCount: 3, allPagesChecked: true, combined: true), .finish)
        // Vie is never the current step.
        for pages in [0, 3] { for checked in [false, true] { for combined in [false, true] {
            XCTAssertNotEqual(WorkflowStep.current(pageCount: pages, allPagesChecked: checked, combined: combined), .export)
        } } }
    }

    func testWhichStepsCanBeGoneTo() {
        XCTAssertTrue(WorkflowStep.isAvailable(.scan, pageCount: 0, combined: false))
        XCTAssertFalse(WorkflowStep.isAvailable(.check, pageCount: 0, combined: false))
        XCTAssertTrue(WorkflowStep.isAvailable(.combine, pageCount: 2, combined: false))
        XCTAssertFalse(WorkflowStep.isAvailable(.finish, pageCount: 2, combined: false))
        XCTAssertFalse(WorkflowStep.isAvailable(.export, pageCount: 2, combined: false), "Vie waits for combining")
        XCTAssertTrue(WorkflowStep.isAvailable(.export, pageCount: 2, combined: true))
    }

    /// Every export, the PDF of the scans too, needs the set combined (and pages).
    func testExportsNeedCombining() {
        for format in ExportFormat.allCases {
            XCTAssertFalse(format.isAvailable(combined: false, hasPages: true), "\(format)")
            XCTAssertFalse(format.isAvailable(combined: true, hasPages: false), "\(format)")
            XCTAssertTrue(format.isAvailable(combined: true, hasPages: true), "\(format)")
        }
    }

    func testAPageIsCheckedWhenReadFineAndThere() {
        var page = Page(fileName: "p.png")
        XCTAssertFalse(page.isChecked(reading: false, imageMissing: false), "not read yet")
        page.check = PageCheck()
        XCTAssertTrue(page.isChecked(reading: false, imageMissing: false))
        XCTAssertFalse(page.isChecked(reading: true, imageMissing: false))
        XCTAssertFalse(page.isChecked(reading: false, imageMissing: true))
        page.check?.issues = [.init(severity: .warning, kind: .tilted, degrees: 3)]
        XCTAssertFalse(page.isChecked(reading: false, imageMissing: false))
        page.check?.issues[0].dismissed = true
        XCTAssertTrue(page.isChecked(reading: false, imageMissing: false), "its warnings dismissed")
    }

    /// Combining is the user's step: nothing makes the document text by itself.
    func testNothingCombinesBehindTheUsersBack() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("pages"), withIntermediateDirectories: true)
        let manifest = """
            {"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","pages":[
              {"id":"\(UUID().uuidString)","fileName":"a.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"Eka\\nrivi."}
            ]}
            """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        XCTAssertFalse(set.joinLinesIfNeeded())
        XCTAssertFalse(set.isCombined)
        XCTAssertEqual(set.joinedPreview, "Eka rivi.")
        XCTAssertFalse(set.isCombined, "the preview doesn't combine")
        XCTAssertEqual(set.initialSelection, set.pages.first?.id, "not combined: the first page opens")
        set.joinLines()
        XCTAssertTrue(set.isCombined)
        XCTAssertEqual(set.workflowStep, .finish)
        XCTAssertEqual(set.initialSelection, DocumentSet.documentRowID, "combined: the document text opens")
    }
}
