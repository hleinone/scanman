import XCTest
@testable import Scanman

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

    /// Every language the interface is translated into, English first.
    private let languages = ["en", "fi", "sv", "de", "fr", "es"]

    func testTablesHaveTheSameKeys() throws {
        let en = try table("en")
        XCTAssertFalse(en.isEmpty)
        for language in languages.dropFirst() {
            let other = try table(language)
            XCTAssertEqual(Set(en.keys).subtracting(other.keys).sorted(), [], "missing from \(language)")
            XCTAssertEqual(Set(other.keys).subtracting(en.keys).sorted(), [], "missing from en, in \(language)")
        }
    }

    /// The interface language picker offers every translation, and Info.plist lists them all.
    func testEveryTranslationIsOffered() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let lprojs = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Resources").path)
            .filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }
        XCTAssertEqual(Set(lprojs), Set(languages))
        XCTAssertEqual(Set(AppLanguage.allCases.map(\.rawValue).filter { !$0.isEmpty }), Set(languages))
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(Set(try XCTUnwrap(plist["CFBundleLocalizations"] as? [String])), Set(languages))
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
        for language in languages {
            for (key, value) in try table(language) {
                XCTAssertEqual(specifiers(value).sorted(), specifiers(key).sorted(), "\(language): \(key)")
                XCTAssertFalse(value.isEmpty, "\(language): empty translation for \(key)")
            }
        }
    }
}
