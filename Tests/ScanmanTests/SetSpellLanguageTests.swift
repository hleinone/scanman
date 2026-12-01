import XCTest
import AppKit
@testable import Scanman

/// While a set is shown, the spell checker uses the set's language (if macOS has it), with
/// automatic language detection off; afterwards the user's own setting comes back.
@MainActor
final class SetSpellLanguageTests: XCTestCase {
    private let checker = NSSpellChecker.shared
    private var original: (Bool, String)!

    override func setUp() async throws {
        original = (checker.automaticallyIdentifiesLanguages, checker.language())
        checker.automaticallyIdentifiesLanguages = true
        checker.setLanguage("en")
    }

    override func tearDown() async throws {
        checker.automaticallyIdentifiesLanguages = original.0
        checker.setLanguage(original.1)
    }

    /// Words the shared checker, as an editor would use it (no explicit language), flags.
    private func flagged(_ text: String) -> [String] {
        var words: [String] = []
        var location = 0
        while location < (text as NSString).length {
            let range = checker.checkSpelling(of: text, startingAt: location, language: nil, wrap: false,
                                              inSpellDocumentWithTag: 0, wordCount: nil)
            if range.location == NSNotFound { break }
            words.append((text as NSString).substring(with: range))
            location = NSMaxRange(range)
        }
        return words
    }

    func testSetLanguageIsUsedAndRestored() throws {
        try XCTSkipUnless(NSSpellCheckerProxy.shared.knows("fi"), "no Finnish dictionary on this Mac")
        // Some Macs (GitHub's runners) list Finnish but don't check with it.
        try XCTSkipUnless(checker.checkSpelling(of: "house", startingAt: 0, language: "fi", wrap: false,
                                                inSpellDocumentWithTag: 0, wordCount: nil).location != NSNotFound,
                          "the Finnish dictionary doesn't check spelling on this Mac")
        let owner = UUID()
        SetSpellLanguage.shared.use("fi-FI", owner: owner)
        XCTAssertEqual(checker.language(), "fi")
        XCTAssertFalse(checker.automaticallyIdentifiesLanguages)
        // English and Swedish words are unknown in a Finnish set; Finnish ones aren't.
        let words = flagged("Tämä on suomea ja house och huset")
        XCTAssertTrue(words.contains("house"))
        XCTAssertTrue(words.contains("huset"))
        XCTAssertFalse(words.contains("suomea"))

        SetSpellLanguage.shared.release(owner: owner)
        XCTAssertEqual(checker.language(), "en")
        XCTAssertTrue(checker.automaticallyIdentifiesLanguages)
    }

    func testSwitchingSetsInEitherOrder() throws {
        try XCTSkipUnless(NSSpellCheckerProxy.shared.knows("fi") && NSSpellCheckerProxy.shared.knows("sv"))
        let first = UUID(), second = UUID()
        SetSpellLanguage.shared.use("fi-FI", owner: first)
        // The next set's view can appear before the previous one is gone.
        SetSpellLanguage.shared.use("sv-SE", owner: second)
        SetSpellLanguage.shared.release(owner: first)
        XCTAssertEqual(checker.language(), "sv")
        XCTAssertFalse(checker.automaticallyIdentifiesLanguages)
        SetSpellLanguage.shared.release(owner: second)
        XCTAssertEqual(checker.language(), "en")
        XCTAssertTrue(checker.automaticallyIdentifiesLanguages)
    }

    func testNoDictionaryOrNoLanguageKeepsAutomaticDetection() throws {
        let owner = UUID()
        for code in ["", "xx-XX"] {
            SetSpellLanguage.shared.use(code, owner: owner)
            XCTAssertTrue(checker.automaticallyIdentifiesLanguages, code)
            XCTAssertEqual(checker.language(), "en", code)
        }
        SetSpellLanguage.shared.release(owner: owner)
        XCTAssertNil(NSSpellCheckerProxy.shared.language(forTextLanguage: "xx-XX"))
        XCTAssertNil(NSSpellCheckerProxy.shared.language(forTextLanguage: ""))
    }
}
