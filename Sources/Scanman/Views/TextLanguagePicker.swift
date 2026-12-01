import SwiftUI

/// Picker of the document languages Vision supports, plus automatic detection. The most
/// likely languages come first, then the rest alphabetically.
struct TextLanguagePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: String

    var body: some View {
        let groups = LanguageNames.pickerGroups(keeping: selection)
        Picker(title, selection: $selection) {
            Text("Detect automatically").tag("")
            Divider()
            ForEach(groups.common, id: \.self) { code in
                Text(verbatim: LanguageNames.name(for: code)).tag(code)
            }
            if !groups.common.isEmpty { Divider() }
            ForEach(groups.others, id: \.self) { code in
                Text(verbatim: LanguageNames.name(for: code)).tag(code)
            }
        }
    }
}

extension View {
    /// After `set`'s text language was changed (in the toolbar or in Edit Set): asks whether
    /// to read all its pages again in the new language, while `set` isn't nil.
    func readAgainInNewLanguage(_ set: Binding<DocumentSet?>) -> some View {
        modifier(ReadAgainInNewLanguage(set: set))
    }
}

/// "Read all pages again in Finnish?": Read Again or Not Now. Pages already read keep their
/// text until then.
private struct ReadAgainInNewLanguage: ViewModifier {
    @Binding var set: DocumentSet?

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: Binding(get: { set != nil }, set: { if !$0 { set = nil } })) {
            Button("Read Again") { set?.readAllAgain(); set = nil }
            Button("Not Now", role: .cancel) { set = nil }
        } message: {
            Text(message)
        }
    }

    private var title: String {
        let code = set?.textLanguage ?? ""
        if code.isEmpty { return String(localized: "Read all pages again with automatic language detection?") }
        return String(localized: "Read all pages again in \(LanguageNames.name(for: code, capitalized: false))?")
    }

    /// Reading again replaces the pages' recognized text; after combining, never the document text.
    private var message: String {
        let kept = String(localized: "Pages you've corrected by hand keep your text.")
        guard set?.isCombined == true else { return kept }
        return kept + " " + String(localized: "The document text isn't changed: Read Again on a page updates its section of it.")
    }
}
