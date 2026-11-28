import XCTest

/// Checks the translation tables in Resources/ against each other.
final class LocalizationTests: XCTestCase {
    private func table(_ language: String) throws -> [String: String] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try XCTUnwrap(plist as? [String: String], "\(language) table isn't a strings file")
    }

    /// Format specifiers such as %@, %lld, %1$@ or %.0f, in order.
    private func specifiers(_ s: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"%(\d+\$)?[-+ #0]*\d*(\.\d+)?(hh|h|ll|l|q|z|t|j)?[@dDiuUxXoOfeEgGcCsSpaAF%]"#)
        let range = NSRange(s.startIndex..., in: s)
        return regex.matches(in: s, range: range)
            .map { String(s[Range($0.range, in: s)!]) }
            .filter { $0 != "%%" }
    }

    func testTablesHaveTheSameKeys() throws {
        let en = try table("en"), fi = try table("fi")
        XCTAssertFalse(en.isEmpty)
        XCTAssertEqual(Set(en.keys).subtracting(fi.keys).sorted(), [], "missing from fi")
        XCTAssertEqual(Set(fi.keys).subtracting(en.keys).sorted(), [], "missing from en")
    }

    func testFormatSpecifiersMatch() throws {
        for (language, table) in [("en", try table("en")), ("fi", try table("fi"))] {
            for (key, value) in table {
                XCTAssertEqual(specifiers(value).sorted(), specifiers(key).sorted(), "\(language): \(key)")
                XCTAssertFalse(value.isEmpty, "\(language): empty translation for \(key)")
            }
        }
    }
}
