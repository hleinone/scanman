import SwiftUI
import AppKit

/// The language the app's own interface is shown in. macOS reads the choice from the
/// app's "AppleLanguages" default at launch, so changing it needs a restart.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = ""
    case english = "en"
    case finnish = "fi"
    case swedish = "sv"
    case german = "de"
    case french = "fr"
    case spanish = "es"

    static let storageKey = "appLanguage"
    private static let appleLanguagesKey = "AppleLanguages"

    var id: String { rawValue }

    /// Language names are shown in their own language; only "System Default" is translated.
    var menuTitle: String {
        switch self {
        case .system: return String(localized: "System Default")
        case .english: return "English"
        case .finnish: return "Suomi"
        case .swedish: return "Svenska"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .spanish: return "Español"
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
        case .english, .finnish, .swedish, .german, .french, .spanish: return rawValue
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

extension AppLanguage {
    /// Saves a new interface language and offers to restart, asking in the new language.
    static func choose(_ language: AppLanguage) {
        guard language != current else { return }
        language.apply()

        let alert = NSAlert()
        alert.messageText = language.string("Restart Scanman to change the language")
        alert.informativeText = language.string("The new language is used the next time Scanman starts.")
        alert.addButton(withTitle: language.string("Restart Now"))
        alert.addButton(withTitle: language.string("Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            relaunch()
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
                    NSAlert(error: error).runModal()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
