import XCTest
@testable import Scanman

final class LanguageNamesTests: XCTestCase {
    private let fi = Locale(identifier: "fi")
    private let en = Locale(identifier: "en_US")

    func testNamesLeaveOutTheRegion() {
        XCTAssertEqual(LanguageNames.name(for: "fi-FI", locale: fi), "Suomi")
        XCTAssertEqual(LanguageNames.name(for: "sv-SE", locale: fi), "Ruotsi")
        XCTAssertEqual(LanguageNames.name(for: "en-US", locale: en), "English")
        XCTAssertEqual(LanguageNames.name(for: "fi-FI", locale: fi, capitalized: false), "suomi")
    }

    func testVisionsOddVietnameseCodeGetsAName() {
        XCTAssertEqual(LanguageNames.name(for: "vi-VT", locale: fi), "Vietnam")
        XCTAssertEqual(LanguageNames.name(for: "vi-VT", locale: en), "Vietnamese")
    }

    func testScriptIsKeptWhenTheCodeHasOne() {
        XCTAssertNotEqual(LanguageNames.name(for: "zh-Hans", locale: en), LanguageNames.name(for: "zh-Hant", locale: en))
        XCTAssertTrue(LanguageNames.name(for: "zh-Hant", locale: en).hasPrefix("Chinese ("))
    }

    func testDialectIsInParentheses() {
        XCTAssertEqual(LanguageNames.name(for: "ars-SA", locale: en), "Arabic (Najdi)")
        XCTAssertFalse(LanguageNames.name(for: "ars-SA", locale: fi).contains("–"))
    }

    func testUnknownCodeFallsBackToTheCode() {
        XCTAssertEqual(LanguageNames.name(for: "qqq-ZZ", locale: fi), "qqq-ZZ")
    }

    func testCommonLanguagesComeFirst() {
        let groups = LanguageNames.pickerGroups(keeping: "fi-FI", locale: fi)
        // The kept selection counts even where Vision lacks it (as on some CI runners).
        XCTAssertEqual(groups.common, ["fi-FI", "sv-SE", "en-US"].filter { $0 == "fi-FI" || LanguageNames.supported.contains($0) })
        XCTAssertTrue(Set(groups.common).isDisjoint(with: groups.others))
        let names = groups.others.map { LanguageNames.name(for: $0, locale: fi) }
        XCTAssertEqual(names, names.sorted { $0.compare($1, locale: fi) == .orderedAscending })
    }

    func testPromptNamesTheLanguageInEnglish() {
        XCTAssertEqual(ClaudeTranscriber.languageName("fi-FI"), "Finnish")
        XCTAssertEqual(ClaudeTranscriber.languageName(""), "detect it")
    }
}
