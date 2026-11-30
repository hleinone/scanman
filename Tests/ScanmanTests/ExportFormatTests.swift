import XCTest
@testable import Scanman

final class ExportFormatTests: XCTestCase {
    func testExactlyTheFourExports() {
        XCTAssertEqual(ExportFormat.allCases, [.scansPDF, .textPDF, .markdownFolder, .websiteFolder])
        XCTAssertEqual(ExportFormat.allCases.map(\.title), [
            "Searchable PDF of the Scans",
            "PDF from the Document Text",
            "Markdown and Images (Folder)",
            "Website (Folder)",
        ])
        XCTAssertEqual(ExportFormat.allCases.filter(\.usesDocumentText), [.textPDF, .markdownFolder, .websiteFolder])
        for format in ExportFormat.allCases { XCTAssertFalse(format.help.isEmpty) }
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
    }
}
