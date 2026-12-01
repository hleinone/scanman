import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import Scanman

@MainActor
final class ImageFilesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func writeJPEG(width: Int, height: Int, orientation: Int?, to url: URL) throws {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(ctx.makeImage())
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        var props: [CFString: Any] = [:]
        if let orientation { props[kCGImagePropertyOrientation] = orientation }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    func testLoadTurnsAPhotoWithEXIFOrientationUpright() throws {
        let url = folder.appendingPathComponent("photo.jpg")
        // Stored landscape, but orientation 6 means "rotate 90° to view": shown as portrait.
        try writeJPEG(width: 400, height: 300, orientation: 6, to: url)
        let image = try ImageFiles.load(url)
        XCTAssertEqual(image.width, 300)
        XCTAssertEqual(image.height, 400)
    }

    func testLoadKeepsAnImageWithoutOrientation() throws {
        let url = folder.appendingPathComponent("scan.jpg")
        try writeJPEG(width: 400, height: 300, orientation: nil, to: url)
        let image = try ImageFiles.load(url)
        XCTAssertEqual(image.width, 400)
        XCTAssertEqual(image.height, 300)
    }

    func testPagesWithFileNamesOutsideThePagesFolderAreDropped() throws {
        let pages = folder.appendingPathComponent("pages", isDirectory: true)
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: pages.appendingPathComponent("ok.png"))
        try Data("x".utf8).write(to: folder.appendingPathComponent("outside.png"))
        let manifest = """
            {"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","pages":[
              {"id":"\(UUID().uuidString)","fileName":"ok.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0},
              {"id":"\(UUID().uuidString)","fileName":"../outside.png","addedAt":"2026-11-01T10:00:00Z","imageVersion":0},
              {"id":"\(UUID().uuidString)","fileName":"..","addedAt":"2026-11-01T10:00:00Z","imageVersion":0}
            ]}
            """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent(DocumentSet.manifestName))
        let set = try DocumentSet.open(folder: folder)
        XCTAssertEqual(set.pages.map(\.fileName), ["ok.png"])
    }

    func testPlainFileNames() {
        XCTAssertTrue(DocumentSet.isPlainFileName("A1B2.png"))
        for bad in ["", ".", "..", "../x.png", "a/b.png", "/etc/passwd"] {
            XCTAssertFalse(DocumentSet.isPlainFileName(bad), bad)
        }
    }
}
