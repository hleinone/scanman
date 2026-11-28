import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// One document set: the ordered page list on the left, the selected page on the right.
struct SetView: View {
    @ObservedObject var set: DocumentSet
    @EnvironmentObject private var scanner: ScannerService
    @AppStorage(AppSettings.ocrLanguageKey) private var ocrLanguage = AppSettings.defaultOCRLanguage

    @State private var selectedPage: UUID?
    @State private var importing = false
    @State private var exporting = false
    @State private var confirmExport = false
    @State private var exportedURL: URL?
    @State private var errorMessage: String?
    @State private var showNoAPIKey = false
    @State private var confirmImproveAll = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HSplitView {
            pageList
                .frame(minWidth: 230, idealWidth: 270, maxWidth: 380)
            Group {
                if let id = selectedPage, set.page(id) != nil {
                    PageDetailView(
                        set: set,
                        pageID: id,
                        onRescan: { scanPage(replacing: id) },
                        onReanalyze: { set.analyze(id, language: ocrLanguage) },
                        onImproveWithAI: { improveWithAI(id) }
                    )
                    .id(id)
                } else {
                    emptyDetail
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(set.name)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            importImages(result)
        }
        .confirmationDialog("Some pages need attention", isPresented: $confirmExport) {
            Button("Export Anyway") { export() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(exportWarning)
        }
        .confirmationDialog(
            "Send \(set.pagesNeedingAI) page images to Claude for transcription?",
            isPresented: $confirmImproveAll
        ) {
            Button("Send") { improveAllWithAI() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The images go to Anthropic's Claude API and each page costs a small amount. Pages that already have AI text are skipped.")
        }
        .alert("Add an API key first", isPresented: $showNoAPIKey) {
            Button("Open Settings") { openSettings() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Improve with AI uses Anthropic's Claude API. Add your API key under Scanman > Settings > AI assist.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil || set.lastError != nil },
            set: { if !$0 { errorMessage = nil; set.lastError = nil } }
        )) {
            Button("OK") { errorMessage = nil; set.lastError = nil }
        } message: {
            Text(errorMessage ?? set.lastError ?? "")
        }
        .onAppear {
            if selectedPage == nil { selectedPage = set.pages.first?.id }
            set.analyzeAllPending(language: ocrLanguage)
        }
    }

    // MARK: Page list

    private var pageList: some View {
        List(selection: $selectedPage) {
            ForEach(Array(set.pages.enumerated()), id: \.element.id) { index, page in
                PageRow(
                    number: index + 1,
                    page: page,
                    imageURL: set.url(for: page),
                    isAnalyzing: set.analyzing.contains(page.id)
                )
                .tag(page.id)
                .contextMenu {
                    Button("Rescan This Page") { scanPage(replacing: page.id) }
                    Button("Rotate Left") { rotate(page.id, clockwise: false) }
                    Button("Rotate Right") { rotate(page.id, clockwise: true) }
                    Divider()
                    Button("Move to Top") { set.move(fromOffsets: [index], toOffset: 0) }
                    Button("Move to Bottom") { set.move(fromOffsets: [index], toOffset: set.pages.count) }
                    Divider()
                    Button("Remove Page", role: .destructive) { remove(page.id) }
                }
            }
            .onMove { set.move(fromOffsets: $0, toOffset: $1) }
        }
        .onDeleteCommand {
            if let id = selectedPage { remove(id) }
        }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: dropFiles)
        .overlay {
            if set.pages.isEmpty {
                ContentUnavailableView {
                    Label("No pages yet", systemImage: "doc.viewfinder")
                } description: {
                    Text("Place a page face down in the scanner's corner and press Scan. You can also drop image files here.")
                } actions: {
                    Button("Scan First Page") { scanPage() }
                        .disabled(!scanner.isReady)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Text("Drag pages to change their order.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(6)
                .background(.bar)
        }
    }

    private var emptyDetail: some View {
        ContentUnavailableView("No page selected", systemImage: "doc",
                               description: Text("Select a page to see the scan, the check result and the text."))
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            ScannerStatus()
        }
        ToolbarItemGroup {
            Button { scanPage() } label: {
                Label("Scan Page", systemImage: "scanner")
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(!scanner.isReady)
            .help("Scan a page and add it to the end (⇧⌘S)")

            Button { importing = true } label: {
                Label("Import Images", systemImage: "photo.badge.plus")
            }
            .help("Add existing image files as pages")

            Button { startExport() } label: {
                if exporting {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Export PDF", systemImage: "doc.richtext")
                }
            }
            .disabled(set.pages.isEmpty || exporting)
            .help("Combine all pages into one searchable PDF")

            Button { startImproveAll() } label: {
                Label("Improve All with AI", systemImage: "sparkles")
            }
            .disabled(set.pagesNeedingAI == 0)
            .help("Send the pages that have no AI text yet to Claude")
        }
    }

    private var subtitle: String {
        let count = set.pages.count
        let flagged = set.pages.filter { ($0.check?.worst ?? .ok) != .ok }.count
        var parts = [count == 1 ? String(localized: "1 page") : String(localized: "\(count) pages")]
        if flagged > 0 { parts.append(flagged == 1 ? String(localized: "1 needs attention") : String(localized: "\(flagged) need attention")) }
        if !set.analyzing.isEmpty { parts.append(String(localized: "reading text…")) }
        return parts.joined(separator: ", ")
    }

    // MARK: Actions

    private func scanPage(replacing id: UUID? = nil) {
        Task { @MainActor in
            do {
                let url = try await scanner.scan()
                let page: Page
                if let id {
                    page = try set.replaceImage(of: id, with: url, move: true)
                } else {
                    page = try set.addPage(imageAt: url, move: true)
                }
                selectedPage = page.id
                set.analyze(page.id, language: ocrLanguage)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func importImages(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls): add(files: urls)
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    private func dropFiles(_ providers: [NSItemProvider]) -> Bool {
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    if let url { urls.append(url) }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { add(files: urls) }
        return true
    }

    private func add(files: [URL]) {
        // Keep the files' own name order (page1, page2, … page10).
        let images = files
            .filter { ImageFiles.imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for url in images {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let page = try set.addPage(imageAt: url, move: false)
                set.analyze(page.id, language: ocrLanguage)
                if selectedPage == nil { selectedPage = page.id }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func rotate(_ id: UUID, clockwise: Bool) {
        do {
            try set.rotate(id, clockwise: clockwise)
            set.analyze(id, language: ocrLanguage)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func improveWithAI(_ id: UUID) {
        guard let key = KeychainStore.readAPIKey() else { showNoAPIKey = true; return }
        set.improveWithAI(id, language: ocrLanguage, apiKey: key)
    }

    private func startImproveAll() {
        guard KeychainStore.hasAPIKey else { showNoAPIKey = true; return }
        if set.pagesNeedingAI > 1 { confirmImproveAll = true } else { improveAllWithAI() }
    }

    private func improveAllWithAI() {
        guard let key = KeychainStore.readAPIKey() else { showNoAPIKey = true; return }
        set.improveAllWithAI(language: ocrLanguage, apiKey: key)
    }

    private func remove(_ id: UUID) {
        let index = set.pages.firstIndex { $0.id == id }
        set.remove(id)
        if selectedPage == id {
            if let index, !set.pages.isEmpty {
                selectedPage = set.pages[min(index, set.pages.count - 1)].id
            } else {
                selectedPage = nil
            }
        }
    }

    private var exportWarning: String {
        let problems = set.pages.enumerated().compactMap { index, page -> String? in
            if set.analyzing.contains(page.id) { return String(localized: "Page \(index + 1) is still being read.") }
            if page.check?.worst == .error { return String(localized: "Page \(index + 1) may be cut off.") }
            return nil
        }
        return problems.joined(separator: "\n")
    }

    private func startExport() {
        if exportWarning.isEmpty { export() } else { confirmExport = true }
    }

    private func export() {
        let inputs = set.pages.map {
            PDFExporter.PageInput(imageURL: set.url(for: $0), lines: $0.ocrLines ?? [], editedText: $0.editedText)
        }
        let base = Library.folderName(for: set.name)
        let pdfURL = set.folder.appendingPathComponent(base + ".pdf")
        let textURL = set.folder.appendingPathComponent(base + ".txt")
        let title = set.name
        exporting = true
        Task.detached(priority: .userInitiated) {
            let result = Result {
                try PDFExporter.export(pages: inputs, title: title, to: pdfURL)
                try PDFExporter.plainText(pages: inputs).write(to: textURL, atomically: true, encoding: .utf8)
            }
            await MainActor.run {
                exporting = false
                switch result {
                case .success:
                    NSWorkspace.shared.activateFileViewerSelecting([pdfURL])
                case .failure(let error):
                    errorMessage = String(localized: "Export failed: \(error.localizedDescription)")
                }
            }
        }
    }
}

private struct ScannerStatus: View {
    @EnvironmentObject private var scanner: ScannerService

    var body: some View {
        Menu {
            if scanner.scanners.isEmpty {
                Text("No scanners found")
            }
            ForEach(scanner.scanners, id: \.self) { device in
                Button {
                    scanner.select(device)
                } label: {
                    if device === scanner.selected {
                        Label(device.name ?? String(localized: "Scanner"), systemImage: "checkmark")
                    } else {
                        Text(device.name ?? String(localized: "Scanner"))
                    }
                }
            }
            if scanner.state == .scanning {
                Divider()
                Button("Cancel Scan") { scanner.cancelScan() }
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(scanner.selected?.name ?? scanner.state.label)
                    .lineLimit(1)
            }
        }
        .help(scanner.state.label)
    }

    private var color: Color {
        switch scanner.state {
        case .ready: return .green
        case .scanning, .opening: return .orange
        case .searching: return .gray
        case .failed: return .red
        }
    }
}
