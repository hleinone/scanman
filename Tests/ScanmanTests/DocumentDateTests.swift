import XCTest
@testable import Scanman

final class DocumentDateTests: XCTestCase {
    func testStoredFormsKeepThePrecision() {
        XCTAssertEqual(DocumentDate(stored: "1987-03-14"), .day(year: 1987, month: 3, day: 14))
        XCTAssertEqual(DocumentDate(stored: "2022-07"), .month(year: 2022, month: 7))
        XCTAssertEqual(DocumentDate(stored: "2001"), .year(2001))
        XCTAssertEqual(DocumentDate(stored: ""), DocumentDate.none)
        XCTAssertEqual(DocumentDate(stored: "  "), DocumentDate.none)
        for stored in ["1987-03-14", "2022-07", "2001", "0950-03"] {
            XCTAssertEqual(DocumentDate(stored: stored).stored, stored)
        }
    }

    func testFinnishForm() {
        XCTAssertEqual(DocumentDate.day(year: 1987, month: 3, day: 14).finnish, "14.3.1987")
        XCTAssertEqual(DocumentDate.month(year: 2022, month: 7).finnish, "heinäkuu 2022")
        XCTAssertEqual(DocumentDate.month(year: 1950, month: 1).finnish, "tammikuu 1950")
        XCTAssertEqual(DocumentDate.year(2001).finnish, "2001")
        XCTAssertEqual(DocumentDate.none.finnish, "")
        XCTAssertEqual(DocumentDate.text("kesällä").finnish, "kesällä")
    }

    /// Dates typed before dates were picked get their stored form; what can't be read stays.
    func testTypedDatesAreRead() {
        XCTAssertEqual(DocumentDate(stored: "14.3.1987").stored, "1987-03-14")
        XCTAssertEqual(DocumentDate(stored: "05.01.1950").stored, "1950-01-05")
        XCTAssertEqual(DocumentDate(stored: "7/2022").stored, "2022-07")
        XCTAssertEqual(DocumentDate(stored: "7.2022").stored, "2022-07")
        XCTAssertEqual(DocumentDate(stored: " 1950 ").stored, "1950")
        // Not real dates, or not dates at all: kept as typed.
        for text in ["31.2.2000", "13/2022", "2022-13", "kesällä 1950", "1950-luku", "noin 1950", "12.3."] {
            XCTAssertEqual(DocumentDate(stored: text), .text(text), text)
            XCTAssertEqual(DocumentDate(stored: text).stored, text)
            XCTAssertEqual(DocumentDate(stored: text).precision, DocumentDate.Precision.none)
        }
    }

    /// Changing the precision keeps what's known.
    func testChangingPrecision() {
        let today = DocumentDate.calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let day = DocumentDate.day(year: 1987, month: 3, day: 14)
        XCTAssertEqual(day.with(precision: .month, today: today), .month(year: 1987, month: 3))
        XCTAssertEqual(day.with(precision: .year, today: today), .year(2000))
        XCTAssertEqual(day.with(precision: .none, today: today), DocumentDate.none)
        XCTAssertEqual(DocumentDate.year(1950).with(precision: .month, today: today), .month(year: 1950, month: 1))
        XCTAssertEqual(DocumentDate.year(1950).with(precision: .day, today: today), .day(year: 1950, month: 1, day: 1))
        XCTAssertEqual(DocumentDate.month(year: 1950, month: 7).with(precision: .day, today: today), .day(year: 1950, month: 7, day: 1))
        // From nothing (or unreadable text): today.
        XCTAssertEqual(DocumentDate.none.with(precision: .day, today: today), .day(year: 2026, month: 6, day: 15))
        XCTAssertEqual(DocumentDate.text("kesällä").with(precision: .year, today: today), .year(2026))
    }

    func testThePickersDateIsTheSameDay() {
        let day = DocumentDate.day(year: 1950, month: 1, day: 1)
        XCTAssertEqual(DocumentDate.day(from: day.pickerDate!), day)
    }

    /// The exports: ISO form in the Markdown and web page, Finnish in the PDF's subject.
    func testExportsUseTheRightForm() {
        var m = DocumentMetadata()
        m.date = "2022-07"
        let resolved = m.resolved(setName: "Kokoelma", textLanguage: "fi-FI")
        XCTAssertTrue(resolved.yamlFrontMatter.contains("date: \"2022-07\""))
        XCTAssertTrue(resolved.htmlMetaTags.contains("<meta name=\"date\" content=\"2022-07\">"))
        XCTAssertTrue((resolved.pdfInfo[kCGPDFContextSubject] as? String)?.contains("heinäkuu 2022") == true)
    }

    /// A set's typed date is read when the set is opened.
    func testASetsTypedDateIsMigratedWhenOpened() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ScanmanTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let set = try DocumentSet.open(folder: folder)
        var m = DocumentMetadata()
        m.date = "14.3.1987"
        set.setMetadata(m)
        XCTAssertEqual(try DocumentSet.open(folder: folder).metadata.date, "1987-03-14")
        m.date = "talvella"
        set.setMetadata(m)
        XCTAssertEqual(try DocumentSet.open(folder: folder).metadata.date, "talvella")
    }
}
