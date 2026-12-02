import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when started with `swift run` instead of from the .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ScanmanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = Library()
    @StateObject private var scanner = ScannerService()

    init() {
        AppSettings.migrateLegacyDefaults()
    }

    var body: some Scene {
        WindowGroup("Scanman") {
            ContentView()
                .environmentObject(library)
                .environmentObject(scanner)
                .frame(minWidth: 960, minHeight: 620)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Scanman") { AboutPanel.show() }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Document Set") {
                    NotificationCenter.default.post(name: .newDocumentSet, object: nil)
                }
                .keyboardShortcut("n")
            }
        }

        Settings {
            SettingsView()
                .environmentObject(library)
                .environmentObject(scanner)
        }
    }
}

extension Notification.Name {
    static let newDocumentSet = Notification.Name("ScanmanNewDocumentSet")
}

enum AppSettings {
    /// Text language preselected for new document sets: the one last chosen for a set (a
    /// Vision language code, or "" for automatic detection). (The key name is from when this
    /// was one global setting.)
    static let defaultSetLanguageKey = "ocrLanguage"
    /// Finnish, both as that preselection and for sets saved without a language.
    static let defaultTextLanguage = "fi-FI"

    /// Mark bold, italic and underlined words found in the scans in the automatic text.
    /// Experimental and off by default: on plain text it marks too many ordinary words.
    static let detectEmphasisKey = "detectEmphasis"
    static var detectEmphasis: Bool { UserDefaults.standard.bool(forKey: detectEmphasisKey) }

    /// The bundle id was `local.scanman.Scanman` before releases were signed as
    /// `me.hleinone.Scanman`. Copies settings saved under the old id once, so the
    /// library location, scan options and languages carry over. (The API key in the
    /// Keychain doesn't: it has to be entered again.)
    static func migrateLegacyDefaults() {
        let legacyDomain = "local.scanman.Scanman"
        let doneKey = "migratedLegacyDefaults"
        let defaults = UserDefaults.standard
        guard Bundle.main.bundleIdentifier != legacyDomain,
              !defaults.bool(forKey: doneKey)
        else { return }
        if let legacy = defaults.persistentDomain(forName: legacyDomain) {
            for (key, value) in legacy where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }
}
