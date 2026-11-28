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

    var body: some Scene {
        WindowGroup("Scanman") {
            ContentView()
                .environmentObject(library)
                .environmentObject(scanner)
                .frame(minWidth: 960, minHeight: 620)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Document Set") {
                    NotificationCenter.default.post(name: .newDocumentSet, object: nil)
                }
                .keyboardShortcut("n")
            }
            LanguageCommands()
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
    /// Vision language code for OCR, or "" for automatic detection.
    static let ocrLanguageKey = "ocrLanguage"
    /// Default OCR language: Finnish.
    static let defaultOCRLanguage = "fi-FI"
}
