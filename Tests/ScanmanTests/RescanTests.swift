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

final class MissingImageTests: XCTestCase {
    func testPageWithMissingImageIsKeptAndMarked() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pages = folder.appendingPathComponent("pages", isDirectory: true)
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: pages.appendingPathComponent("here.png"))
        let here = UUID(), gone = UUID()
        let manifest = """
            {"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","pages":[
              {"id":"\(here.uuidString)","fileName":"here.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0},
              {"id":"\(gone.uuidString)","fileName":"gone.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0,"editedText":"tärkeä teksti"}
            ]}
            """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))

        let set = try DocumentSet.open(folder: folder)
        XCTAssertEqual(set.pages.map(\.id), [here, gone])
        XCTAssertEqual(set.missingImages, [gone])
        XCTAssertEqual(set.page(gone)?.editedText, "tärkeä teksti")
        XCTAssertEqual(set.pagesNeedingAI, 1, "a page without an image can't be sent")

        // The file comes back (e.g. the drive is reconnected).
        try Data("x".utf8).write(to: pages.appendingPathComponent("gone.png"))
        set.checkImages()
        XCTAssertTrue(set.missingImages.isEmpty)
    }
}
