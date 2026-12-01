import SwiftUI
import AppKit

/// Viimeistely: the set's document text, made by combining the pages, with the scan of the
/// page being read above it. The last stage, for headings and other finishing touches before
/// export. Once combined, this text is the one that's edited; nothing joins it again by itself.
struct DocumentTextView: View {
    @ObservedObject var set: DocumentSet
    /// Go to this page in the text (a page thumbnail was clicked); a new token asks again.
    var pageRequest: PageRequest? = nil
    /// The page actions on the scan pane, for the page it shows.
    var pageActions = PageActions()
    /// The page the scan shows changed (for the page list's mark).
    var onShownPage: (UUID) -> Void = { _ in }
    /// Open the gap filler on this page.
    let onFillGaps: (UUID) -> Void

    /// The document text is saved once typing has stopped this long.
    private static let autosaveDelay: Duration = .milliseconds(1500)
    /// A clicked page thumbnail waits this long before going to its page, for the text to be
    /// laid out first (the view may have only just opened).
    private static let layoutWait: Duration = .milliseconds(250)
    /// A just-added image tag is looked for again after this long, until the editor has it
    /// (the text reaches it on a later update).
    private static let revealRetryDelay: TimeInterval = 0.05

    struct PageRequest: Equatable {
        var page: UUID
        var token: Int
    }

    @State private var draft = ""
    @StateObject private var tools = EditorTools()
    @State private var previewImages: [String: CGImage] = [:]
    @AppStorage("markdownPreview") private var showPreview = false
    @Environment(\.undoManager) private var undoManager
    /// The page the cursor is on (1-based), shown above the text.
    @State private var cursorPage = 1
    /// The image whose tag has the cursor (it's then selected, and without an area it's drawn
    /// on the scan).
    @State private var cursorFigure: String?
    /// The page the scan shows and where, following the text; not observed here, so
    /// scrolling the text redraws only the scan.
    @State private var sync = DocumentViewSync()
    /// The scan's zoom and place, kept as it goes from page to page.
    @State private var scanPlacement = ScanPlacementMemory()
    /// The followed pages' letters, found once per page's lines.
    @State private var scanTexts = ScanTextCache()
    @State private var showMetadata = false
    /// Asking before combining again, which replaces the document text.
    @State private var confirmCombineAgain = false

    var body: some View {
        Group {
            if set.pages.isEmpty {
                ContentUnavailableView {
                    Label("No pages yet", systemImage: "doc.text")
                } description: {
                    Text("The document text is made by combining the pages, once there are some.")
                }
            } else if let document = set.document {
                VSplitView {
                    scanPane
                        .frame(minHeight: 160, idealHeight: 380)
                    textPane(document)
                        .frame(minHeight: 240)
                }
            } else {
                // Viimeistely opens only for a combined set.
                ContentUnavailableView("Not combined yet", systemImage: "doc.on.doc")
            }
        }
        // A page's section was replaced while a paragraph continued across its marker: select the
        // boundary for checking.
        .onChange(of: set.boundaryToCheck) { _, check in
            guard let check else { return }
            DispatchQueue.main.async { showBoundary(page: check.page) }
        }
        // A page thumbnail was clicked: go to its page in the text, once the text is laid out.
        .task(id: pageRequest) {
            guard let request = pageRequest else { return }
            try? await Task.sleep(for: Self.layoutWait)
            goToPage(request)
        }
        .confirmationDialog("Combine the pages again?", isPresented: $confirmCombineAgain) {
            Button("Combine Again", role: .destructive, action: combineAgain)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The document text is made anew from the pages. Everything you have edited in the document text (headings, paragraphs, images, corrections) is replaced. Undo (⌘Z) brings it back.")
        }
    }

    private func textPane(_ document: CombinedDocument) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Document Text").font(.headline)
                Spacer()
                Button("Combine Again") { confirmCombineAgain = true }
                    .controlSize(.small)
                    .help("Make the document text anew from the pages. Your edits here are replaced (Undo brings them back).")
            }
            pagesBanners
            let gaps = set.pagesWithGaps
            if !gaps.isEmpty {
                gapsNote(gaps)
            }
            toolRow
            ZStack {
                MarkdownEditor(text: $draft, language: set.textLanguage, tools: tools,
                               figuresWithArea: set.usedFigureIDs,
                               // Under the preview the hidden editor's cursor drives
                               // nothing (it moves when the text is set again).
                               onCursorFigure: { id in if !showPreview { cursorEnteredFigure(id) } },
                               onCursorPage: { page in
                                   cursorPage = page
                                   if !showPreview { sync.cursorMoved(toPage: page) }
                               },
                               onScroll: textScrolled,
                               isActive: !showPreview,
                               onTextClicked: { sync.textClicked($0) })
                    .opacity(showPreview ? 0 : 1)
                    .allowsHitTesting(!showPreview)
                if showPreview {
                    DocumentViewSyncReader(sync: sync) { sync in
                        MarkdownPreview(text: draft, images: previewImages, startAt: sync.topSource,
                                        onScroll: textScrolled, scrollRequest: previewRequest, selectedFigure: sync.selection.figure,
                                        onSelectFigure: selectFigure,
                                        onTextClicked: { sync.textClicked($0) })
                    }
                }
            }
            .onChange(of: showPreview) { _, preview in
                sync.modeSwitched()
                // Back to the Markdown at the place the preview was showing. (The
                // preview opens at the Markdown's place by itself.)
                if !preview, let top = sync.topSource { tools.scroll(to: top) }
            }
            .figureThumbnails(FigureThumbnails.sources(for: set.pages, in: set), into: $previewImages)
            .border(Color(nsColor: .separatorColor))
            Text("Grey “— Page —” lines mark where each scanned page starts. Exports made from the text leave them out.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .onAppear { draft = document.text }
        .onChange(of: document.text) { old, new in
            draft = Draft.updated(draft, keptTextChangedFrom: old, to: new)
        }
        // Saved shortly after typing stops (a new keystroke starts the wait again), and when
        // the view closes or the app quits. Saving the text as it is changes nothing else: the
        // draft is then the document's text, which `Draft.updated` keeps.
        .task(id: draft) {
            try? await Task.sleep(for: Self.autosaveDelay)
            guard !Task.isCancelled else { return }
            save()
        }
        .onDisappear(perform: save)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            save()
        }
    }

    // MARK: The scan of the page at the top of the text, or the cursor's

    /// The text scrolled: remember the place, and if the user scrolled, the scan follows.
    private func textScrolled(_ top: TextPlaces.SourcePoint, _ point: ScrollSync.FollowPoint, byUser: Bool) {
        sync.topSource = top
        if byUser { sync.textScrolled(to: point) }
    }

    /// Request for the preview to go to a page (the editor is scrolled directly).
    @State private var previewRequest: MarkdownPreview.ScrollRequest?

    /// Brings page `request.page`'s marker to the reading line in the Markdown or the preview,
    /// and the scan shows that page; until the text is scrolled.
    private func goToPage(_ request: PageRequest) {
        guard let number = set.markerNumber(of: request.page),
              let offset = DocumentText.markerOffset(page: number, in: draft) else { return }
        let point = TextPlaces.point(at: offset, in: draft as NSString)
        sync.select(nil, page: nil)
        sync.cursorMoved(toPage: number)
        sync.topSource = point
        if showPreview {
            previewRequest = .init(point: point, token: request.token)
        } else {
            tools.scroll(to: point, fraction: ScrollSync.readingLineBase)
        }
    }

    /// Selects the text around page `number`'s marker in the Markdown (in the preview, brings
    /// the marker to the reading line), for checking after its section was replaced.
    private func showBoundary(page number: Int) {
        guard let range = DocumentText.boundaryRange(page: number, in: draft) else { return }
        if showPreview {
            guard let offset = DocumentText.markerOffset(page: number, in: draft) else { return }
            previewRequest = .init(point: TextPlaces.point(at: offset, in: draft as NSString),
                                   token: (previewRequest?.token ?? 0) + 1)
        } else {
            tools.selectSource(range, in: draft)
        }
    }

    /// The Markdown cursor went into an image tag (or out of one): that image is selected.
    private func cursorEnteredFigure(_ id: String?) {
        cursorFigure = id
        selectFigure(id)
    }

    /// Selects image `id` (nil clears) in both the scan and the preview (`FigureSelection`).
    private func selectFigure(_ id: String?) {
        let page = id.flatMap { id in set.pages.first { $0.figureList.contains { $0.id == id } } }
        let number = page.flatMap { set.markerNumber(of: $0.id) }
        sync.select(number == nil ? nil : id, page: number)
    }

    private var scanPane: some View {
        DocumentViewSyncReader(sync: sync) { sync in
            scanPane(followed: sync.shownPage, target: sync.target, selected: sync.selection.figure)
        }
    }

    @ViewBuilder
    private func scanPane(followed: Int, target: DocumentViewSync.Target?, selected: String?) -> some View {
        ZStack(alignment: .topLeading) {
            Color(nsColor: .underPageBackgroundColor)
            // The text's page markers number the pages in their order when combined.
            if let page = set.documentPageIDs[safe: followed - 1].flatMap(set.page) ?? set.pages.first {
                let pageID = page.id
                let number = set.shownNumber(of: pageID) ?? followed
                if set.isImageMissing(pageID) {
                    ContentUnavailableView("Image missing", systemImage: "photo.badge.exclamationmark")
                } else {
                    FigureScan(set: set, page: page, tools: tools, figuresWithArea: set.usedFigureIDs,
                               selectedFigure: selected, cursorFigure: cursorFigure, saveText: save,
                               onDrawn: { id, rect in addArea(rect, id: id, page: pageID) },
                               onSelect: selectFigure,
                               onDrawingCancelled: { cursorFigure = nil },
                               follow: target.flatMap { target in
                                   target.page == set.markerNumber(of: pageID)
                                       ? .init(y: ScrollSync.scanY(following: target.point, figures: page.figureList,
                                                                        scan: scanTexts.text(for: page)),
                                               at: target.line, forward: target.forward, token: target.token)
                                       : nil
                               },
                               placement: scanPlacement, pageNumber: followed)
                }
                ScanPageToolbar(set: set, pageID: pageID, actions: pageActions)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .onChange(of: pageID, initial: true) {
                        onShownPage(pageID)
                        preloadScans(around: followed)
                    }
                Text("Page \(number)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
            }
        }
    }

    /// Loads the scans of the pages before and after page `number` (in the document's order)
    /// ahead of time, so that following the text on to them shows them at once.
    private func preloadScans(around number: Int) {
        let urls = [number - 1, number + 1].compactMap { set.documentPageIDs[safe: $0 - 1].flatMap(set.page) }
            .filter { !set.isImageMissing($0.id) }
            .map { (set.url(for: $0), $0.imageVersion) }
        guard !urls.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (url, version) in urls { _ = ThumbnailCache.shared.image(for: url, version: version, maxPixel: 2000) }
        }
    }

    /// An image's area drawn on the scan: the tag (just added, or typed by hand) gets it.
    private func addArea(_ rect: CGRect, id: String, page pageID: UUID) {
        let line = tools.tagInsertionLine ?? 0
        var added: String?
        save()
        set.editFigures(page: pageID, actionName: String(localized: "Add Image Area"), undoManager: undoManager) {
            added = set.addImageFromDocument(rect: rect, id: id, beforeLine: line, page: pageID)
        }
        guard let added else { return }
        // Once the text has the tag, put the cursor in it, which selects the area on the scan.
        func reveal(_ tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealRetryDelay) {
                if !tools.revealFigure(added, focus: true), tries > 0 { reveal(tries - 1) }
            }
        }
        reveal(5)
    }

    /// Replaces the document text with the pages combined anew; Undo brings the old text back.
    private func combineAgain() {
        save()
        let before = set.document
        set.combine()
        set.registerDocumentUndo(undoManager, restoring: before, actionName: String(localized: "Combine Again"))
    }

    /// Find & Replace and spell checking, for tidying up before export.
    private var toolRow: some View {
        HStack(spacing: 8) {
            if !showPreview {
                AddImageButton { tools.addImage(avoiding: set.usedFigureIDs.union(Markdown.tagIDs(in: draft))) }
                TextToolButtons(tools: tools)
            }
            Spacer()
            Button { showMetadata = true } label: {
                Label("Details", systemImage: "info.circle")
            }
            .help("The document's details (title, author, date…), written into the exports' metadata")
            .popover(isPresented: $showMetadata, arrowEdge: .bottom) {
                MetadataEditor(set: set)
            }
            PreviewToggle(preview: $showPreview)
        }
        .controlSize(.small)
    }

    /// Pages added, removed or moved after combining: their sections aren't in the document
    /// text yet (or are still there, or in their old order), until the user says so.
    @ViewBuilder
    private var pagesBanners: some View {
        let new = set.pagesNotInDocument.count, removed = set.removedPagesInDocument.count
        if new > 0 {
            banner(new == 1 ? String(localized: "1 new page isn't in the document yet")
                            : String(localized: "\(new) new pages aren't in the document yet"),
                   systemImage: "doc.badge.plus", button: String(localized: "Add to Document"),
                   help: String(localized: "Add the new pages' texts to the document text, each after the page before it, with its page marker. Undo (⌘Z) takes them out again.")) {
                save()
                if let before = set.addNewPagesToDocument() {
                    set.registerDocumentUndo(undoManager, restoring: before, actionName: String(localized: "Add to Document"))
                }
            }
        }
        if removed > 0 {
            banner(removed == 1 ? String(localized: "The text of 1 removed page is still in the document")
                                : String(localized: "The text of \(removed) removed pages is still in the document"),
                   systemImage: "doc.badge.minus", button: String(localized: "Remove from Document"),
                   help: String(localized: "Remove the removed pages' parts, with their page markers, from the document text. Undo (⌘Z) brings them back.")) {
                save()
                if let before = set.removeRemovedPagesFromDocument() {
                    set.registerDocumentUndo(undoManager, restoring: before, actionName: String(localized: "Remove from Document"))
                }
            }
        }
        if set.pageOrderChanged {
            banner(String(localized: "The page order has changed since combining"),
                   systemImage: "arrow.up.arrow.down", button: String(localized: "Reorder Document"),
                   help: String(localized: "Put the pages' sections of the document text in the pages' new order, with their page markers numbered anew. Undo (⌘Z) puts them back.")) {
                save()
                if let before = set.reorderDocumentToPageOrder() {
                    set.registerDocumentUndo(undoManager, restoring: before, actionName: String(localized: "Reorder Document"))
                }
            }
        }
    }

    private func banner(_ text: String, systemImage: String, button: String, help: String,
                        action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(.secondary)
            Text(text).font(.callout)
            Spacer()
            Button(button, action: action).help(help)
        }
        .controlSize(.small)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }

    /// Unfilled [?] gaps on the pages: easiest to fill there, with each one shown on the scan.
    private func gapsNote(_ gaps: [(page: UUID, number: Int, gaps: Int)]) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: String(localized: "Gaps to fill:") + " " + gaps.map { page in
                page.gaps == 1 ? String(localized: "Page \(page.number): 1 gap")
                               : String(localized: "Page \(page.number): \(page.gaps) gaps")
            }.joined(separator: ", "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Spacer()
            if let first = gaps.first {
                Button("Fill Gaps") { save(); onFillGaps(first.page) }
                    .controlSize(.small)
                    .help("Fill the gaps on the page, with each one shown on the scan. The document text follows.")
            }
        }
    }

    private func save() {
        set.saveDocumentText(draft)
    }
}

/// The pages' recognized lines as letters to find text in (`ScrollSync.ScanText`), each made
/// once and kept while the page's image and lines stay the same, so following the text
/// doesn't make them anew on every scroll.
final class ScanTextCache {
    private var texts: [UUID: (version: Int, lines: [TextLine], text: ScrollSync.ScanText)] = [:]

    func text(for page: Page) -> ScrollSync.ScanText {
        let lines = page.ocrLines ?? []
        if let kept = texts[page.id], kept.version == page.imageVersion, kept.lines == lines { return kept.text }
        let text = ScrollSync.ScanText(lines)
        texts[page.id] = (page.imageVersion, lines, text)
        return text
    }
}
