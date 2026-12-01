import XCTest
@testable import Scanman

@MainActor
final class SetStageTests: XCTestCase {
    func testTheStageASetOpensIn() {
        XCTAssertEqual(SetStage.initial(saved: nil, combined: false), .pages)
        XCTAssertEqual(SetStage.initial(saved: nil, combined: true), .finishing)
        XCTAssertEqual(SetStage.initial(saved: .pages, combined: true), .pages, "the last stage used")
        XCTAssertEqual(SetStage.initial(saved: .finishing, combined: true), .finishing)
        XCTAssertEqual(SetStage.initial(saved: .finishing, combined: false), .pages, "not combined (any more): Sivut")
    }

    func testOnlyEnteringFinishingUncombinedCombines() {
        XCTAssertTrue(SetStage.needsCombining(toEnter: .finishing, combined: false))
        XCTAssertFalse(SetStage.needsCombining(toEnter: .finishing, combined: true))
        XCTAssertFalse(SetStage.needsCombining(toEnter: .pages, combined: false))
        XCTAssertFalse(SetStage.needsCombining(toEnter: .pages, combined: true))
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

    /// The stage remembered for a set goes with it when it's renamed (its folder moves).
    func testTheSavedStageFollowsARename() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let set = try DocumentSet.open(folder: parent.appendingPathComponent("Vanha", isDirectory: true))
        let oldKey = DocumentSet.stageKey(set.folder)
        set.savedStage = .finishing
        try set.rename(to: "Uusi nimi")
        XCTAssertEqual(set.savedStage, .finishing)
        XCTAssertNil(UserDefaults.standard.string(forKey: oldKey), "the old folder's entry goes")
        set.savedStage = nil
        XCTAssertNil(UserDefaults.standard.string(forKey: DocumentSet.stageKey(set.folder)))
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
        XCTAssertFalse(set.isCombined)
        XCTAssertEqual(set.combinedPreview, "Eka rivi.")
        XCTAssertFalse(set.isCombined, "the preview doesn't combine")
        set.combine()
        XCTAssertTrue(set.isCombined)
    }
}
