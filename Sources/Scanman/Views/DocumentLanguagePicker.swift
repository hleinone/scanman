import SwiftUI

/// Picker of the document languages Vision supports, plus automatic detection. The most
/// likely languages come first, then the rest alphabetically.
struct DocumentLanguagePicker: View {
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
