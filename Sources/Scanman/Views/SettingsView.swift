import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var scanner: ScannerService
    @AppStorage(AppSettings.ocrLanguageKey) private var ocrLanguage = AppSettings.defaultOCRLanguage
    @State private var languages: [String] = []
    @State private var apiKeyDraft = ""
    @State private var hasAPIKey = false
    @State private var keyError: String?

    var body: some View {
        Form {
            Section("Scanning") {
                Picker("Resolution", selection: $scanner.resolution) {
                    Text("150 dpi (fast)").tag(150)
                    Text("300 dpi (recommended)").tag(300)
                    Text("600 dpi (small or faint writing)").tag(600)
                }
                Picker("Color", selection: $scanner.colorMode) {
                    ForEach(ScannerService.ColorMode.allCases) { Text($0.label).tag($0) }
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
            Section {
                SecureField("API key", text: $apiKeyDraft, prompt: Text(hasAPIKey ? "Saved in your Keychain" : "sk-ant-…"))
                HStack {
                    if hasAPIKey {
                        Label("Key saved", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Text("No key saved").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) { removeKey() }
                        .disabled(!hasAPIKey)
                    Button("Save") { saveKey() }
                        .disabled(apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let keyError {
                    Text(keyError).foregroundStyle(.red).font(.caption)
                }
            } header: {
                Text("AI assist")
            } footer: {
                Text("Page images are sent to Anthropic's Claude API only when you press Improve with AI. You need your own API key from console.anthropic.com; each page costs a small amount.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear {
            languages = PageAnalyzer.supportedLanguages()
            hasAPIKey = KeychainStore.hasAPIKey
        }
    }

    private func saveKey() {
        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try KeychainStore.saveAPIKey(key)
            apiKeyDraft = ""
            hasAPIKey = true
            keyError = nil
        } catch {
            keyError = error.localizedDescription
        }
    }

    private func removeKey() {
        do {
            try KeychainStore.deleteAPIKey()
            hasAPIKey = false
            keyError = nil
        } catch {
            keyError = error.localizedDescription
        }
    }

    private func displayName(_ code: String) -> String {
        // Name languages in the language the app is shown in.
        let uiLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let name = uiLocale.localizedString(forIdentifier: code) ?? code
        return "\(name) (\(code))"
    }
}
