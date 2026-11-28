import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var scanner: ScannerService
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
            } header: {
                Text("Text recognition")
            } footer: {
                Text("Each document set has its own text language, chosen when you create the set. To change it later, right-click the set and choose Edit Set….")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                Text("3. Open [API Keys](https://platform.claude.com/settings/keys), press Create key and name it, for example, Scanman.")
                Text("4. Copy the key (it starts with sk-ant- and is shown only once), paste it below and press Save.")
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)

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
                    Text(message).foregroundStyle(.red).font(.caption).fixedSize(horizontal: false, vertical: true)
                case nil:
                    EmptyView()
                }
            }
        } header: {
            Text("AI assist")
        } footer: {
            Text("Page images are sent to Anthropic's Claude API only when you press Improve with AI, and each page costs a small amount. Test Key sends one tiny request, which costs a tiny amount.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
