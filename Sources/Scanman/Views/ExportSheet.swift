import SwiftUI
import AppKit

/// The export dialog: which formats, and where their folder goes. The folder is named after
/// the document's title and holds every chosen format, with one images folder that Markdown
/// and the web page share.
struct ExportSheet: View {
    /// The document's title (its details' title, or the set's name).
    let title: String
    /// Where the folder goes until another place is chosen: the set's own folder.
    let defaultDestination: URL
    /// What needs attention before exporting these formats, one line each; empty when nothing.
    let warning: (Set<ExportFormat>) -> String
    let onExport: (Export) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var formats = ExportSettings.formats
    @State private var destination: URL?

    private var export: Export {
        Export(formats: formats, destination: destination ?? defaultDestination, title: title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Export “\(title)”")
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(ExportFormat.allCases, id: \.self) { format in
                    Toggle(isOn: binding(format)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(format.title)
                            Text(format.help)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Text("Location:")
                Image(nsImage: NSWorkspace.shared.icon(forFile: export.destination.path))
                    .resizable()
                    .frame(width: 16, height: 16)
                Text(FileManager.default.displayName(atPath: export.destination.path))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(export.destination.path)
                Spacer()
                Button("Choose…", action: chooseDestination)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("In the folder “\(export.name)”:")
                ForEach(export.contents, id: \.self) { item in
                    Label(item, systemImage: item.hasSuffix("/") ? "folder" : "doc")
                }
                if FileManager.default.fileExists(atPath: export.folder.path) {
                    Text("The folder already exists. These files in it are replaced.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .opacity(formats.isEmpty ? 0.4 : 1)

            let problems = warning(formats)
            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Some pages need attention", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(problems)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Export") {
                    ExportSettings.formats = formats
                    if let destination { ExportSettings.destination = destination }
                    onExport(export)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(formats.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            // The last place chosen, while it's still there.
            var isFolder: ObjCBool = false
            if let saved = ExportSettings.destination,
               FileManager.default.fileExists(atPath: saved.path, isDirectory: &isFolder), isFolder.boolValue {
                destination = saved
            }
        }
    }

    private func binding(_ format: ExportFormat) -> Binding<Bool> {
        Binding(get: { formats.contains(format) },
                set: { if $0 { formats.insert(format) } else { formats.remove(format) } })
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Use This Folder")
        panel.directoryURL = export.destination
        if panel.runModal() == .OK, let url = panel.url {
            destination = url
        }
    }
}
