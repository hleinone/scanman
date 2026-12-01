import XCTest
import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
@testable import Scanman

final class RichExportTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ScanmanExport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A 400×600 page: white, with a red block at x 100...300, y 200...400 (top-first).
    private func writePage(_ name: String) throws -> URL {
        let ctx = CGContext(data: nil, width: 400, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 600))
        ctx.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
        ctx.fill(CGRect(x: 100, y: 600 - 400, width: 200, height: 200))
        let url = folder.appendingPathComponent(name)
        try ImageFiles.writePNG(ctx.makeImage()!, to: url, dpi: nil)
        return url
    }

    private let text = """
    # Kylän koulu
    Kappale **lihavalla** ja *kursiivilla*.
    ![Valokuva talosta](figure:aa1111)
    - yksi
    - kaksi
    ![Ei aluetta](figure:zz9999)
    """

    func testBlocks() {
        let blocks = DocumentText.blocks(of: text + "\n" + DocumentText.markerLine(page: 2) + "\n1. eka", markPageBreaks: true)
        XCTAssertEqual(blocks, [
            .heading(level: 1, [.text("Kylän koulu")]),
            .paragraph([.text("Kappale "), .strong([.text("lihavalla")]), .text(" ja "), .emphasis([.text("kursiivilla")]), .text(".")]),
            .image(description: "Valokuva talosta", target: "figure:aa1111"),
            .list(.init(ordered: false, items: [.init(blocks: [.paragraph([.text("yksi")])]), .init(blocks: [.paragraph([.text("kaksi")])])])),
            .image(description: "Ei aluetta", target: "figure:zz9999"),
            .pageMarker(2),
            .list(.init(ordered: true, items: [.init(blocks: [.paragraph([.text("eka")])])])),
        ])
    }

    func testResolvingNamesCropsPerPage() {
        let blocks = DocumentText.blocks(of: "![a](figure:a1)\n![b](figure:b2)\n![c](figure:c3)\n![a again](figure:a1)", markPageBreaks: false)
        let url = URL(fileURLWithPath: "/tmp/x.png")
        let pages: [(figures: [Figure], imageURL: URL?)] = [
            ([Figure(id: "b2", rect: .zero, source: .user)], url),
            ([Figure(id: "a1", rect: .zero, source: .ai), Figure(id: "c3", rect: .zero, source: .user)], url),
        ]
        let resolved = RichExport.resolve(blocks, pages: pages)
        XCTAssertEqual(resolved["a1"]?.fileName, "p2-fig1.jpg")
        XCTAssertEqual(resolved["b2"]?.fileName, "p1-fig1.jpg")
        XCTAssertEqual(resolved["c3"]?.fileName, "p2-fig2.jpg")
        // A page without its image file has nothing to give.
        XCTAssertTrue(RichExport.resolve(blocks, pages: [(pages[0].figures, nil)]).isEmpty)
    }

    func testMarkdownAndHTML() throws {
        let page = try writePage("p1.png")
        let figure = Figure(id: "aa1111", rect: CGRect(x: 0.25, y: 1.0 / 3, width: 0.5, height: 1.0 / 3), source: .user)
        let blocks = DocumentText.blocks(of: text, markPageBreaks: true)
        let resolved = RichExport.resolve(blocks, pages: [([figure], page)])
        // The Markdown as written, with the image tags pointing at the crops; one without an
        // image is left out.
        let markdown = RichExport.markdown(text, resolved: resolved)
        XCTAssertEqual(markdown, """
        # Kylän koulu
        Kappale **lihavalla** ja *kursiivilla*.
        ![Valokuva talosta](images/p1-fig1.jpg)
        - yksi
        - kaksi

        """)
        let html = RichExport.html(blocks, resolved: resolved, metadata: DocumentMetadata().resolved(setName: "Kylä & Koulu", textLanguage: "fi-FI"))
        XCTAssertTrue(html.contains("<html lang=\"fi\">"))
        XCTAssertTrue(html.contains("<title>Kylä &amp; Koulu</title>"))
        XCTAssertTrue(html.contains("<h1>Kylän koulu</h1>"))
        XCTAssertTrue(html.contains("<p>Kappale <strong>lihavalla</strong> ja <em>kursiivilla</em>.</p>"))
        XCTAssertTrue(html.contains("<img src=\"images/p1-fig1.jpg\" alt=\"Valokuva talosta\">"))
        XCTAssertTrue(html.contains("<ul>\n<li>yksi</li>\n<li>kaksi</li>\n</ul>"))
        XCTAssertFalse(html.contains("zz9999"))

        // The crop is the red block, from the full-resolution scan.
        let images = folder.appendingPathComponent("images")
        try RichExport.writeCrops(resolved, to: images)
        let crop = try ImageFiles.load(images.appendingPathComponent("p1-fig1.jpg"))
        XCTAssertEqual(crop.width, 200)
        XCTAssertEqual(crop.height, 200)
    }

    func testTextPDFIncludesHeadingsAndImages() throws {
        let page = try writePage("p1.png")
        let figure = Figure(id: "aa1111", rect: CGRect(x: 0.25, y: 1.0 / 3, width: 0.5, height: 1.0 / 3), source: .user)
        let blocks = DocumentText.blocks(of: text, markPageBreaks: false)
        let crops = RichExport.crops(RichExport.resolve(blocks, pages: [([figure], page)]))
        XCTAssertEqual(crops.count, 1)
        let url = folder.appendingPathComponent("text.pdf")
        try TextPDFExporter.export(blocks: blocks, images: crops, metadata: DocumentMetadata().resolved(setName: "Testi", textLanguage: ""), to: url)
        let pdf = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertEqual(pdf.numberOfPages, 1)
        // Render the page and look for the red of the image.
        let pdfPage = try XCTUnwrap(pdf.page(at: 1))
        let ctx = CGContext(data: nil, width: 300, height: 424, bitsPerComponent: 8, bytesPerRow: 300 * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 424))
        ctx.scaleBy(x: 300 / 595.28, y: 424 / 841.89)
        ctx.drawPDFPage(pdfPage)
        let data = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        var red = 0
        for i in stride(from: 0, to: 300 * 424 * 4, by: 4) where data[i] > 180 && data[i + 1] < 80 && data[i + 2] < 80 { red += 1 }
        XCTAssertGreaterThan(red, 500, "the image is drawn")
    }
}

/// The set's name is the exports' name and title in their metadata only; the document text's
/// own first heading is the only title inside.
final class ExportTitleTests: XCTestCase {
    private let text = "# Ainon matka Turkuun\n\nEnsimmäinen kappale."

    func testTheWebPageHasTheTitleOnce() {
        let blocks = DocumentText.blocks(of: text, markPageBreaks: false)
        let html = RichExport.html(blocks, resolved: [:], metadata: DocumentMetadata().resolved(setName: "Kokoelman nimi", textLanguage: "fi-FI"))
        XCTAssertTrue(html.contains("<title>Kokoelman nimi</title>"))
        XCTAssertEqual(html.components(separatedBy: "Kokoelman nimi").count - 1, 1, "only in <title>")
        let body = html.components(separatedBy: "<body>").last ?? ""
        XCTAssertTrue(body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<h1>Ainon matka Turkuun</h1>"), body)
    }

    func testTheMarkdownHasNoAddedTitle() {
        XCTAssertTrue(RichExport.markdown(text, resolved: [:]).hasPrefix("# Ainon matka Turkuun\n"))
    }

    func testThePDFStartsWithTheDocumentsOwnHeadingAndHasTheSetNameAsTitle() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scanman-title-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try TextPDFExporter.export(blocks: DocumentText.blocks(of: text, markPageBreaks: false), metadata: DocumentMetadata().resolved(setName: "Kokoelman nimi", textLanguage: ""), to: url)
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, "Kokoelman nimi")
        let first = try XCTUnwrap(pdf.page(at: 0)?.string)
        XCTAssertTrue(first.hasPrefix("Ainon matka Turkuun"), first)
        XCTAssertFalse(first.contains("Kokoelman nimi"))
    }
}
