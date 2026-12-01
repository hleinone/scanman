import XCTest
import PDFKit
@testable import Scanman

@MainActor
final class MetadataTests: XCTestCase {
    private var details: DocumentMetadata {
        var m = DocumentMetadata()
        m.author = "Matti Meikäläinen"
        m.date = "1950-01-01"
        m.description = "Kyläkoulun \"historia\" ja\nmuistelmat"
        m.keywords = "koulu, kylä , , 1950-luku"
        m.source = "Kotiseutuarkisto: kokoelma\\kansio 3"
        return m.resolved(setName: "Kokoelma", textLanguage: "fi-FI")
    }

    func testDefaults() {
        let m = DocumentMetadata().resolved(setName: "Kokoelma", textLanguage: "fi-FI")
        XCTAssertEqual(m.title, "Kokoelma")
        XCTAssertEqual(m.language, "fi")
        var own = DocumentMetadata()
        own.title = " Oma otsikko "
        own.language = "sv"
        XCTAssertEqual(own.resolved(setName: "Kokoelma", textLanguage: "fi-FI").title, "Oma otsikko")
        XCTAssertEqual(own.resolved(setName: "Kokoelma", textLanguage: "fi-FI").language, "sv")
        XCTAssertEqual(details.keywordList, ["koulu", "kylä", "1950-luku"])
    }

    func testYAMLQuoting() {
        XCTAssertEqual(DocumentMetadata.yamlQuoted("tavallinen"), "\"tavallinen\"")
        XCTAssertEqual(DocumentMetadata.yamlQuoted("sanoi \"hei\""), "\"sanoi \\\"hei\\\"\"")
        XCTAssertEqual(DocumentMetadata.yamlQuoted("a\\b"), "\"a\\\\b\"")
        XCTAssertEqual(DocumentMetadata.yamlQuoted("rivi\ntoinen\tsarake"), "\"rivi\\ntoinen\\tsarake\"")
        XCTAssertEqual(DocumentMetadata.yamlQuoted("key: value # ei kommentti"), "\"key: value # ei kommentti\"")
        XCTAssertEqual(DocumentMetadata.yamlQuoted("\u{7}"), "\"\\x07\"")
    }

    func testFrontMatterHasOnlyTheFieldsWithAValue() {
        XCTAssertEqual(details.yamlFrontMatter, """
            ---
            title: "Kokoelma"
            author: "Matti Meikäläinen"
            date: "1950-01-01"
            lang: "fi"
            description: "Kyläkoulun \\"historia\\" ja\\nmuistelmat"
            keywords:
              - "koulu"
              - "kylä"
              - "1950-luku"
            source: "Kotiseutuarkisto: kokoelma\\\\kansio 3"
            ---


            """)
        XCTAssertEqual(DocumentMetadata().yamlFrontMatter, "")
        let markdown = RichExport.markdown("# Oma otsikko\n\nTeksti.", resolved: [:], metadata: details)
        XCTAssertTrue(markdown.hasPrefix("---\ntitle: \"Kokoelma\""))
        XCTAssertTrue(markdown.hasSuffix("---\n\n# Oma otsikko\n\nTeksti.\n"))
    }

    func testTheWebPageHead() {
        let html = RichExport.html(DocumentText.blocks(of: "# Oma otsikko\n\nTeksti.", markPageBreaks: false), resolved: [:],
                                   metadata: details)
        XCTAssertTrue(html.contains("<html lang=\"fi\">"))
        XCTAssertTrue(html.contains("<title>Kokoelma</title>"))
        XCTAssertTrue(html.contains("<meta name=\"author\" content=\"Matti Meikäläinen\">"))
        XCTAssertTrue(html.contains("<meta name=\"description\" content=\"Kyläkoulun &quot;historia&quot; ja\nmuistelmat\">"))
        XCTAssertTrue(html.contains("<meta name=\"keywords\" content=\"koulu, kylä, 1950-luku\">"))
        XCTAssertTrue(html.contains("<meta name=\"date\" content=\"1950-01-01\">"))
        XCTAssertTrue(html.contains("<meta name=\"dcterms.source\""))
        // Nothing of it in the visible page.
        let body = html.components(separatedBy: "<body>").last ?? ""
        for visible in ["Matti", "1.1.1950", "1950-luku", "Kotiseutuarkisto", "Kokoelma"] { XCTAssertFalse(body.contains(visible), visible) }
    }

    func testThePDFsDocumentInformation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scanman-meta-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try TextPDFExporter.export(blocks: DocumentText.blocks(of: "# Oma otsikko\n\nTeksti.", markPageBreaks: false),
                                   metadata: details, to: url)
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        let attributes = try XCTUnwrap(pdf.documentAttributes)
        XCTAssertEqual(attributes[PDFDocumentAttribute.titleAttribute] as? String, "Kokoelma")
        XCTAssertEqual(attributes[PDFDocumentAttribute.authorAttribute] as? String, "Matti Meikäläinen")
        XCTAssertEqual(attributes[PDFDocumentAttribute.creatorAttribute] as? String, "Scanman")
        let subject = try XCTUnwrap(attributes[PDFDocumentAttribute.subjectAttribute] as? String)
        XCTAssertTrue(subject.hasPrefix("Kyläkoulun \"historia\""))
        XCTAssertTrue(subject.contains(DocumentDate.day(year: 1950, month: 1, day: 1).displayed), subject)
        XCTAssertTrue(subject.contains("Kotiseutuarkisto"))
        let keywords = attributes[PDFDocumentAttribute.keywordsAttribute]
        XCTAssertTrue(String(describing: keywords).contains("1950-luku"), String(describing: keywords))
        let text = pdf.string ?? ""
        for visible in ["Matti", "1.1.1950", "1950-luku", "Kokoelma"] { XCTAssertFalse(text.contains(visible), visible) }
    }

    func testDetailsAreKeptWithTheSet() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let set = try DocumentSet.open(folder: folder)
        var m = DocumentMetadata()
        m.author = "Tekijä"
        set.setMetadata(m)
        XCTAssertEqual(try DocumentSet.open(folder: folder).metadata.author, "Tekijä")
        XCTAssertEqual(try DocumentSet.open(folder: folder).exportMetadata.title, set.name)
    }

    /// The year field takes each typed year as it's typed; anything else waits for the end.
    func testTypedYear() {
        XCTAssertEqual(DateDetailField.year("1950"), 1950)
        XCTAssertEqual(DateDetailField.year(" 19 "), 19)
        XCTAssertNil(DateDetailField.year("19x"))
        XCTAssertNil(DateDetailField.year("0"))
        XCTAssertNil(DateDetailField.year("10000"))
    }
}
