import Foundation

/// Names of the text-recognition languages. The codes come from Apple's Vision framework
/// (`VNRecognizeTextRequest.supportedRecognitionLanguages()`, e.g. "fi-FI", "zh-Hant",
/// "vi-VT"); the names come from the system's own language names (`Locale`).
enum LanguageNames {
    /// Codes Vision can read, looked up once.
    static let supported: [String] = PageAnalyzer.supportedLanguages()

    /// Shown first in the picker, before the rest in alphabetical order: the languages
    /// Scanman's documents are most likely written in.
    static let common = [AppSettings.defaultTextLanguage, "sv-SE", "en-US"]

    static var uiLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// For the set's subtitle: the language name, or a phrase for automatic detection.
    static func subtitleName(for code: String) -> String {
        code.isEmpty ? String(localized: "language detected automatically") : name(for: code)
    }

    /// "Suomi", "Kiina (perinteinen)", "Arabia (najd)", or "Detect automatically" for "".
    /// Only the language (and a script written in the code) is named, not the region:
    /// Vision has one variant per language, and some of its regions aren't real ("vi-VT").
    /// `capitalized: false` gives the form for the middle of a sentence ("suomi").
    static func name(for code: String, locale: Locale = uiLocale, capitalized: Bool = true) -> String {
        guard !code.isEmpty else { return String(localized: "Detect automatically") }
        let parts = code.split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
        guard let language = parts.first, var name = locale.localizedString(forLanguageCode: language) else {
            return code
        }
        // "arabia – najd" / "Arabic, Najdi" → "arabia (najd)" / "Arabic (Najdi)".
        for separator in [" – ", ", "] {
            if let range = name.range(of: separator) {
                name = name[..<range.lowerBound] + " (" + name[range.upperBound...] + ")"
                break
            }
        }
        if parts.count > 1, parts[1].count == 4, let script = locale.localizedString(forScriptCode: parts[1]) {
            name += " (\(script))"
        }
        guard capitalized, let first = name.first else { return name }
        return first.uppercased() + name.dropFirst()
    }

    /// Picker order: `common` (those Vision supports) first, then the rest by name, keeping
    /// a saved code that isn't supported.
    static func pickerGroups(keeping selection: String, locale: Locale = uiLocale) -> (common: [String], others: [String]) {
        var codes = supported
        if !selection.isEmpty, !codes.contains(selection) { codes.append(selection) }
        let top = common.filter(codes.contains)
        let rest = codes.filter { !top.contains($0) }.sorted {
            name(for: $0, locale: locale).compare(name(for: $1, locale: locale), locale: locale) == .orderedAscending
        }
        return (top, rest)
    }
}
