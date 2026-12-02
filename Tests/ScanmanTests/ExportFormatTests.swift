import XCTest
@testable import Scanman

final class ExportFormatTests: XCTestCase {
    func testExactlyTheFourExports() {
        XCTAssertEqual(ExportFormat.allCases, [.scansPDF, .textPDF, .markdown, .website])
        XCTAssertEqual(ExportFormat.allCases.map(\.title), [
            "Searchable PDF of the Scans",
            "PDF from the Document Text",
            "Markdown",
            "Web Page (index.html)",
        ])
        for format in ExportFormat.allCases { XCTAssertFalse(format.help.isEmpty) }
    }

    func testEverythingGoesIntoOneFolderNamedAfterTheTitle() {
        let export = Export(formats: Set(ExportFormat.allCases), destination: URL(fileURLWithPath: "/tmp/Out", isDirectory: true),
                            title: "Kesämökin kirjeet")
        XCTAssertEqual(export.folder.path, "/tmp/Out/Kesämökin kirjeet")
        XCTAssertEqual(export.orderedFormats.map { export.file($0).path }, [
            "/tmp/Out/Kesämökin kirjeet/Kesämökin kirjeet (original).pdf",
            "/tmp/Out/Kesämökin kirjeet/Kesämökin kirjeet.pdf",
            "/tmp/Out/Kesämökin kirjeet/Kesämökin kirjeet.md",
            "/tmp/Out/Kesämökin kirjeet/index.html",
        ])
        XCTAssertEqual(export.imagesFolder?.path, "/tmp/Out/Kesämökin kirjeet/images")
        XCTAssertEqual(export.contents, ["Kesämökin kirjeet (original).pdf", "Kesämökin kirjeet.pdf",
                                         "Kesämökin kirjeet.md", "index.html", "images/"])
    }

    /// Markdown and the web page share one images folder; the PDFs alone need none.
    func testImagesFolderOnlyForMarkdownOrWebPage() {
        let out = URL(fileURLWithPath: "/tmp/Out", isDirectory: true)
        XCTAssertNil(Export(formats: [.scansPDF, .textPDF], destination: out, title: "A").imagesFolder)
        XCTAssertEqual(Export(formats: [.markdown], destination: out, title: "A").imagesFolder?.path, "/tmp/Out/A/images")
        XCTAssertEqual(Export(formats: [.website], destination: out, title: "A").contents, ["index.html", "images/"])
    }

    /// The title is made safe as a folder name, and an empty one still gets a name.
    func testTitleAsFolderName() {
        let out = URL(fileURLWithPath: "/tmp/Out", isDirectory: true)
        XCTAssertEqual(Export(formats: [.textPDF], destination: out, title: "Kirje 3/4: vastaus").name, "Kirje 3-4- vastaus")
        XCTAssertEqual(Export(formats: [.textPDF], destination: out, title: "  ").name, "Untitled")
    }

    func testSettingsRememberTheFormats() {
        let saved = UserDefaults.standard.object(forKey: ExportSettings.formatsKey)
        defer { UserDefaults.standard.set(saved, forKey: ExportSettings.formatsKey) }
        UserDefaults.standard.removeObject(forKey: ExportSettings.formatsKey)
        XCTAssertEqual(ExportSettings.formats, ExportSettings.defaultFormats)
        ExportSettings.formats = [.website, .scansPDF]
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: ExportSettings.formatsKey), ["scansPDF", "website"])
        XCTAssertEqual(ExportSettings.formats, [.scansPDF, .website])
    }

    /// Every title and tooltip has a Finnish translation.
    func testFinnishLabels() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/fi.lproj/Localizable.strings")
        let fi = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
        for format in ExportFormat.allCases {
            XCTAssertNotNil(fi[format.title], format.title)
            XCTAssertNotNil(fi[format.help], format.help)
            XCTAssertNotEqual(fi[format.help], format.help)
        }
        XCTAssertEqual(fi["Searchable PDF of the Scans"], "Haettava PDF skannatuista sivuista")
        XCTAssertEqual(fi["%@ (original).pdf"], "%@ (alkuperäinen).pdf")
    }
}
