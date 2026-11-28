import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var library: Library
    @State private var selection: DocumentSet?
    @State private var nameSheet: NameSheet.Mode?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(library.sets) { set in
                    SetRow(set: set)
                        .tag(set)
                        .contextMenu {
                            Button("Rename…") { nameSheet = .rename(set) }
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
                    Button { nameSheet = .create } label: {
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
                        Button("New Set") { nameSheet = .create }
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
        .sheet(item: $nameSheet) { mode in
            NameSheet(mode: mode) { name in
                switch mode {
                case .create:
                    selection = try library.createSet(named: name)
                case .rename(let set):
                    try set.rename(to: name)
                    library.sortSets()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .newDocumentSet)) { _ in
            nameSheet = .create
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

struct NameSheet: View {
    enum Mode: Identifiable {
        case create
        case rename(DocumentSet)

        var id: String {
            switch self {
            case .create: return "create"
            case .rename(let set): return "rename-\(set.id)"
            }
        }
    }

    let mode: Mode
    let onSave: (String) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isCreate ? String(localized: "New Document Set") : String(localized: "Rename Document Set"))
                .font(.headline)
            TextField("Name, for example Tax return 2025", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
                .onSubmit(save)
            if let error {
                Text(error).foregroundStyle(.red).font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isCreate ? String(localized: "Create") : String(localized: "Rename"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .onAppear {
            if case .rename(let set) = mode { name = set.name }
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
            try onSave(trimmed)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
