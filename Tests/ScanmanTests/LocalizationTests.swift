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

    /// Every key is a string literal somewhere in the app's code, so text left over from
    /// removed features doesn't linger in the tables. An interpolation `\(…)` in the code
    /// stands for each format specifier of the key.
    func testEveryKeyIsUsed() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        var code = ""
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        for case let url as URL in files where url.pathExtension == "swift" {
            code += try String(contentsOf: url, encoding: .utf8) + "\n"
        }
        let specifier = try NSRegularExpression(pattern: #"%(\d+\$)?[-+ #0]*\d*(\.\d+)?(hh|h|ll|l|q|z|t|j)?[@dDiuUxXoOfeEgGcCsSpaAF%]"#)
        let unused = try table("en").keys.filter { key in
            let ns = key as NSString
            var fragments: [String] = []
            var start = 0
            for match in specifier.matches(in: key, range: NSRange(location: 0, length: ns.length)) {
                fragments.append(ns.substring(with: NSRange(location: start, length: match.range.location - start)))
                start = NSMaxRange(match.range)
            }
            fragments.append(ns.substring(from: start))
            // As written in Swift source: quotes, backslashes and line breaks escaped.
            let literal = fragments.map {
                NSRegularExpression.escapedPattern(for: $0.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n"))
            }
            let pattern = "\"" + literal.joined(separator: #"\\\([^\n]*?\)"#) + "\""
            return code.range(of: pattern, options: .regularExpression) == nil
        }
        XCTAssertEqual(unused.sorted(), [], "keys no source file uses")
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
