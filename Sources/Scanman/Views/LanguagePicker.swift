import SwiftUI

/// Names for Vision text-recognition languages, in the language the app is shown in.
enum LanguageNames {
    /// Codes Vision can read, looked up once.
    static let supported: [String] = PageAnalyzer.supportedLanguages()

    private static var uiLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// For the set's subtitle: the language name, or a phrase for automatic detection.
    static func subtitleName(for code: String) -> String {
        code.isEmpty ? String(localized: "language detected automatically") : name(for: code)
    }

    /// "Finnish (Finland)" / "suomi (Suomi)", or "Detect automatically" for "".
    static func name(for code: String) -> String {
        guard !code.isEmpty else { return String(localized: "Detect automatically") }
        return uiLocale.localizedString(forIdentifier: code) ?? code
    }
}

/// Picker of the document languages Vision supports, plus automatic detection.
struct DocumentLanguagePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: String

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Detect automatically").tag("")
            Divider()
            ForEach(choices, id: \.self) { code in
                Text(verbatim: LanguageNames.name(for: code)).tag(code)
            }
        }
    }

    /// Supported languages sorted by name, keeping a saved code that isn't in the list.
    private var choices: [String] {
        var codes = LanguageNames.supported
        if !selection.isEmpty, !codes.contains(selection) { codes.append(selection) }
        return codes.sorted {
            LanguageNames.name(for: $0).localizedStandardCompare(LanguageNames.name(for: $1)) == .orderedAscending
        }
    }
}
