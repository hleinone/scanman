import SwiftUI
import AppKit

/// The set's text as one document, with lines joined over all pages: the last step, for
/// headings and other finishing touches. Shown when the "Document text" row above the page
/// list is selected. The lines are joined by themselves whenever the pages have changed,
/// unless the text here has been edited by hand.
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

    struct PageRequest: Equatable {
        var page: UUID
        var token: Int
    }

    @State private var draft = ""
    @StateObject private var tools = DocumentEditorTools()
    @State private var previewImages: [String: CGImage] = [:]
    @AppStorage("markdownPreview") private var showPreview = false
    @Environment(\.undoManager) private var undoManager
    /// The page the cursor is on (1-based), shown above the text.
    @State private var cursorPage = 1
    /// The area whose image tag has the cursor: selected and editable on its page's scan.
    @State private var cursorFigure: String?
    /// The page the scan shows and where, following the text; not observed here, so
    /// scrolling the text redraws only the scan.
    @State private var sync = TextScrollSync()
    @State private var showMetadata = false
    /// An image just added with Lisää kuva, its area not drawn yet.
    @State private var newFigure: String?
    /// Asking before joining again over text edited by hand.
    @State private var confirmJoinAgain = false

    /// Every page's image areas, for the preview's pictures.
    private var thumbnailSources: [FigureThumbnails.Source] {
        self.set.pages.filter { !self.set.isImageMissing($0.id) }
            .flatMap { FigureThumbnails.sources(for: $0, imageURL: self.set.url(for: $0)) }
    }

    var body: some View {
        Group {
            if set.pages.isEmpty {
                ContentUnavailableView {
                    Label("No pages yet", systemImage: "doc.text")
                } description: {
                    Text("The document text is made from the pages, with their lines joined into paragraphs, once there are some.")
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
        .onAppear(perform: joinIfNeeded)
        .onAppear {
            tools.onEscape = {
                guard let id = drawingFigure else { return false }
                drawingCancelled(id)
                return true
            }
        }
        // A page's part was replaced while a paragraph continued across its marker: select the
        // boundary for checking.
        .onChange(of: set.boundaryToCheck) { _, check in
            guard let check else { return }
            DispatchQueue.main.async { showBoundary(page: check.page) }
        }
        // A page thumbnail was clicked: go to its page in the text, once the text is laid out.
        .task(id: pageRequest) {
            guard let request = pageRequest else { return }
            try? await Task.sleep(for: .milliseconds(250))
            goToPage(request)
        }
        .confirmationDialog("Join the lines again?", isPresented: $confirmJoinAgain) {
            Button("Join Again", role: .destructive, action: joinAgain)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The document text is made anew from the pages. Everything you have edited in the document text (headings, paragraphs, images, corrections) is replaced. Undo (⌘Z) brings it back.")
        }
        .onChange(of: set.pagesFingerprint) { joinIfNeeded() }
    }

    private func textPane(_ document: JoinedDocument) -> some View {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Document Text").font(.headline)
                        if document.edited {
                            Text("edited by you").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if document.edited && !set.documentIsStale {
                            Button("Join Again", action: requestJoinAgain)
                                .controlSize(.small)
                                .help("Make the document text anew from the pages. Your edits here are replaced (Undo brings them back).")
                        }
                        Button("Save Text", action: save)
                            .controlSize(.small)
                            .disabled(draft == document.text)
                    }
                    if set.documentIsStale {
                        staleBanner
                    }
                    pagesBanners
                    let gaps = set.pagesWithGaps
                    if !gaps.isEmpty {
                        gapsNote(gaps)
                    }
                    toolRow
                    ZStack {
                        DocumentEditor(text: $draft, language: set.textLanguage, tools: tools,
                                       figuresWithArea: set.figureIDs,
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
                            ScrollSyncReader(sync: sync) { sync in
                                MarkdownPreview(text: draft, images: previewImages, startAt: sync.topSource,
                                                onScroll: textScrolled, scrollRequest: previewRequest, highlightedFigure: sync.selection.figure,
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
                    .task(id: thumbnailSources) {
                        previewImages = await FigureThumbnails.make(thumbnailSources, maxSide: 900)
                            .compactMapValues { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
                    }
                        .border(Color(nsColor: .separatorColor))
                    Text("Grey “— Page —” lines mark where each scanned page starts. Exports made from the text leave them out.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .onAppear { draft = document.text }
                .onChange(of: document.text) { old, new in
                    draft = Page.draft(draft, afterFinalTextChangedFrom: old, to: new)
                }
                .onDisappear(perform: save)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    save()
                }
    }

    // MARK: The scan of the page at the top of the text, or the cursor's

    /// The text scrolled: remember the place, and if the user scrolled, the scan follows.
    private func textScrolled(_ top: ScrollSync.SourcePoint, _ reading: ScrollSync.Reading, byUser: Bool) {
        sync.topSource = top
        if byUser { sync.textScrolled(to: reading) }
    }

    /// Request for the preview to go to a page (the editor is scrolled directly).
    @State private var previewRequest: MarkdownPreview.ScrollRequest?

    /// Brings page `request.page`'s marker to the reading line in the Markdown or the preview,
    /// and the scan shows that page; until the text is scrolled.
    private func goToPage(_ request: PageRequest) {
        guard let number = set.documentPageNumber(of: request.page),
              let offset = DocumentText.markerOffset(page: number, in: draft) else { return }
        let point = ScrollSync.point(at: offset, in: draft as NSString)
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
    /// the marker to the reading line), for checking after its part was replaced.
    private func showBoundary(page number: Int) {
        guard let range = DocumentText.boundaryRange(page: number, in: draft) else { return }
        if showPreview {
            guard let offset = DocumentText.markerOffset(page: number, in: draft) else { return }
            previewRequest = .init(point: ScrollSync.point(at: offset, in: draft as NSString),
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
        let number = page.flatMap { set.documentPageNumber(of: $0.id) }
        sync.select(number == nil ? nil : id, page: number)
    }

    private var scanPane: some View {
        ScrollSyncReader(sync: sync) { sync in
            scanPane(followed: sync.shownPage, target: sync.target, selected: sync.selection.figure)
        }
    }

    @ViewBuilder
    private func scanPane(followed: Int, target: TextScrollSync.Target?, selected: String?) -> some View {
        ZStack(alignment: .topLeading) {
            Color(nsColor: .underPageBackgroundColor)
            // The text's page markers number the pages in their order when joined.
            if let page = set.documentPageIDs[safe: followed - 1].flatMap(set.page) ?? set.pages.first {
                let pageID = page.id
                let number = (set.pages.firstIndex { $0.id == pageID } ?? 0) + 1
                if set.isImageMissing(pageID) {
                    ContentUnavailableView("Image missing", systemImage: "photo.badge.exclamationmark")
                } else {
                    PagePreview(url: set.url(for: page), version: page.imageVersion, marks: PageMarks(check: page.check),
                                figures: page.figureList,
                                onChange: { id, quad in
                                    editFigures(String(localized: "Change Image Area"), page: pageID) { set.updateFigure(id, quad: quad, page: pageID) }
                                },
                                onSnap: { id in
                                    editFigures(String(localized: "Fit Corners"), page: pageID) {
                                        if !set.fitFigureCorners(id, page: pageID) { NSSound.beep() }
                                    }
                                },
                                onRemove: { id in
                                    editFigures(String(localized: "Remove Image Area"), page: pageID) { set.removeFigure(id, page: pageID) }
                                },
                                active: selected,
                                drawing: drawingFigure,
                                onDrawn: { id, rect in
                                    newFigure = nil
                                    addArea(rect, id: id, page: pageID)
                                },
                                onSelect: { id in tools.areaSelectedOnScan(id, select: selectFigure) },
                                onDrawCancelled: drawingCancelled,
                                follow: target.flatMap { target in
                                    target.page == set.documentPageNumber(of: pageID)
                                        ? .init(y: ScrollSync.scanY(snippet: target.snippet, fraction: target.fraction,
                                                                         lines: page.ocrLines ?? []),
                                                at: target.line, token: target.token)
                                        : nil
                                })
                        .id("\(pageID)#\(page.imageVersion)")
                        .padding(16)
                }
                ScanPageToolbar(set: set, pageID: pageID, actions: pageActions)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .onChange(of: pageID, initial: true) { onShownPage(pageID) }
                Text("Page \(number)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .padding(8)
            }
        }
    }

    /// A tag with the cursor in it whose figure has no area (typed by hand): the next drag on
    /// the scan marks its area.
    private var drawingFigure: String? {
        guard let id = cursorFigure, !set.figureIDs.contains(id) else { return nil }
        return id
    }

    /// Lisää kuva: a new tag at the cursor; the scan (on the cursor's page) waits for its area
    /// to be drawn (crosshair). Escape, or a click without a drag, takes the tag out again.
    private func addImageAtCursor() {
        let id = Figure.newID(avoiding: set.figureIDs.union(DocumentSet.figureIDs(in: draft)))
        if tools.insertImageTag(id) { newFigure = id } else { NSSound.beep() }
    }

    /// Drawing an image's area was given up: a tag just added goes again; a tag typed by hand
    /// stays, without its area.
    private func drawingCancelled(_ id: String) {
        if id == newFigure { tools.removeImageTag(id) }
        newFigure = nil
        cursorFigure = nil
    }

    /// An image's area drawn on the scan: the tag (just added, or typed by hand) gets it.
    private func addArea(_ rect: CGRect, id: String, page pageID: UUID) {
        let line = tools.tagInsertionLine ?? 0
        var added: String?
        editFigures(String(localized: "Add Image Area"), page: pageID, followDocument: false) {
            added = set.addImageFromDocument(rect: rect, id: id, beforeLine: line, page: pageID)
        }
        guard let added else { return }
        // Once the text has the tag, put the cursor in it, which selects the area on the scan.
        func reveal(_ tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if !tools.revealFigure(added, focus: true), tries > 0 { reveal(tries - 1) }
            }
        }
        reveal(5)
    }

    /// An undoable change of a page's areas from here. The document text's tags stay; a text
    /// not edited by hand follows the pages.
    private func editFigures(_ actionName: String, page: UUID, followDocument: Bool = true, _ change: () -> Void) {
        save()
        guard let before = set.figureSnapshot(page) else { return }
        let wasCurrent = !set.documentIsStale
        change()
        if followDocument { set.documentFollowsAreaChange(wasCurrent: wasCurrent) }
        Self.registerFigureUndo(undoManager, set: set, page: page, restoring: before, actionName: actionName)
    }

    private static func registerFigureUndo(_ undoManager: UndoManager?, set: DocumentSet, page: UUID,
                                           restoring snapshot: DocumentSet.FigureSnapshot, actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: set) { set in
            guard let current = set.figureSnapshot(page) else { return }
            set.restore(snapshot, page: page)
            registerFigureUndo(undoManager, set: set, page: page, restoring: current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    /// Joins the lines by itself while the text here hasn't been edited by hand.
    private func joinIfNeeded() {
        if let document = set.document, draft != document.text, !draft.isEmpty { return }
        set.joinLinesIfNeeded()
    }

    /// Join Again: asks first when the document text was edited by hand.
    private func requestJoinAgain() {
        if set.document?.edited == true || draft != set.document?.text { confirmJoinAgain = true } else { joinAgain() }
    }

    /// Replaces the document text with the pages joined anew; Undo brings the old text back.
    private func joinAgain() {
        save()
        let before = set.document
        set.joinLines()
        Self.registerUndo(undoManager, set: set, restoring: before)
    }

    private static func registerUndo(_ undoManager: UndoManager?, set: DocumentSet, restoring document: JoinedDocument?,
                                     actionName: String = String(localized: "Join Again")) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: set) { set in
            let current = set.document
            set.restoreDocument(document)
            registerUndo(undoManager, set: set, restoring: current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    /// Find & Replace and spell checking, for tidying up before export.
    private var toolRow: some View {
        HStack(spacing: 8) {
            if !showPreview {
                Button(action: addImageAtCursor) {
                    Label("Add Image", systemImage: "photo.badge.plus")
                }
                .labelStyle(.iconOnly)
                .help("Add an image at the cursor: then drag on the scan to mark its area (Escape cancels)")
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

    static func unknownSummary(_ count: Int) -> String { TextToolButtons.unknownSummary(count) }

    /// Pages have changed since the lines were joined, and the text here was edited by hand,
    /// so it isn't joined again by itself.
    private var staleBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary)
            Text("Pages have changed since the lines were joined")
                .font(.callout)
            Spacer()
            Button("Join Again", action: requestJoinAgain)
                .help("Make the document text anew from the pages. Your edits here are replaced (Undo brings them back).")
            Button("Ignore") { save(); set.acceptDocumentAsIs() }
                .help("Keep this text as it is")
        }
        .controlSize(.small)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }

    /// Pages added or removed after combining: their sections aren't in the document text yet
    /// (or are still there), until the user says so.
    @ViewBuilder
    private var pagesBanners: some View {
        let new = set.pagesNotInDocument.count, removed = set.removedPagesInDocument.count
        if new > 0 {
            banner(new == 1 ? String(localized: "1 new page isn't in the document yet")
                            : String(localized: "\(new) new pages aren't in the document yet"),
                   systemImage: "doc.badge.plus", button: String(localized: "Add to Document"),
                   help: String(localized: "Add the new pages' texts to the document text, each after the page before it, with its page mark. Undo (⌘Z) takes them out again.")) {
                save()
                if let before = set.addNewPagesToDocument() {
                    Self.registerUndo(undoManager, set: set, restoring: before, actionName: String(localized: "Add to Document"))
                }
            }
        }
        if removed > 0 {
            banner(removed == 1 ? String(localized: "The text of 1 removed page is still in the document")
                                : String(localized: "The text of \(removed) removed pages is still in the document"),
                   systemImage: "doc.badge.minus", button: String(localized: "Remove from Document"),
                   help: String(localized: "Remove the removed pages' parts, with their page marks, from the document text. Undo (⌘Z) brings them back.")) {
                save()
                if let before = set.removeRemovedPagesFromDocument() {
                    Self.registerUndo(undoManager, set: set, restoring: before, actionName: String(localized: "Remove from Document"))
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
    private func gapsNote(_ gaps: [(number: Int, gaps: Int)]) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: String(localized: "Gaps to fill:") + " " + gaps.map { page in
                page.gaps == 1 ? String(localized: "Page \(page.number): 1 gap")
                               : String(localized: "Page \(page.number): \(page.gaps) gaps")
            }.joined(separator: ", "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            Spacer()
            if let first = gaps.first, set.pages.indices.contains(first.number - 1) {
                Button("Fill Gaps") { save(); onFillGaps(set.pages[first.number - 1].id) }
                    .controlSize(.small)
                    .help("Fill the gaps on the page, with each one shown on the scan. The document text follows.")
            }
        }
    }

    private func save() {
        guard set.document != nil, FileManager.default.fileExists(atPath: set.manifestURL.path) else { return }
        set.saveDocumentText(draft)
    }
}

/// Find & Replace, Next Unknown Word and the unknown-word count, for a `DocumentEditor`.
/// Shared by the document text and the page text.
extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

struct TextToolButtons: View {
    @ObservedObject var tools: DocumentEditorTools

    var body: some View {
        Button { tools.showFindAndReplace() } label: {
            Label("Find & Replace", systemImage: "magnifyingglass")
        }
        .help("Find text and replace it (⌥⌘F). ⌘F finds, ⌘G finds the next one.")
        Button { tools.selectNextUnknownWord() } label: {
            Label("Next Unknown Word", systemImage: "textformat.abc.dottedunderline")
        }
        .disabled(tools.unknownCount == 0)
        .help("Select the next word the spell checker doesn't know. Control-click it for suggestions, or to learn or ignore it.")
        if let count = tools.unknownCount {
            Text(Self.unknownSummary(count))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        if let language = tools.languageWithoutDictionary {
            Text("No spell checking for \(LanguageNames.name(for: language))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("macOS has no spelling dictionary for this language, so the language is detected automatically.")
        }
    }

    static func unknownSummary(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "No unknown words")
        case 1: String(localized: "1 unknown word")
        default: String(localized: "\(count) unknown words")
        }
    }
}

/// Plain-text editor for the document text and the page text: TextKit 1, with the find bar
/// and spell checking. Page marker lines (in the document text) show as a grey, centred
/// "— Page 4 —" and can't be edited, so they stay intact.
struct DocumentEditor: NSViewRepresentable {
    @Binding var text: String
    /// The set's text language (a Vision code such as "fi-FI"), for spell checking.
    let language: String
    let tools: DocumentEditorTools
    /// Figure ids that have an area. An image tag whose id isn't among them (typed or pasted
    /// by hand) is red; nil when not known (all tags are then shown alike).
    var figuresWithArea: Set<String>? = nil
    /// The figure whose image tag line the cursor is on (nil when it's on another line).
    var onCursorFigure: (String?) -> Void = { _ in }
    /// The source page (1-based) the cursor is on, from the page marker lines (document text).
    var onCursorPage: (Int) -> Void = { _ in }
    /// The text scrolled: the Markdown now at the top, its page and how far into it, and
    /// whether the user scrolled (rather than the program). Only while `isActive`.
    var onScroll: ((ScrollSync.SourcePoint, ScrollSync.Reading, Bool) -> Void)? = nil
    /// False while the editor is hidden (under the preview).
    var isActive = true
    /// The user clicked text that isn't an image tag: the clicked line, its page and how far
    /// into it, and where the line is in the view.
    var onTextClicked: ((ScrollSync.Reading) -> Void)? = nil
    /// False to show the text read-only (a page's text after combining).
    var isEditable = true

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: DocumentEditor
        var restyling = false
        var scrollObserver: NSObjectProtocol?

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        /// The text was set from outside (opening, or joined again): setting it leaves the
        /// cursor at its end, which would show the last page. Put the cursor back (at the start
        /// when opening) and the scroll position too, and once laid out, the scan shows the text
        /// at the reading line: the visible text wins over the cursor.
        var loaded = false
        func textReplaced(_ view: NSTextView, scroll: NSScrollView, selection: NSRange, origin: CGPoint) {
            let first = !loaded
            loaded = true
            DispatchQueue.main.async { [weak self, weak view, weak scroll] in
                guard let self, let view, let scroll = scroll as? SyncScrollView else { return }
                view.setSelectedRange(ScrollSync.cursorAfterReplacingText(selection: selection,
                                                                          length: (view.string as NSString).length,
                                                                          opening: first))
                if !first {
                    scroll.scrollProgrammatically {
                        scroll.contentView.setBoundsOrigin(scroll.contentView.constrainBoundsRect(
                            CGRect(origin: origin, size: scroll.contentView.bounds.size)).origin)
                        scroll.reflectScrolledClipView(scroll.contentView)
                    }
                }
                self.scrolled(scroll, force: true)
            }
        }

        func scrolled(_ scroll: SyncScrollView, force: Bool = false) {
            guard parent.isActive, let onScroll = parent.onScroll, let view = scroll.documentView as? NSTextView else { return }
            let string = view.string as NSString
            let line = view.readingLine
            let reading = view.visibleCharacter(at: line)
            onScroll(ScrollSync.point(at: view.topVisibleCharacter, in: string),
                     ScrollSync.Reading(position: ScrollSync.readingPosition(at: reading, in: string, atTop: view.isScrolledToTop),
                                        snippet: view.snippet(at: reading), line: line),
                     force || scroll.isUserScrolling)
        }

        init(_ parent: DocumentEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = DocumentEditor.stored(view.string)
            restyle(view)
            parent.tools.textChanged()
        }

        /// Every edit, typing included (this supersedes the single-range method): refused if
        /// it touches a page marker line. Replace All is the exception: it replaces everywhere
        /// else and leaves the markers as they are.
        func textView(_ textView: NSTextView, shouldChangeTextInRanges affectedRanges: [NSValue],
                      replacementStrings: [String]?) -> Bool {
            let markers = DocumentEditor.protectedRanges(in: textView.string as NSString)
            let ranges = affectedRanges.map(\.rangeValue)
            let allowed = DocumentEditor.allowedReplacements(ranges, replacementStrings, markers: markers)
            if allowed.count == ranges.count { return true }
            if !allowed.isEmpty, replacementStrings != nil {
                // Can't change the ranges asked for, so refuse and make the allowed changes
                // as one undoable edit, through the same path as typing.
                DispatchQueue.main.async {
                    let values = allowed.map { NSValue(range: $0.range) }
                    guard textView.shouldChangeText(inRanges: values, replacementStrings: allowed.map(\.string)),
                          let storage = textView.textStorage else { return }
                    storage.beginEditing()
                    for change in allowed.reversed() {
                        storage.replaceCharacters(in: change.range, with: change.string)
                    }
                    storage.endEditing()
                    textView.didChangeText()
                }
            } else {
                NSSound.beep()
            }
            return false
        }

        /// Escape while an image's area is being drawn on the scan gives it up.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) { return parent.tools.onEscape() }
            return false
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            if DocumentEditor.touches(range, DocumentEditor.protectedRanges(in: textView.string as NSString)) {
                NSSound.beep()
                return false
            }
            return true
        }

        private var lastCursorFigure: String??

        var styledFigures: Set<String>?
        private var lastCursorPage: Int?

        /// Code, links and web addresses, worked out when the text was last styled.
        var unchecked: [NSRange] = []

        /// No spelling marks on image placeholder lines (their targets aren't words), in code
        /// or on links and web addresses.
        func textView(_ textView: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int {
            let string = textView.string as NSString
            guard value != 0, range.location < string.length else { return value }
            if unchecked.contains(where: { NSIntersectionRange($0, range).length > 0 }) { return 0 }
            let line = string.lineRange(for: NSRange(location: range.location, length: 0))
            return Markdown.isImageLine(string.substring(with: line).trimmingCharacters(in: .newlines)) ? 0 : value
        }

        static func isClick(in view: NSView) -> Bool {
            guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains(event.type),
                  event.window === view.window else { return false }
            return view.visibleRect.contains(view.convert(event.locationInWindow, from: nil))
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? EditorTextView else { return }
            var figure = view.figureAtCursor
            // Read-only text: only a click into a tag selects its image (not where the cursor
            // happens to start).
            if !view.isEditable, figure != nil, !Self.isClick(in: view) { figure = nil }
            if lastCursorFigure != .some(figure) {
                lastCursorFigure = .some(figure)
                parent.onCursorFigure(figure)
            }
            let string = view.string as NSString
            let cursor = view.selectedRange().location
            var page = 1
            for marker in DocumentEditor.markerLineRanges(in: string) where marker.location <= cursor {
                page = DocumentText.page(ofMarkerLine: string.substring(with: marker)) ?? page
            }
            if lastCursorPage != page {
                lastCursorPage = page
                parent.onCursorPage(page)
            }
            // A click in the text (not a tag): the scan goes to the clicked line's place.
            if figure == nil, parent.isActive, let onTextClicked = parent.onTextClicked,
               let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type),
               event.window === view.window,
               view.visibleRect.contains(view.convert(event.locationInWindow, from: nil)) {
                let line = view.lineStart(ofCharacter: cursor)
                onTextClicked(ScrollSync.Reading(position: ScrollSync.pagePosition(at: line, in: string),
                                                 snippet: view.snippet(at: line), line: view.visibleFraction(ofCharacter: line)))
            }
        }

        func restyle(_ view: NSTextView) {
            guard !restyling, let storage = view.textStorage else { return }
            restyling = true
            defer { restyling = false }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes(DocumentEditor.bodyAttributes, range: full)
            unchecked = DocumentEditor.codeAndLinkRanges(in: storage.string as NSString)
            for range in unchecked {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
            }
            // Light Markdown styling: headings bold and larger, image lines dimmed. Only
            // attributes change, so find, spell checking and markers work as on plain text.
            let string = storage.string as NSString
            for line in DocumentEditor.lineRanges(in: string) {
                let text = string.substring(with: line)
                if let level = Markdown.headingLevel(text) {
                    // Headings in bold, their hashes dimmed; the same size, so nothing moves.
                    storage.addAttribute(.font, value: DocumentEditor.headingFont(level: level), range: line)
                    storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor,
                                         range: NSRange(location: line.location, length: min(level, line.length)))
                } else if Markdown.isImageLine(text) {
                    // A tag whose figure has no area yet is red, with a hint; the others dimmed.
                    let id = Markdown.figureID(inLine: text)
                    if let id, view.isEditable, let known = parent.figuresWithArea, !known.contains(id) {
                        storage.addAttribute(.foregroundColor, value: NSColor.systemRed, range: line)
                        storage.addAttribute(.toolTip, value: String(localized: "This image has no area yet. With the cursor here, drag on the scan to mark it."), range: line)
                    } else {
                        storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line)
                    }
                }
            }
            for marker in DocumentEditor.markerLineRanges(in: storage.string as NSString) {
                storage.addAttributes(DocumentEditor.markerAttributes, range: marker)
                // Hide the private-use character that identifies the line.
                storage.addAttributes([.foregroundColor: NSColor.clear, .font: NSFont.systemFont(ofSize: 1)],
                                      range: NSRange(location: marker.location, length: 1))
            }
            storage.endEditing()
            view.typingAttributes = DocumentEditor.bodyAttributes
        }
    }

    /// The Markdown source is shown in the system's monospaced font, at the body text size.
    static let bodyAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular),
        .foregroundColor: NSColor.textColor,
    ]

    static let markerAttributes: [NSAttributedString.Key: Any] = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        return [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]
    }()

    /// Marker lines with their line break: deleting the break would pull the next line in.
    /// Code blocks (fenced or indented), inline code, links' targets and web addresses: not
    /// words, so not spell checked.
    static func codeAndLinkRanges(in string: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var fence: Character?
        var previousBlank = true
        var location = 0
        while location < string.length {
            let line = string.lineRange(for: NSRange(location: location, length: 0))
            let text = string.substring(with: line).trimmingCharacters(in: .newlines)
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            let isFence = trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
            if let open = fence {
                ranges.append(line)
                if isFence && trimmed.first == open { fence = nil }
            } else if isFence {
                fence = trimmed.first
                ranges.append(line)
            } else if (text.hasPrefix("    ") || text.hasPrefix("\t")) && !trimmed.isEmpty && previousBlank && !Markdown.isListItem(trimmed) {
                ranges.append(line)
                location = NSMaxRange(line)
                continue  // the next indented line goes on with the block
            }
            previousBlank = trimmed.isEmpty
            location = NSMaxRange(line)
        }
        let all = NSRange(location: 0, length: string.length)
        let patterns = [#"`[^`\n]+`"#, #"\]\([^)\s]*\)"#, #"<[a-zA-Z][a-zA-Z0-9+.-]*:[^>\s]*>"#, #"\b(?:https?://|www\.)[^\s<>()]+"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            ranges += regex.matches(in: string as String, range: all).map(\.range)
        }
        return ranges
    }

    static func protectedRanges(in string: NSString) -> [(line: NSRange, content: NSRange)] {
        markerLineRanges(in: string).map { content in
            var line = content
            if NSMaxRange(line) < string.length { line.length += 1 }
            return (line, content)
        }
    }

    /// The changes of a multi-range edit (Replace All) that don't touch a marker line. Empty
    /// for an attribute-only change (no strings) that touches one.
    static func allowedReplacements(_ ranges: [NSRange], _ strings: [String]?,
                                    markers: [(line: NSRange, content: NSRange)]) -> [(range: NSRange, string: String)] {
        guard let strings, strings.count == ranges.count else {
            return ranges.contains { touches($0, markers) } ? [] : ranges.map { ($0, "") }
        }
        return zip(ranges, strings).filter { !touches($0.0, markers) }.map { (range: $0.0, string: $0.1) }
    }

    /// Whether a change of `range` touches a marker line, including typing at its start.
    static func touches(_ range: NSRange, _ markers: [(line: NSRange, content: NSRange)]) -> Bool {
        markers.contains { marker in
            NSIntersectionRange(marker.line, range).length > 0
                || (range.length == 0 && range.location >= marker.line.location
                    && range.location < NSMaxRange(marker.content))
        }
    }

    static func headingFont(level: Int) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .bold)
    }

    /// Every line's range, without its line break.
    static func lineRanges(in string: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var location = 0
        while location < string.length {
            let line = string.lineRange(for: NSRange(location: location, length: 0))
            var content = line
            while content.length > 0,
                  let scalar = UnicodeScalar(string.character(at: NSMaxRange(content) - 1)),
                  CharacterSet.newlines.contains(scalar) {
                content.length -= 1
            }
            ranges.append(content)
            location = NSMaxRange(line)
        }
        return ranges
    }

    /// Lines whose words aren't checked for spelling: page markers and image placeholders.
    static func uncheckedLineRanges(in string: NSString) -> [NSRange] {
        markerLineRanges(in: string) + lineRanges(in: string).filter {
            Markdown.isImageLine(string.substring(with: $0))
        }
    }

    /// Ranges of marker lines (without their line break).
    static func markerLineRanges(in string: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var location = 0
        while location < string.length {
            let line = string.lineRange(for: NSRange(location: location, length: 0))
            var content = line
            while content.length > 0, let last = string.substring(with: NSRange(location: NSMaxRange(content) - 1, length: 1)).first,
                  last.isNewline {
                content.length -= 1
            }
            if content.length > 0, string.character(at: content.location) == 0xE000 {
                ranges.append(content)
            }
            location = NSMaxRange(line)
        }
        return ranges
    }

    /// Stored form → editor form: marker lines get a readable label after the identifying character.
    static func display(_ stored: String) -> String {
        stored.components(separatedBy: "\n").map { line in
            guard let page = DocumentText.page(ofMarkerLine: line) else { return line }
            return String(DocumentText.markerPrefix) + String(localized: "— Page \(page) —")
        }.joined(separator: "\n")
    }

    /// Editor form → stored form.
    static func stored(_ display: String) -> String {
        display.components(separatedBy: "\n").map { line in
            DocumentText.page(ofMarkerLine: line).map { DocumentText.markerLine(page: $0) } ?? line
        }.joined(separator: "\n")
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Self.textKit1ScrollView()
        if let view = scroll.documentView as? NSTextView {
            view.delegate = context.coordinator
            view.isRichText = false
            view.allowsUndo = true
            view.isAutomaticQuoteSubstitutionEnabled = false
            view.isAutomaticTextReplacementEnabled = false
            view.isAutomaticSpellingCorrectionEnabled = false
            view.textContainerInset = NSSize(width: 6, height: 6)
            view.drawsBackground = true
            view.backgroundColor = .textBackgroundColor
            // Find & Replace (⌘F, ⌥⌘F, ⌘G) and spell checking.
            view.usesFindBar = true
            view.isIncrementalSearchingEnabled = true
            view.isContinuousSpellCheckingEnabled = true
            view.isGrammarCheckingEnabled = false
            tools.attach(view, language: language)
        }
        if let scroll = scroll as? SyncScrollView {
            let coordinator = context.coordinator
            coordinator.scrollObserver = scroll.observeScrolling { [weak scroll, weak coordinator] in
                guard let scroll else { return }
                coordinator?.scrolled(scroll)
            }
        }
        return scroll
    }

    /// A scrolling plain-text view on TextKit 1 with contiguous layout. With TextKit 2 (the
    /// default), the find bar doesn't paint its yellow match highlights, and long text could
    /// be left partly undrawn after the find bar scrolled to a match.
    static func textKit1ScrollView(_ view: NSTextView = EditorTextView(usingTextLayoutManager: false)) -> NSScrollView {
        let scroll = SyncScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.layoutManager?.allowsNonContiguousLayout = false
        scroll.documentView = view
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.parent.tools.detach()
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        tools.isHidden = !isActive
        if let view = scroll.documentView as? NSTextView, view.isEditable != isEditable { view.isEditable = isEditable }
        guard let view = scroll.documentView as? NSTextView else { return }
        var needsRestyle = false
        if Self.stored(view.string) != text {
            let selection = view.selectedRange(), origin = scroll.contentView.bounds.origin
            view.string = Self.display(text)
            needsRestyle = true
            tools.textChanged()
            if !text.isEmpty {
                context.coordinator.textReplaced(view, scroll: scroll, selection: selection, origin: origin)
            }
        }
        if context.coordinator.styledFigures != figuresWithArea {
            context.coordinator.styledFigures = figuresWithArea
            needsRestyle = true
        }
        if needsRestyle { context.coordinator.restyle(view) }
        tools.setLanguage(language)
    }
}

/// Find & Replace and spell checking for the document editor. The spell checker's language
/// is the set's, set for the whole set by `SetSpellLanguage`.
@MainActor
final class DocumentEditorTools: ObservableObject {
    /// Unknown words in the text (outside page marker lines); nil until counted.
    @Published private(set) var unknownCount: Int?
    /// The set's language when the spell checker has no dictionary for it.
    @Published private(set) var languageWithoutDictionary: String?

    private weak var view: NSTextView?
    private var spellLanguage: String?
    private var textLanguage: String?
    private var countTask: Task<Void, Never>?

    func attach(_ view: NSTextView, language: String) {
        self.view = view
        setLanguage(language)
    }

    func detach() {
        countTask?.cancel()
        view = nil
    }

    func setLanguage(_ textLanguage: String) {
        guard textLanguage != self.textLanguage else { return }
        self.textLanguage = textLanguage
        spellLanguage = NSSpellCheckerProxy.shared.language(forTextLanguage: textLanguage)
        languageWithoutDictionary = spellLanguage == nil && !textLanguage.isEmpty ? textLanguage : nil
        textChanged()
    }

    /// Recounts unknown words shortly after the text stops changing.
    func textChanged() {
        countTask?.cancel()
        countTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.count()
        }
    }

    /// The line a new image tag goes before (see `EditorTextView.tagInsertionLine`).
    var tagInsertionLine: Int? { (view as? EditorTextView)?.tagInsertionLine }

    /// Lisää kuva: a new tag for figure `id` at the cursor, the cursor then in it (so the scan
    /// waits for its area to be drawn). False if it couldn't be added.
    @discardableResult
    func insertImageTag(_ id: String) -> Bool {
        guard let view = view as? EditorTextView else { return false }
        view.window?.makeFirstResponder(view)
        return view.insertTagLine(Markdown.placeholder(id: id, description: String(localized: "Image")))
    }

    /// Drawing a just-added image's area was given up: its tag goes again.
    @discardableResult
    func removeImageTag(_ id: String) -> Bool {
        (view as? EditorTextView)?.removeTagLine(figure: id) ?? false
    }

    /// Escape in the text while an image's area is being drawn: given up (true if handled).
    var onEscape: () -> Bool = { false }

    /// Scrolls so that the Markdown at `point` is at the top.
    func scroll(to point: ScrollSync.SourcePoint, fraction: Double = 0) {
        guard let view else { return }
        view.scroll(character: ScrollSync.offset(of: point, in: view.string as NSString), toFraction: fraction)
    }

    /// Selects `range` of the stored text `stored` (as lines and columns, which the editor's
    /// text shares) and scrolls it into view.
    func selectSource(_ range: NSRange, in stored: String) {
        guard let view else { return }
        let s = stored as NSString, shown = view.string as NSString
        let start = ScrollSync.offset(of: ScrollSync.point(at: range.location, in: s), in: shown)
        let end = ScrollSync.offset(of: ScrollSync.point(at: NSMaxRange(range), in: s), in: shown)
        let selection = NSRange(location: start, length: max(end - start, 0))
        view.window?.makeFirstResponder(view)
        view.setSelectedRange(selection)
        view.scrollRangeToVisible(selection)
    }

    /// The editor is hidden under the preview: nothing is to be shown of it.
    var isHidden = false

    /// An image area was selected on the scan (nil: none). While the editor shows, the text
    /// goes to its tag (which selects it); under the preview, `select` marks it there, and the
    /// hidden editor isn't touched (its find indicator would show the raw tag over the preview).
    func areaSelectedOnScan(_ id: String?, select: (String?) -> Void) {
        if isHidden || id == nil { select(id) } else if let id { revealFigure(id) }
    }

    /// Scrolls the text to figure `id`'s placeholder line and selects it.
    @discardableResult
    func revealFigure(_ id: String, focus: Bool = false) -> Bool {
        // The find indicator is drawn over the window, so a hidden editor's would show its
        // raw tag on top of the preview.
        guard let view = view as? EditorTextView, view.reveal(figure: id, indicate: !isHidden) else { return false }
        if focus { view.window?.makeFirstResponder(view) }
        return true
    }

    func showFindAndReplace() {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showReplaceInterface.rawValue
        view.performTextFinderAction(item)
    }

    func selectNextUnknownWord() {
        guard let view else { return }
        let ranges = unknownRanges(in: view)
        unknownCount = ranges.count
        guard let range = UnknownWords.next(after: NSMaxRange(view.selectedRange()), in: ranges) else {
            NSSound.beep()
            return
        }
        view.window?.makeFirstResponder(view)
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
        if !isHidden { view.showFindIndicator(for: range) }
    }

    private func count() {
        guard let view else { return }
        unknownCount = unknownRanges(in: view).count
    }

    private func unknownRanges(in view: NSTextView) -> [NSRange] {
        let string = view.string
        let markers = DocumentEditor.uncheckedLineRanges(in: string as NSString) + DocumentEditor.codeAndLinkRanges(in: string as NSString)
        let tag = view.spellCheckerDocumentTag
        let language = spellLanguage
        return UnknownWords.ranges(length: (string as NSString).length, excluding: markers) { location in
            NSSpellChecker.shared.checkSpelling(of: string, startingAt: location, language: language,
                                                wrap: false, inSpellDocumentWithTag: tag, wordCount: nil)
        }
    }
}
