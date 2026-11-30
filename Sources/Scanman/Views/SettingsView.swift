import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var scanner: ScannerService
    @AppStorage(AppSettings.detectEmphasisKey) private var detectEmphasis = false
    @AppStorage(AppSettings.defaultSetLanguageKey) private var defaultSetLanguage = AppSettings.defaultTextLanguage
    @AppStorage(AppLanguage.storageKey) private var appLanguage = AppLanguage.system.rawValue

    @State private var apiKeyDraft = ""
    @State private var hasAPIKey = false
    @State private var keyStatus: KeyStatus?
    @State private var testingKey = false

    private enum KeyStatus {
        case works
        case error(String)
    }

    var body: some View {
        Form {
            Section("General") {
                Picker("App language", selection: Binding(
                    get: { appLanguage },
                    set: { AppLanguage.choose(AppLanguage(rawValue: $0) ?? .system) }
                )) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(verbatim: language.menuTitle).tag(language.rawValue)
                    }
                }
            }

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
                DocumentLanguagePicker(title: "Default language for new sets", selection: $defaultSetLanguage)
                Toggle("Mark bold, italic and underlined words (experimental)", isOn: $detectEmphasis)
                    .help("In text read from the scans, mark words that look bold, slanted or underlined. It also marks some ordinary words, so check the text.")
            } header: {
                Text("Text recognition")
            } footer: {
                Text("Each document set has its own text language, chosen when you create the set. To change it later, use the language menu next to the set's name, or Control-click the set and choose Edit Set….")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            aiSection
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .onAppear { hasAPIKey = KeychainStore.hasAPIKey }
    }

    // MARK: AI assist

    private var aiSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("To get an API key:").font(.callout.weight(.semibold))
                Text("1. Sign in or create an account at the [Claude Console](https://platform.claude.com/).")
                Text("2. Add credit under [Billing](https://platform.claude.com/settings/billing). The API is pay as you go and separate from a Claude.ai subscription.")
                Text("3. Open [API keys](https://platform.claude.com/settings/keys), click Create key and name it, for example Scanman.")
                Text("4. Copy the key (it starts with sk-ant- and is shown only once), paste it below and click Save.")
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)

            // A bordered field, so the key and its placeholder start at the left like an
            // ordinary text field instead of hugging the right edge as grouped-form fields do.
            LabeledContent("API key") {
                SecureField("API key", text: $apiKeyDraft, prompt: Text(verbatim: "sk-ant-…"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
            }
            HStack {
                if hasAPIKey {
                    Label("Key saved in your Keychain", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("No key saved").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Remove", role: .destructive) { removeKey() }
                    .disabled(!hasAPIKey)
                Button("Save") { saveKey() }
                    .disabled(trimmedDraft.isEmpty)
            }
            HStack {
                Button {
                    testKey()
                } label: {
                    if testingKey {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Test Key")
                    }
                }
                .disabled(testingKey || (trimmedDraft.isEmpty && !hasAPIKey))
                .help("Sends one tiny request to Claude to check the key. This costs a tiny amount.")
                switch keyStatus {
                case .works:
                    Label("Key works", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .error(let message):
                    Text(message).foregroundStyle(.red).font(.caption)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case nil:
                    EmptyView()
                }
            }
        } header: {
            Text("AI assist")
        } footer: {
            Text("Page images are sent to Anthropic's Claude API only when you click Improve with AI, and each page costs a small amount. Test Key sends one tiny request, which costs a tiny amount.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var trimmedDraft: String {
        apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func saveKey() {
        do {
            try KeychainStore.saveAPIKey(trimmedDraft)
            apiKeyDraft = ""
            hasAPIKey = true
            keyStatus = nil
        } catch {
            keyStatus = .error(error.localizedDescription)
        }
    }

    private func removeKey() {
        do {
            try KeychainStore.deleteAPIKey()
            hasAPIKey = false
            keyStatus = nil
        } catch {
            keyStatus = .error(error.localizedDescription)
        }
    }

    /// Tests the key in the field, or the saved key if the field is empty.
    private func testKey() {
        guard let key = trimmedDraft.isEmpty ? KeychainStore.readAPIKey() : trimmedDraft else { return }
        testingKey = true
        keyStatus = nil
        Task { @MainActor in
            do {
                try await ClaudeTranscriber.testKey(key)
                keyStatus = .works
            } catch {
                keyStatus = .error(error.localizedDescription)
            }
            testingKey = false
        }
    }
}
