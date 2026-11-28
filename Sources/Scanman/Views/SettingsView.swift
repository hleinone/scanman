import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var scanner: ScannerService
    @AppStorage(AppSettings.ocrLanguageKey) private var ocrLanguage = AppSettings.defaultOCRLanguage
    @State private var languages: [String] = []

    var body: some View {
        Form {
            Section("Scanning") {
                Picker("Resolution", selection: $scanner.resolution) {
                    Text("150 dpi (fast)").tag(150)
                    Text("300 dpi (recommended)").tag(300)
                    Text("600 dpi (small or faint writing)").tag(600)
                }
                Picker("Color", selection: $scanner.colorMode) {
                    ForEach(ScannerService.ColorMode.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Section {
                Picker("Language", selection: $ocrLanguage) {
                    Text("Detect automatically").tag("")
                    ForEach(languages, id: \.self) { code in
                        Text(displayName(code)).tag(code)
                    }
                }
            } header: {
                Text("Text recognition")
            } footer: {
                Text("Pick the language your documents are written in for the best results. Changes apply to pages read from now on; use Read Again to redo a page.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { languages = PageAnalyzer.supportedLanguages() }
    }

    private func displayName(_ code: String) -> String {
        let name = Locale.current.localizedString(forIdentifier: code) ?? code
        return "\(name) (\(code))"
    }
}
