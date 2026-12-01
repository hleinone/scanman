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

    /// Only the stored forms are stored dates.
    func testOtherTextIsNoStoredDate() {
        for text in ["14.3.1987", "7/2022", "2022-13", "31.2.2000", "kesällä 1950", "1950-luku", "noin 1950", "12.3."] {
            XCTAssertEqual(DocumentDate(stored: text), DocumentDate.none, text)
        }
    }

    func testShownInTheAppsLanguage() {
        let fi = Locale(identifier: "fi"), en = Locale(identifier: "en_US")
        XCTAssertEqual(DocumentDate.day(year: 1987, month: 3, day: 14).displayed(in: fi), "14.3.1987")
        XCTAssertEqual(DocumentDate.month(year: 2022, month: 7).displayed(in: fi), "heinäkuu 2022")
        XCTAssertEqual(DocumentDate.month(year: 1950, month: 1).displayed(in: fi), "tammikuu 1950")
        XCTAssertEqual(DocumentDate.day(year: 1987, month: 3, day: 14).displayed(in: en), "Mar 14, 1987")
        XCTAssertEqual(DocumentDate.month(year: 2022, month: 7).displayed(in: en), "July 2022")
        XCTAssertEqual(DocumentDate.year(2001).displayed(in: en), "2001")
        XCTAssertEqual(DocumentDate.none.displayed(in: fi), "")
        XCTAssertEqual(DocumentDate.monthName(7, in: fi), "heinäkuu")
    }

    /// Dates as written (typed in the day field, or quoted by Claude) are read.
    func testTypedDatesAreRead() {
        XCTAssertEqual(DocumentDate(typed: "14.3.1987").stored, "1987-03-14")
        XCTAssertEqual(DocumentDate(typed: "05.01.1950").stored, "1950-01-05")
        XCTAssertEqual(DocumentDate(typed: "7/2022").stored, "2022-07")
        XCTAssertEqual(DocumentDate(typed: "7.2022").stored, "2022-07")
        XCTAssertEqual(DocumentDate(typed: " 1950 ").stored, "1950")
        XCTAssertEqual(DocumentDate(typed: "1987-03-14").stored, "1987-03-14")
        XCTAssertEqual(DocumentDate.day(year: 1987, month: 3, day: 14).typed, "14.3.1987")
        XCTAssertEqual(DocumentDate(typed: DocumentDate.day(year: 1950, month: 1, day: 1).typed), .day(year: 1950, month: 1, day: 1))
        // Not real dates, or not dates at all.
        for text in ["31.2.2000", "13/2022", "2022-13", "kesällä 1950", "1950-luku", "noin 1950", "12.3."] {
            XCTAssertEqual(DocumentDate(typed: text), DocumentDate.none, text)
        }
    }

    /// Changing the precision keeps what's known.
    func testChangingPrecision() {
        let today = DocumentDate.calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!
        let day = DocumentDate.day(year: 1987, month: 3, day: 14)
        XCTAssertEqual(day.with(precision: .month, today: today), .month(year: 1987, month: 3))
        XCTAssertEqual(day.with(precision: .year, today: today), .year(1987))
        XCTAssertEqual(day.with(precision: .none, today: today), DocumentDate.none)
        XCTAssertEqual(DocumentDate.year(1950).with(precision: .month, today: today), .month(year: 1950, month: 1))
        XCTAssertEqual(DocumentDate.year(1950).with(precision: .day, today: today), .day(year: 1950, month: 1, day: 1))
        XCTAssertEqual(DocumentDate.month(year: 1950, month: 7).with(precision: .day, today: today), .day(year: 1950, month: 7, day: 1))
        // From nothing: today.
        XCTAssertEqual(DocumentDate.none.with(precision: .day, today: today), .day(year: 2026, month: 6, day: 15))
        XCTAssertEqual(DocumentDate.none.with(precision: .year, today: today), .year(2026))
    }

    func testThePickersDateIsTheSameDay() {
        let day = DocumentDate.day(year: 1950, month: 1, day: 1)
        XCTAssertEqual(DocumentDate.day(from: day.pickerDate!), day)
    }

    /// The exports: ISO form in the Markdown and web page, the app's language in the PDF's subject.
    func testExportsUseTheRightForm() {
        var m = DocumentMetadata()
        m.date = "2022-07"
        let resolved = m.resolved(setName: "Kokoelma", textLanguage: "fi-FI")
        XCTAssertTrue(resolved.yamlFrontMatter.contains("date: \"2022-07\""))
        XCTAssertTrue(resolved.htmlMetaTags.contains("<meta name=\"date\" content=\"2022-07\">"))
        XCTAssertTrue((resolved.pdfInfo[kCGPDFContextSubject] as? String)?.contains(resolved.documentDate.displayed) == true)
    }
}
