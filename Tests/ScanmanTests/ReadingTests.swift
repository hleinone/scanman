import XCTest
@testable import Scanman

@MainActor
final class ReadingTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A set with one page whose image file is there (not a real image: these tests don't
    /// wait for the analysis).
    private func makeSet() throws -> (DocumentSet, UUID) {
        let set = try DocumentSet.open(folder: folder)
        let source = folder.appendingPathComponent("source.png")
        try Data("x".utf8).write(to: source)
        let page = try set.addPage(imageAt: source, move: false)
        return (set, page.id)
    }

    private struct Failed: Error {}

    func testResultOfAnOldImageReadsTheNewOne() throws {
        let (set, id) = try makeSet()
        set.reading.insert(id)
        // Rescanned while the old image was being read: `read` skips the page meanwhile.
        let source = folder.appendingPathComponent("rescan.png")
        try Data("y".utf8).write(to: source)
        try set.replaceImage(of: id, with: source, move: false)
        set.read(id)
        set.documentRefreshes[id] = (.readAgain, "vanha teksti")

        set.finishReading(id: id, version: 0, result: .failure(Failed()))
        XCTAssertTrue(set.reading.contains(id), "the new image is read")
        XCTAssertNil(set.lastError, "the old image's result is dropped quietly")
        XCTAssertEqual(set.documentRefreshes[id]?.kind, .readAgain, "the refresh waits for the new text")
    }

    func testRefreshOfARemovedPageIsDropped() throws {
        let (set, id) = try makeSet()
        set.reading.insert(id)
        set.documentRefreshes[id] = (.readAgain, "teksti")
        set.remove(id)
        XCTAssertNil(set.documentRefreshes[id])
        set.finishReading(id: id, version: 0, result: .failure(Failed()))
        XCTAssertFalse(set.reading.contains(id))
        XCTAssertNil(set.lastError)
    }

    func testNewImageDropsTheRefreshAskedForTheOldOne() throws {
        let (set, id) = try makeSet()
        set.documentRefreshes[id] = (.ai, "teksti")
        let source = folder.appendingPathComponent("rescan.png")
        try Data("y".utf8).write(to: source)
        try set.replaceImage(of: id, with: source, move: false)
        XCTAssertNil(set.documentRefreshes[id])
    }
}
