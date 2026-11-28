import SwiftUI
import AppKit

/// The language the app's own interface is shown in. macOS reads the choice from the
/// app's "AppleLanguages" default at launch, so changing it needs a restart.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = ""
    case english = "en"
    case finnish = "fi"

    static let storageKey = "appLanguage"
    private static let appleLanguagesKey = "AppleLanguages"

    var id: String { rawValue }

    /// Language names are shown in their own language; only "System Default" is translated.
    var menuTitle: String {
        switch self {
        case .system: return String(localized: "System Default")
        case .english: return "English"
        case .finnish: return "Suomi"
        }
    }

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    }

    /// Saves the choice for the next launch.
    func apply() {
        let defaults = UserDefaults.standard
        if self == .system {
            defaults.removeObject(forKey: Self.appleLanguagesKey)
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            defaults.set([rawValue], forKey: Self.appleLanguagesKey)
            defaults.set(rawValue, forKey: Self.storageKey)
        }
    }

    /// Code of the language the restart prompt should be written in.
    private var promptLocalization: String? {
        switch self {
        case .english, .finnish: return rawValue
        case .system:
            let available = Bundle.main.localizations.filter { $0 != "Base" }
            return Bundle.preferredLocalizations(from: available, forPreferences: Locale.preferredLanguages).first
        }
    }

    /// A string from the chosen language's table, so the restart prompt is already in that language.
    func string(_ key: String) -> String {
        if let code = promptLocalization,
           let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle.localizedString(forKey: key, value: key, table: nil)
        }
        return Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }
}

/// The Language menu in the menu bar.
struct LanguageCommands: Commands {
    @AppStorage(AppLanguage.storageKey) private var selection = AppLanguage.system.rawValue

    var body: some Commands {
        CommandMenu("Language") {
            Picker("Language", selection: Binding(
                get: { selection },
                set: { choose(AppLanguage(rawValue: $0) ?? .system) }
            )) {
                ForEach(AppLanguage.allCases) { language in
                    Text(verbatim: language.menuTitle).tag(language.rawValue)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
    }

    private func choose(_ language: AppLanguage) {
        guard language.rawValue != selection else { return }
        language.apply()
        selection = language.rawValue

        let alert = NSAlert()
        alert.messageText = language.string("Restart Scanman to change the language")
        alert.informativeText = language.string("The new language is used the next time Scanman starts.")
        alert.addButton(withTitle: language.string("Restart Now"))
        alert.addButton(withTitle: language.string("Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            Self.relaunch()
        }
    }

    /// Starts a fresh copy of the app, then quits this one. Everything is already saved,
    /// since document sets are written to disk on every change.
    private static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    let alert = NSAlert(error: error)
                    alert.runModal()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
