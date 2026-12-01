import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var library: Library
    @State private var selection: DocumentSet?
    @State private var setSheet: SetSheet.Mode?
    /// Set whose language just changed, waiting for "Read all pages again?".
    @State private var rereadSet: DocumentSet?
    @State private var pendingReread: DocumentSet?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(library.sets) { set in
                    SetRow(set: set)
                        .tag(set)
                        .contextMenu {
                            Button("Edit Set…") { setSheet = .edit(set) }
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([set.folder])
                            }
                            Divider()
                            Button("Move to Trash", role: .destructive) { trash(set) }
                        }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
            .navigationTitle("Document Sets")
            .toolbar {
                ToolbarItem {
                    Button { setSheet = .create } label: {
                        Label("New Set", systemImage: "folder.badge.plus")
                    }
                    .help("Create a new document set")
                }
            }
            .safeAreaInset(edge: .bottom) {
                LibraryFooter()
            }
            .overlay {
                if library.sets.isEmpty {
                    ContentUnavailableView {
                        Label("No document sets", systemImage: "folder")
                    } description: {
                        Text("Each set gets its own folder and becomes one PDF.")
                    } actions: {
                        Button("New Set") { setSheet = .create }
                    }
                }
            }
        } detail: {
            if let set = selection {
                SetView(set: set)
                    .id(set.id)
            } else {
                ContentUnavailableView("Select a document set", systemImage: "doc.on.doc",
                                       description: Text("Pick a set on the left, or create a new one."))
            }
        }
        .sheet(item: $setSheet, onDismiss: {
            // Ask only once the sheet is gone; a dialog opened during the dismissal can be lost.
            rereadSet = pendingReread
            pendingReread = nil
        }) { mode in
            SetSheet(mode: mode) { name, language in
                switch mode {
                case .create:
                    selection = try library.createSet(named: name, language: language)
                case .edit(let set):
                    if name != set.name {
                        try set.rename(to: name)
                        library.sortSets()
                    }
                    if language != set.textLanguage {
                        try set.setTextLanguage(language)
                        if !set.pages.isEmpty { pendingReread = set }
                    }
                }
            }
        }
        .confirmationDialog(
            rereadTitle,
            isPresented: Binding(get: { rereadSet != nil }, set: { if !$0 { rereadSet = nil } })
        ) {
            Button("Read Again") { rereadSet?.readAllAgain(); rereadSet = nil }
            Button("Not Now", role: .cancel) { rereadSet = nil }
        } message: {
            Text("Pages you've corrected by hand keep your text.")
        }
        .onReceive(NotificationCenter.default.publisher(for: .newDocumentSet)) { _ in
            setSheet = .create
        }
        .onChange(of: library.root) {
            selection = nil
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { library.lastError != nil },
            set: { if !$0 { library.lastError = nil } }
        )) {
            Button("OK") { library.lastError = nil }
        } message: {
            Text(library.lastError ?? "")
        }
    }

    private var rereadTitle: String {
        let code = rereadSet?.textLanguage ?? ""
        if code.isEmpty { return String(localized: "Read all pages again with automatic language detection?") }
        return String(localized: "Read all pages again in \(LanguageNames.name(for: code, capitalized: false))?")
    }

    private func trash(_ set: DocumentSet) {
        do {
            if selection == set { selection = nil }
            try library.trash(set)
        } catch {
            library.lastError = error.localizedDescription
        }
    }
}

private struct SetRow: View {
    @ObservedObject var set: DocumentSet

    var body: some View {
        Label(set.name, systemImage: "folder")
            .badge(set.pages.count)
    }
}

private struct LibraryFooter: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            Text("Library folder")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Text(library.root.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(library.root.path)
                Spacer()
                Button("Change…", action: chooseRoot)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Use This Folder")
        panel.directoryURL = library.root
        if panel.runModal() == .OK, let url = panel.url {
            library.setRoot(url)
        }
    }
}

/// Name and text language of a document set, for creating or editing one.
struct SetSheet: View {
    enum Mode: Identifiable {
        case create
        case edit(DocumentSet)

        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let set): return "edit-\(set.id)"
            }
        }
    }

    let mode: Mode
    let onSave: (_ name: String, _ language: String) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.defaultSetLanguageKey) private var defaultLanguage = AppSettings.defaultTextLanguage
    @State private var name = ""
    @State private var language = AppSettings.defaultTextLanguage
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isCreate ? String(localized: "New Document Set") : String(localized: "Edit Document Set"))
                .font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text("For example Tax return 2025"))
                    .onSubmit(save)
                TextLanguagePicker(title: "Text language", selection: $language)
            }
            .frame(width: 380)
            Text("The language the pages are written in. Text recognition and Improve with AI use it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 380, alignment: .leading)
            if let error {
                Text(error).foregroundStyle(.red).font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isCreate ? String(localized: "Create") : String(localized: "Save"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .onAppear {
            switch mode {
            case .create:
                language = defaultLanguage
            case .edit(let set):
                name = set.name
                language = set.textLanguage
            }
        }
    }

    private var isCreate: Bool {
        if case .create = mode { return true }
        return false
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        do {
            try onSave(trimmed, language)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
