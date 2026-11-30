import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// One document set: the ordered page list on the left, the selected page on the right.
struct SetView: View {
    @ObservedObject var set: DocumentSet
    @EnvironmentObject private var scanner: ScannerService

    @State private var selectedPage: UUID?
    @State private var importing = false
    @State private var exporting = false
    @State private var confirmExport = false
    @State private var pendingExport: ExportFormat = .scansPDF
    @State private var gapFillRequest: UUID?
    @State private var askJoinBeforeTextExport = false
    @State private var textExportLineByLine = false
    @State private var exportedURL: URL?
    @State private var showRereadNote = false
    @State private var errorMessage: String?
    @State private var showNoAPIKey = false
    @State private var confirmImproveAll = false
    /// Page waiting for "Rescan this page?" because rescanning would discard its corrected or AI text.
    @State private var confirmRescan: UUID?
    /// After combining: a page's new text to go into its part of the document text, asked first.
    @State private var confirmDocumentRefresh: DocumentRefreshRequest?
    /// After combining, a clicked page thumbnail goes to that page in the document text.
    @State private var documentPageRequest: DocumentTextView.PageRequest?
    /// "Open Page" from a page's context menu: the page view, even after combining.
    @State private var openingPage: UUID?
    @Environment(\.undoManager) private var undoManager
    /// The page the document view's scan shows: marked in the page list (not observed here).
    @State private var currentPage = CurrentPage()

    private struct DocumentRefreshRequest: Identifiable {
        enum Kind { case readAgain, ai, rescanned }
        var page: UUID
        var kind: Kind
        var id: UUID { page }
    }
    @Environment(\.openSettings) private var openSettings

    /// Identifies this view to `SetSpellLanguage`.
    @State private var spellOwner = UUID()

    var body: some View {
        dialogs(content)
            // Every text editor in the set spell checks in the set's language.
            .onAppear { SetSpellLanguage.shared.use(set.textLanguage, owner: spellOwner) }
            .onChange(of: set.textLanguage) { _, language in
                SetSpellLanguage.shared.use(language, owner: spellOwner)
            }
            .onDisappear { SetSpellLanguage.shared.release(owner: spellOwner) }
            .onAppear {
                set.onDocumentSliceReplaced = { before in registerDocumentUndo(before) }
                if selectedPage == nil { selectedPage = set.initialSelection }
                set.checkImages()
                set.readUnreadPages()
                set.measureTextStyles()
            }
            // A missing image may have been put back in Finder meanwhile.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                set.checkImages()
            }
    }

    private var content: some View {
        HSplitView {
            pageList
                .frame(minWidth: 230, idealWidth: 270, maxWidth: 380)
            detail
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(set.name)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            importImages(result)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if selectedPage == DocumentSet.documentRowID {
            DocumentTextView(set: set, pageRequest: documentPageRequest, pageActions: pageActions, onCombine: combine,
                             onShownPage: { currentPage.id = $0 }) { pageID in
                gapFillRequest = pageID
                openPage(pageID)
            }
        } else if let id = selectedPage, set.page(id) != nil {
            PageDetailView(
                set: set,
                pageID: id,
                onRescan: { requestRescan(id) },
                onReadAgain: { readAgain(id) },
                onImproveWithAI: { improveWithAI(id) },
                onOpenInDocument: { openDocument(at: id) },
                onCombine: set.isCombined || !set.allPagesChecked ? nil : combine,
                gapFillRequested: gapFillRequest == id,
                onGapFillRequestHandled: { gapFillRequest = nil }
            )
            .id(id)
        } else {
            emptyDetail
        }
    }

    private func dialogs<V: View>(_ view: V) -> some View {
        exportDialogs(view)
            .confirmationDialog(
                "Send \(set.pagesNeedingAI) page images to Claude for transcription?",
                isPresented: $confirmImproveAll
            ) {
                Button("Send") { improveAllWithAI() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The images go to Anthropic's Claude API and each page costs a small amount. Pages that already have AI text are skipped.")
            }
            .confirmationDialog(
                rescanTitle,
                isPresented: Binding(get: { confirmRescan != nil }, set: { if !$0 { confirmRescan = nil } })
            ) {
                Button("Rescan", role: .destructive) {
                    if let id = confirmRescan { scanPage(replacing: id) }
                    confirmRescan = nil
                }
                Button("Cancel", role: .cancel) { confirmRescan = nil }
            } message: {
                Text("The new scan is read again from scratch, so the text you corrected and the AI text on this page will be lost.")
            }
            .confirmationDialog(
                confirmDocumentRefresh.map { String(localized: "Update page \(pageNumber($0.page)) in the document text?") } ?? "",
                isPresented: Binding(get: { confirmDocumentRefresh != nil }, set: { if !$0 { confirmDocumentRefresh = nil } }),
                presenting: confirmDocumentRefresh
            ) { request in
                switch request.kind {
                case .readAgain: Button("Read Again") { performRefresh(request) }
                case .ai: Button("Improve with AI") { performRefresh(request) }
                case .rescanned: Button("Replace in Document") { performRefresh(request) }
                }
                Button(request.kind == .rescanned ? String(localized: "Keep Document as It Is") : String(localized: "Cancel"),
                       role: .cancel) {}
            } message: { request in
                Text(refreshMessage(request))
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
    }

    private func exportDialogs<V: View>(_ view: V) -> some View {
        view
            .confirmationDialog("Some pages need attention", isPresented: $confirmExport) {
                Button("Export Anyway") { export(pendingExport) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(exportWarning(pendingExport))
            }
            .confirmationDialog("Pages have changed since the lines were joined", isPresented: $askJoinBeforeTextExport) {
                Button("Join Again") {
                    set.joinLines()
                    textExportLineByLine = false
                    startExport(pendingExport)
                }
                Button("Use the Document Text As It Is") {
                    set.acceptDocumentAsIs()
                    textExportLineByLine = false
                    startExport(pendingExport)
                }
                Button("Export Line by Line") {
                    textExportLineByLine = true
                    startExport(pendingExport)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The document text was edited by hand, so it isn't joined again by itself. Joining again replaces those edits.")
            }
    }

    // MARK: Page list

    private var pageList: some View {
        ScrollViewReader { proxy in
        List(selection: listSelection) {
            // Once combined the document text is the main working view: its row is on top.
            if set.isCombined {
                Section {
                    DocumentRow(set: set)
                        .tag(DocumentSet.documentRowID)
                }
            }
            Section {
            ForEach(Array(set.pages.enumerated()), id: \.element.id) { index, page in
                CurrentPageMarked(current: currentPage, pageID: page.id,
                                  enabled: selectedPage == DocumentSet.documentRowID) { isCurrent in
                    PageRow(
                        number: index + 1,
                        page: page,
                        imageURL: set.url(for: page),
                        isReading: set.reading.contains(page.id),
                        isImageMissing: set.isImageMissing(page.id),
                        isCurrent: isCurrent
                    )
                }
                .tag(page.id)
                .id(page.id)
                .contextMenu {
                    if set.isCombined {
                        Button("Open Page") { openPage(page.id) }
                        Divider()
                    }
                    Button("Rescan This Page") { requestRescan(page.id) }
                    Group {
                        Button("Rotate Left") { rotate(page.id, clockwise: false) }
                        Button("Rotate Right") { rotate(page.id, clockwise: true) }
                    }
                    .disabled(set.isImageMissing(page.id))
                    Divider()
                    Button("Move to Top") { set.move(fromOffsets: [index], toOffset: 0) }
                    Button("Move to Bottom") { set.move(fromOffsets: [index], toOffset: set.pages.count) }
                    Divider()
                    Button("Remove Page", role: .destructive) { remove(page.id) }
                }
            }
            .onMove { set.move(fromOffsets: $0, toOffset: $1) }
            }
            // The next step after the pages: combining them into the document.
            if !set.isCombined && !set.pages.isEmpty {
                Section {
                    CombineStepButton(ready: set.allPagesChecked, action: combine)
                        .selectionDisabled()
                        .listRowSeparator(.hidden)
                }
            }
        }
        .background(CurrentPageScroller(current: currentPage, proxy: proxy))
        }
        .onDeleteCommand {
            if let id = selectedPage, id != DocumentSet.documentRowID { remove(id) }
        }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: dropFiles)
        .overlay {
            if set.pages.isEmpty {
                ContentUnavailableView {
                    Label("No pages yet", systemImage: "doc.viewfinder")
                } description: {
                    Text("Place a page face down in the scanner's corner and click Scan Page. You can also drag image files here.")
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
        ToolbarItem(placement: .navigation) {
            languageMenu
        }
        ToolbarItem(placement: .navigation) {
            WorkflowSteps(current: set.workflowStep, pageCount: set.pages.count, combined: set.isCombined,
                          onSelect: goTo) {
                exportMenuItems
            }
        }
        // Workflow order, one group per stage: capture | text | export.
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
        }
        ToolbarItemGroup {
            Button { startImproveAll() } label: {
                Label("Improve All with AI", systemImage: "sparkles")
            }
            .disabled(set.pagesNeedingAI == 0)
            .help("Send the pages that have no AI text yet to Claude")

            Button { selectedPage = DocumentSet.documentRowID } label: {
                Label("Document Text", systemImage: "text.justify.left")
            }
            .disabled(set.pages.isEmpty)
            .help("The whole set's text with the lines joined into paragraphs, for finishing touches before export")
        }
        ToolbarItemGroup {
            Menu {
                exportMenuItems
            } label: {
                if exporting {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Export PDF", systemImage: "doc.richtext")
                }
            } primaryAction: {
                requestExport(.textPDF)
            }
            // Exports are made from the document text: only once the set is combined.
            .disabled(!set.isCombined || set.pages.isEmpty || exporting)
            .help(set.isCombined
                  ? String(localized: "Export a PDF from the document text. The arrow next to the button offers a searchable PDF of the scans, Markdown with images, and a website.")
                  : String(localized: "Combine into a document first"))
        }
    }

    /// The four exports; the ones made from the document text wait for combining.
    @ViewBuilder
    private var exportMenuItems: some View {
        ForEach(ExportFormat.allCases, id: \.self) { format in
            Button(format.title) { requestExport(format) }
                .disabled(!format.isAvailable(combined: set.isCombined, hasPages: !set.pages.isEmpty))
                .help(format.help)
        }
    }

    /// The set's text language, changeable right here. Changing it applies to spell checking
    /// at once; pages already read keep their text, and a note offers to read them again.
    private var languageMenu: some View {
        Menu {
            DocumentLanguagePicker(title: "Text language", selection: Binding(
                get: { set.textLanguage },
                set: { changeLanguage(to: $0) }))
                .pickerStyle(.inline)
        } label: {
            Label(LanguageNames.subtitleName(for: set.textLanguage), systemImage: "character.book.closed")
                .labelStyle(.titleAndIcon)
        }
        .fixedSize()
        .help("Text language")
        .popover(isPresented: $showRereadNote, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("The pages were read in the earlier language.")
                    .font(.callout)
                Text("Pages you've corrected by hand keep your text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Not Now") { showRereadNote = false }
                    Button("Read Pages Again") {
                        showRereadNote = false
                        set.readAllAgain()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
            .frame(width: 300)
        }
    }

    private func changeLanguage(to language: String) {
        guard language != set.textLanguage else { return }
        do {
            try set.setLanguage(language)
            if !set.pages.isEmpty { showRereadNote = true }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var subtitle: String {
        let count = set.pages.count
        let flagged = set.pages.filter { ($0.check?.worst ?? .ok) != .ok || set.isImageMissing($0.id) }.count
        // The language is in the toolbar's language menu, next to the title.
        var parts = [count == 1 ? String(localized: "1 page") : String(localized: "\(count) pages")]
        if flagged > 0 { parts.append(flagged == 1 ? String(localized: "1 needs attention") : String(localized: "\(flagged) need attention")) }
        if !set.reading.isEmpty { parts.append(String(localized: "reading pages…")) }
        return parts.joined(separator: ", ")
    }

    // MARK: Page list and document navigation

    /// The page list's selection. After combining, clicking a page goes to that page in the
    /// document text (which stays open); "Open Page" in a page's context menu opens the page
    /// view. Selections made by the app (a new scan, Fill Gaps) go straight through.
    private var listSelection: Binding<UUID?> {
        Binding(get: { selectedPage }, set: { new in
            if let new, new != DocumentSet.documentRowID, set.isCombined, openingPage != new {
                openDocument(at: new)
            } else {
                selectedPage = new
            }
            openingPage = nil
        })
    }

    /// Yhdistä asiakirjaksi: the pages' lines joined into the document text, which opens.
    private func combine() {
        guard !set.pages.isEmpty else { return }
        if !set.isCombined { set.joinLines() }
        selectedPage = DocumentSet.documentRowID
    }

    /// A step in the header was clicked.
    private func goTo(_ step: WorkflowStep) {
        switch step {
        case .scan: if scanner.isReady { scanPage() } else { importing = true }
        case .check: if let page = set.firstUncheckedPage ?? set.pages.first?.id { openPage(page) }
        case .combine, .finish: selectedPage = DocumentSet.documentRowID
        case .export: break
        }
    }

    private func openDocument(at page: UUID) {
        documentPageRequest = .init(page: page, token: (documentPageRequest?.token ?? 0) + 1)
        selectedPage = DocumentSet.documentRowID
    }

    private func openPage(_ id: UUID) {
        openingPage = id
        selectedPage = id
    }

    /// The page actions on the scan panes.
    private var pageActions: PageActions {
        PageActions(rescan: { requestRescan($0) }, readAgain: { readAgain($0) }, improveWithAI: { improveWithAI($0) })
    }

    /// Lue uudelleen: after combining, asks first, then replaces the page's part of the
    /// document text with the new text.
    private func readAgain(_ id: UUID) {
        if set.isCombined { confirmDocumentRefresh = .init(page: id, kind: .readAgain) } else { set.read(id) }
    }

    private func pageNumber(_ id: UUID) -> Int { (set.pages.firstIndex { $0.id == id } ?? 0) + 1 }

    private func refreshMessage(_ request: DocumentRefreshRequest) -> String {
        let message = refreshAction(request)
        guard set.paragraphContinuesIntoPage(request.page) else { return message }
        return message + " " + String(localized: "The last paragraph of the page before continues on this page, so words at the page boundary may be repeated or missing; it's selected in the document text afterwards for you to check.")
    }

    private func refreshAction(_ request: DocumentRefreshRequest) -> String {
        let number = pageNumber(request.page)
        switch request.kind {
        case .readAgain:
            return String(localized: "Page \(number) is read again, and its part of the document text (between its page marks) is replaced with the new text. Your other edits stay. Undo (⌘Z) brings the old text back.")
        case .ai:
            return String(localized: "Page \(number) is sent to Claude, and its part of the document text (between its page marks) is replaced with Claude's text. Your other edits stay. Undo (⌘Z) brings the old text back.")
        case .rescanned:
            return String(localized: "The new scan of page \(number) is being read. Should its text also replace the page's part of the document text (between its page marks)? Your other edits stay.")
        }
    }

    private func performRefresh(_ request: DocumentRefreshRequest) {
        switch request.kind {
        case .readAgain, .rescanned: set.readAgainIntoDocument(request.page)
        case .ai:
            guard let key = KeychainStore.readAPIKey() else { showNoAPIKey = true; return }
            set.improveWithAIIntoDocument(request.page, apiKey: key)
        }
    }

    /// Undo for a page's part of the document text replaced (it arrives later than the click).
    private func registerDocumentUndo(_ before: JoinedDocument) {
        guard let undoManager else { return }
        let current = set.document
        undoManager.registerUndo(withTarget: set) { [weak undoManager] set in
            set.restoreDocument(before)
            if let undoManager, let current {
                undoManager.registerUndo(withTarget: set) { $0.restoreDocument(current) }
            }
        }
        undoManager.setActionName(String(localized: "Update Page Text"))
    }

    // MARK: Actions

    /// Rescans a page, asking first if that would throw away text the user corrected or chose.
    private func requestRescan(_ id: UUID) {
        if DocumentSet.rescanLosesText(set.page(id)) { confirmRescan = id } else { scanPage(replacing: id) }
    }

    private var rescanTitle: String {
        let number = (set.pages.firstIndex { $0.id == confirmRescan } ?? 0) + 1
        return String(localized: "Rescan page \(number)?")
    }

    private func scanPage(replacing id: UUID? = nil) {
        Task { @MainActor in
            do {
                let url = try await scanner.scan()
                let page: Page
                let hadPages = !set.pages.isEmpty
                if let id {
                    page = try set.replaceImage(of: id, with: url, move: true)
                } else {
                    page = try set.addPage(imageAt: url, move: true)
                }
                selectedPage = DocumentSet.selection(afterAdding: page.id, current: selectedPage, hadPages: hadPages)
                set.read(page.id)
                // After combining, a rescanned page's text can go into the document too.
                if id != nil, set.isCombined { confirmDocumentRefresh = .init(page: page.id, kind: .rescanned) }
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
                let hadPages = !set.pages.isEmpty
                let page = try set.addPage(imageAt: url, move: false)
                set.read(page.id)
                selectedPage = DocumentSet.selection(afterAdding: page.id, current: selectedPage, hadPages: hadPages)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func rotate(_ id: UUID, clockwise: Bool) {
        do {
            try set.rotate(id, clockwise: clockwise)
            set.read(id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func improveWithAI(_ id: UUID) {
        guard let key = KeychainStore.readAPIKey() else { showNoAPIKey = true; return }
        if set.isCombined { confirmDocumentRefresh = .init(page: id, kind: .ai); return }
        set.improveWithAI(id, apiKey: key)
    }

    private func startImproveAll() {
        guard KeychainStore.hasAPIKey else { showNoAPIKey = true; return }
        if set.pagesNeedingAI > 1 { confirmImproveAll = true } else { improveAllWithAI() }
    }

    private func improveAllWithAI() {
        guard let key = KeychainStore.readAPIKey() else { showNoAPIKey = true; return }
        set.improveAllWithAI(apiKey: key)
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

    private func exportWarning(_ kind: ExportFormat) -> String {
        let problems = set.pages.enumerated().compactMap { index, page -> String? in
            if kind == .scansPDF, set.isImageMissing(page.id) { return String(localized: "The image of page \(index + 1) is missing, so the PDF with scans leaves it out.") }
            if set.reading.contains(page.id) { return String(localized: "Page \(index + 1) is still being read.") }
            if page.check?.worst == .error { return String(localized: "Page \(index + 1) may be cut off.") }
            return nil
        }
        return problems.joined(separator: "\n")
    }

    /// The exports made from the text use the joined document text; ask first if it's
    /// missing or stale (edited by hand, so not joined again by itself).
    private func requestExport(_ format: ExportFormat) {
        guard format.isAvailable(combined: set.isCombined, hasPages: !set.pages.isEmpty) else { return }
        pendingExport = format
        textExportLineByLine = false
        guard format.usesDocumentText else { return startExport(format) }
        set.joinLinesIfNeeded()
        if set.document != nil && !set.documentIsStale {
            startExport(format)
        } else {
            askJoinBeforeTextExport = true
        }
    }

    /// The text for text exports: the joined document if up to date, else the pages line by line.
    private var exportText: String {
        if !textExportLineByLine, let document = set.document, !set.documentIsStale { return document.text }
        return set.combinedPageText
    }

    private func startExport(_ kind: ExportFormat) {
        pendingExport = kind
        set.checkImages()
        if exportWarning(kind).isEmpty { export(kind) } else { confirmExport = true }
    }

    private func export(_ kind: ExportFormat) {
        switch kind {
        case .scansPDF: exportScans()
        case .textPDF: exportTextOnly()
        case .markdownFolder, .websiteFolder: exportWithImages(kind)
        }
    }

    /// The pages' image areas and scans, in page order, for resolving placeholders.
    private var figureSources: [(figures: [Figure], imageURL: URL?)] {
        self.set.pages.map { page in
            (page.figureList, self.set.isImageMissing(page.id) ? nil : self.set.url(for: page))
        }
    }

    /// Markdown or a web site, in a folder of its own named after the set (inside the set's
    /// folder), with the image areas' crops in an images folder in it, linked relatively: the
    /// folder can be moved as a whole. The page markers are left out.
    private func exportWithImages(_ kind: ExportFormat) {
        let text = exportText
        let blocks = DocumentText.blocks(of: text, markPageBreaks: false)
        let resolved = RichExport.resolve(blocks, pages: figureSources)
        let base = Library.folderName(for: set.name)
        let markdown = kind == .markdownFolder
        let folder = set.folder.appendingPathComponent(
            markdown ? String(localized: "\(base) (Markdown)") : String(localized: "\(base) (website)"), isDirectory: true)
        let file = folder.appendingPathComponent(markdown ? base + ".md" : "index.html")
        let title = set.name, language = set.textLanguage
        exporting = true
        Task.detached(priority: .userInitiated) {
            let result = Result {
                let images = folder.appendingPathComponent(RichExport.imagesFolderName, isDirectory: true)
                // Only this export's crops: earlier ones may be of areas since removed.
                try? FileManager.default.removeItem(at: images)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                if !resolved.isEmpty { try RichExport.writeCrops(resolved, to: images) }
                let output = markdown
                    ? RichExport.markdown(text, resolved: resolved)
                    : RichExport.html(blocks, resolved: resolved, title: title, language: language)
                try output.write(to: file, atomically: true, encoding: .utf8)
            }
            await MainActor.run {
                exporting = false
                switch result {
                case .success: NSWorkspace.shared.activateFileViewerSelecting([file])
                case .failure(let error): errorMessage = String(localized: "Export failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func exportTextOnly() {
        let blocks = DocumentText.blocks(of: exportText, markPageBreaks: false)
        let resolved = RichExport.resolve(blocks, pages: figureSources)
        let base = Library.folderName(for: set.name)
        let url = set.folder.appendingPathComponent(String(localized: "\(base) (text).pdf"))
        let title = set.name
        exporting = true
        Task.detached(priority: .userInitiated) {
            let result = Result {
                try TextPDFExporter.export(blocks: blocks, images: RichExport.crops(resolved), title: title, to: url)
            }
            await MainActor.run {
                exporting = false
                switch result {
                case .success: NSWorkspace.shared.activateFileViewerSelecting([url])
                case .failure(let error): errorMessage = String(localized: "Export failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func exportScans() {
        // After combining, each page's hidden text is its part of the document text (a page
        // whose marker was deleted keeps its own text); before, the page's own text.
        let slices = set.documentSlices
        let inputs = set.pages.filter { !set.isImageMissing($0.id) }.map {
            PDFExporter.PageInput(imageURL: set.url(for: $0), lines: $0.ocrLines ?? [], editedText: slices[$0.id] ?? $0.editedText)
        }
        let base = Library.folderName(for: set.name)
        let pdfURL = set.folder.appendingPathComponent(base + ".pdf")
        let title = set.name
        exporting = true
        Task.detached(priority: .userInitiated) {
            let result = Result {
                try PDFExporter.export(pages: inputs, title: title, to: pdfURL)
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

/// "Document text" row above the pages: the set's joined text and whether it's up to date.
private struct DocumentRow: View {
    @ObservedObject var set: DocumentSet

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 28 + 56 + 10, alignment: .center)
            VStack(alignment: .leading, spacing: 3) {
                Text("Document Text").font(.body)
                status
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var status: some View {
        if set.document == nil || (set.documentIsStale && set.document?.edited != true) {
            // Joined again by itself when opened.
            Label("Follows the pages", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(.secondary).font(.caption)
        } else if set.documentIsStale {
            Label("Pages have changed", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange).font(.caption)
        } else if set.document?.edited == true {
            Label("Edited by you", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green).font(.caption)
        } else {
            Label("Lines joined", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green).font(.caption)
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
