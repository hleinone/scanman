import SwiftUI
import AppKit

struct PageRow: View {
    let number: Int
    let page: Page
    let imageURL: URL
    let isReading: Bool
    var isImageMissing = false
    /// The page the document view's scan shows: a quiet mark (an accent bar and number),
    /// lighter than the list's selection.
    var isCurrent = false

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.title3.monospacedDigit().weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .frame(width: 28, alignment: .trailing)
            Group {
                if isImageMissing {
                    Rectangle().fill(.quaternary)
                        .overlay { Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary) }
                } else {
                    Thumbnail(url: imageURL, version: page.imageVersion, maxPixel: 160)
                }
            }
            .frame(width: 56, height: 72)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    StatusLabel(page: page, isReading: isReading, isImageMissing: isImageMissing)
                    if page.aiText != nil {
                        Image(systemName: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.purple)
                            .help("AI transcription available")
                    }
                }
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        // A faint tint and an accent bar at the edge: lighter than the list's selection.
        .background(alignment: .leading) {
            if isCurrent {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.12))
                    Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 4)
                }
                .padding(.horizontal, -6)
            }
        }
    }

    private var snippet: String {
        let text = Markdown.plainSnippet(page.text)
        return text.isEmpty ? " " : text
    }
}

struct StatusLabel: View {
    let page: Page
    let isReading: Bool
    var isImageMissing = false

    var body: some View {
        if isImageMissing {
            Label("Image missing", systemImage: "photo.badge.exclamationmark").foregroundStyle(.red).font(.caption)
        } else if isReading {
            Label("Reading…", systemImage: "hourglass").foregroundStyle(.secondary).font(.caption)
        } else if let check = page.check {
            switch check.worst {
            case .ok where check.dismissedCount > 0:
                Label("Checked by you", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
            case .ok:
                Label("Looks complete", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
            case .warning:
                Label("Check this page", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
            case .error:
                Label("May be cut off", systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.caption)
            }
        } else {
            Label("Not read yet", systemImage: "circle.dashed").foregroundStyle(.secondary).font(.caption)
        }
    }
}

struct Thumbnail: View {
    let url: URL
    let version: Int
    let maxPixel: Int
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .shadow(radius: 1)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: "\(url.path)#\(version)") {
            let url = url, version = version, maxPixel = maxPixel
            image = await Task.detached {
                ThumbnailCache.shared.image(for: url, version: version, maxPixel: maxPixel)
            }.value
        }
    }
}

struct PageDetailView: View {
    @ObservedObject var set: DocumentSet
    let pageID: UUID
    let onRescan: () -> Void
    let onReadAgain: () -> Void
    let onImproveWithAI: () -> Void
    /// After combining: open the document text at this page.
    var onOpenInDocument: () -> Void = {}
    /// Set when every page is checked and the set isn't combined: Siirry viimeistelyyn.
    var onFinish: (() -> Void)? = nil
    /// Set by the set view to open the gap filler for this page (Fill Gaps in Finishing).
    var gapFillRequested = false
    var onGapFillRequestHandled: () -> Void = {}

    @State private var draft = ""
    @State private var textMode: TextMode = .yours
    @State private var showDismissed = false
    @State private var gapFilling: GapFillSession?
    @StateObject private var textTools = EditorTools()
    /// The selected image: its tag has the text cursor, or it was clicked on the scan or in the
    /// preview. Its area is selected and editable on the scan.
    @State private var selectedFigure: String?
    /// An image just added with Lisää kuva, its area not drawn yet.
    @State private var newFigure: String?
    @State private var previewImages: [String: CGImage] = [:]
    @AppStorage("markdownPreview") private var showPreview = false
    @Environment(\.undoManager) private var undoManager

    private enum TextMode: Hashable { case yours, compare }

    private var page: Page? { self.set.page(pageID) }
    private var number: Int { (self.set.pages.firstIndex { $0.id == pageID } ?? 0) + 1 }

    var body: some View {
        if let page {
            VSplitView {
                preview(page)
                    .frame(minHeight: 280, maxHeight: .infinity)
                bottomPanel(page)
                    .frame(minHeight: 200, idealHeight: 260)
            }
            .onAppear {
                draft = page.text
                if gapFillRequested {
                    onGapFillRequestHandled()
                    DispatchQueue.main.async { if let page = self.set.page(pageID) { openGapFiller(page) } }
                }
            }
            .onChange(of: page.text) { oldValue, newValue in
                draft = Page.draft(draft, afterFinalTextChangedFrom: oldValue, to: newValue)
            }
            // Keep typed text when the page is left without pressing Save Text: another page is
            // selected (also after a new scan or import), another set is opened, or the window closes.
            .onDisappear(perform: saveDraft)
            .sheet(item: $gapFilling) { session in
                GapFillerSheet(session: session) { filled in
                    // After combining, the gaps are filled in the page's section of the document.
                    if set.isCombined {
                        set.setDocumentSection(of: pageID, to: filled)
                        return
                    }
                    draft = filled
                    if let page = self.set.page(pageID) {
                        set.setEditedText(page.editedText(forDraft: filled), for: page.id)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                saveDraft()
            }
            .onChange(of: page.aiText) { _, newValue in
                if newValue == nil { textMode = .yours }
            }
        }
    }

    /// Changes the page's image areas (and the image tags in its text) as one undoable step.
    /// Typed text is saved first, so the image tag change doesn't fight unsaved edits.
    private func editFigures(_ actionName: String, _ change: () -> Void) {
        saveDraft()
        guard let before = set.figureSnapshot(pageID) else { return }
        change()
        Self.registerUndo(undoManager, set: set, page: pageID, restoring: before, actionName: actionName)
    }

    /// Registers restoring `snapshot`; undoing registers the way back, so Redo works too.
    private static func registerUndo(_ undoManager: UndoManager?, set: DocumentSet, page: UUID,
                                     restoring snapshot: DocumentSet.FigureSnapshot, actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: set) { set in
            guard let current = set.figureSnapshot(page) else { return }
            set.restore(snapshot, page: page)
            registerUndo(undoManager, set: set, page: page, restoring: current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    /// Saves the draft if it differs from the page's current text. Same rule as Save Text.
    /// After combining, the page's text isn't edited here.
    private func saveDraft() {
        guard !set.isCombined, let page = self.set.page(pageID), draft != page.text,
              // The set may have just been moved to the Trash; don't recreate its folder.
              FileManager.default.fileExists(atPath: self.set.manifestURL.path)
        else { return }
        set.setEditedText(page.editedText(forDraft: draft), for: page.id)
    }

    // MARK: Preview with check marks

    private func preview(_ page: Page) -> some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor)
            if set.isImageMissing(page.id) {
                ContentUnavailableView {
                    Label("Image missing", systemImage: "photo.badge.exclamationmark")
                } description: {
                    Text("The image file \(page.fileName) isn't in the set's pages folder. The page and its text are kept. Put the file back, or rescan the page.")
                }
            } else {
                PagePreview(url: set.url(for: page), version: page.imageVersion, marks: PageMarks(check: page.check),
                            figures: page.figureList,
                            onChange: { id, quad in
                                editFigures(String(localized: "Change Image Area")) { set.updateFigure(id, quad: quad, page: pageID) }
                            },
                            onSnap: { id in
                                editFigures(String(localized: "Fit Corners")) {
                                    if !set.fitFigureCorners(id, page: pageID) { NSSound.beep() }
                                }
                            },
                            onRemove: { id in editFigures(String(localized: "Remove Image Area")) { set.removeFigure(id, page: pageID) } },
                            selectedFigure: selectedFigure,
                            drawing: drawingFigure(page),
                            onDrawn: { id, rect in
                                newFigure = nil
                                addArea(rect, id: id)
                            },
                            onSelect: { id in textTools.areaSelectedOnScan(id) { selectedFigure = $0 } },
                            onDrawCancelled: drawingCancelled)
                    // A new page (or a new image) starts at the last chosen fit.
                    .id("\(page.id)#\(page.imageVersion)")
                    .padding(16)
            }
        }
        .overlay(alignment: .bottomLeading) {
            ScanPageToolbar(set: set, pageID: page.id,
                            actions: PageActions(rescan: { _ in onRescan() }, readAgain: { _ in onReadAgain() },
                                                 improveWithAI: { _ in onImproveWithAI() }))
        }
    }

    // MARK: Image tags and their areas

    /// A tag typed by hand with the cursor in it whose figure has no area: the next drag on the
    /// scan marks its area.
    private func drawingFigure(_ page: Page) -> String? {
        guard let id = selectedFigure, !page.figureList.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    /// Lisää kuva: a new tag at the cursor, and the scan waits for its area to be drawn
    /// (crosshair). Escape, or a click without a drag, takes the tag out again.
    private func addImage() {
        let id = Figure.newID(avoiding: set.usedFigureIDs.union(Markdown.tagIDs(in: draft)))
        if textTools.insertImageTag(id) { newFigure = id } else { NSSound.beep() }
    }

    /// Drawing an image's area was given up: a tag just added goes again; a tag typed by hand
    /// stays, without its area.
    private func drawingCancelled(_ id: String) {
        if id == newFigure { textTools.removeImageTag(id) }
        newFigure = nil
        selectedFigure = nil
    }

    private var addImageButton: some View {
        Button(action: addImage) {
            Label("Add Image", systemImage: "photo.badge.plus")
        }
        .labelStyle(.iconOnly)
        .help("Add an image at the cursor: then drag on the scan to mark its area (Escape cancels)")
    }

    // MARK: Check result and text

    private func bottomPanel(_ page: Page) -> some View {
        VStack(spacing: 0) {
            if let onFinish {
                AllCheckedBanner(onFinish: onFinish)
                    .padding([.horizontal, .top], 12)
            }
            pagePanel(page)
        }
    }

    private func pagePanel(_ page: Page) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Page \(number)").font(.headline)
                StatusLabel(page: page, isReading: set.reading.contains(page.id),
                            isImageMissing: set.isImageMissing(page.id))
                if let check = page.check, !check.issues.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(check.issues.enumerated()), id: \.offset) { index, issue in
                                if !issue.dismissed || showDismissed {
                                    issueRow(issue, index: index, page: page)
                                }
                            }
                            if check.activeIssues.isEmpty {
                                Text("No open warnings.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            if check.dismissedCount > 0 {
                                Button(showDismissed ? String(localized: "Hide dismissed warnings") : dismissedSummary(check.dismissedCount)) {
                                    showDismissed.toggle()
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }
                        }
                    }
                } else if page.check != nil {
                    Text("No text or ink touches the edges of the scan.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(width: 260, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if let aiText = page.aiText {
                    if !set.isCombined {
                    Picker("", selection: $textMode) {
                        Text("Your text").tag(TextMode.yours)
                        Text("Compare with AI").tag(TextMode.compare)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    }
                    if textMode == .compare && !set.isCombined {
                        compareView(page, aiText: aiText)
                    } else {
                        textEditor(page)
                    }
                } else {
                    textEditor(page)
                }
            }
            .padding(12)
        }
    }

    private func openGapFiller(_ page: Page) {
        let text = set.isCombined ? (set.documentSections[page.id] ?? page.text) : draft
        gapFilling = GapFillSession(text: text, ocrLines: page.ocrLines ?? [], imageURL: set.url(for: page))
    }

    /// A new image area drawn on the scan (its tag goes into the text that's edited).
    private func addArea(_ rect: CGRect, id: String? = nil) {
        editFigures(String(localized: "Add Image Area")) { set.addFigure(rect, id: id, page: pageID) }
    }

    private func issueRow(_ issue: PageCheck.Issue, index: Int, page: Page) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Label(issue.displayMessage, systemImage: issue.severity == .error ? "xmark.octagon" : "exclamationmark.triangle")
                .foregroundStyle(issue.dismissed ? Color.secondary : (issue.severity == .error ? Color.red : Color.orange))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if issue.dismissed {
                Button {
                    set.setIssueDismissed(false, page: page.id, issue: index)
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle")
                }
                .buttonStyle(.borderless)
                .help("Restore this warning")
            } else {
                Button {
                    set.setIssueDismissed(true, page: page.id, issue: index)
                } label: {
                    Image(systemName: "checkmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Dismiss: I've checked this and it's fine")
            }
        }
    }

    private func dismissedSummary(_ count: Int) -> String {
        count == 1 ? String(localized: "1 dismissed warning – Show") : String(localized: "\(count) dismissed warnings – Show")
    }

    @ViewBuilder
    private func textEditor(_ page: Page) -> some View {
        if set.isCombined {
            combinedText(page)
        } else {
            editableText(page)
        }
    }

    /// After combining: this page's section of the document text, read-only; it's edited in the
    /// document text.
    @ViewBuilder
    private func combinedText(_ page: Page) -> some View {
        let text = set.documentSections[page.id] ?? page.text
        HStack(spacing: 8) {
            Text("Text").font(.headline)
            Text("The text is now edited in the document text. This is this page's part of it.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            let gaps = Gaps.count(in: text)
            if gaps > 0 {
                Button("Fill Gaps (\(gaps))") { openGapFiller(page) }
                    .controlSize(.small)
                    .help("Fill in the words marked [?] in this page's part of the document text, with the matching part of the scan shown")
            }
            Button("Edit in Document", action: onOpenInDocument)
                .controlSize(.small)
                .help("Open the document text at this page")
            PreviewToggle(preview: $showPreview)
                .controlSize(.small)
        }
        ZStack {
            MarkdownEditor(text: .constant(text), language: set.textLanguage, tools: textTools,
                           figuresWithArea: Set(page.figureList.map(\.id)),
                           onCursorFigure: { id in if !showPreview { selectedFigure = id } },
                           isActive: !showPreview, isEditable: false)
                .opacity(showPreview ? 0 : 1)
                .allowsHitTesting(!showPreview)
            if showPreview {
                MarkdownPreview(text: text, images: previewImages, selectedFigure: selectedFigure,
                                onSelectFigure: { selectedFigure = $0 })
            }
        }
        .onChange(of: showPreview) { selectedFigure = nil }
        .border(Color(nsColor: .separatorColor))
        .task(id: FigureThumbnails.sources(for: page, imageURL: set.url(for: page))) {
            let sources = FigureThumbnails.sources(for: page, imageURL: set.url(for: page))
            previewImages = await FigureThumbnails.make(sources, maxSide: 900)
                .compactMapValues { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        }
    }

    @ViewBuilder
    private func editableText(_ page: Page) -> some View {
        HStack {
            Text("Text").font(.headline)
            if page.editedText != nil {
                Text("edited by you").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Save Text") {
                set.setEditedText(page.editedText(forDraft: draft), for: page.id)
            }
            .controlSize(.small)
            .disabled(draft == page.text)
        }
        HStack(spacing: 6) {
            if page.editedText != nil {
                Button("Use Recognized Text") {
                    set.setEditedText(nil, for: page.id)
                    draft = page.recognizedText
                }
            }
            let gaps = Gaps.count(in: draft)
            if gaps > 0 {
                Button("Fill Gaps (\(gaps))") { openGapFiller(page) }
                    .help("Fill in the words marked [?], with the matching part of the scan shown")
            }
            Spacer()
            if !showPreview {
                addImageButton
                TextToolButtons(tools: textTools)
                    .labelStyle(.iconOnly)
            }
            PreviewToggle(preview: $showPreview)
        }
        .controlSize(.small)
        // The same editor as the document text: find and replace, spell checking in the set's language.
        ZStack {
        MarkdownEditor(text: $draft, language: set.textLanguage, tools: textTools,
                       figuresWithArea: Set(page.figureList.map(\.id)),
                       onCursorFigure: { id in if !showPreview { selectedFigure = id } },
                       isActive: !showPreview)
            // Kept (hidden) under the preview, so its cursor and scroll stay where they were.
            .opacity(showPreview ? 0 : 1)
            .allowsHitTesting(!showPreview)
            if showPreview {
                MarkdownPreview(text: draft, images: previewImages, selectedFigure: selectedFigure,
                                onSelectFigure: { selectedFigure = $0 })
            }
        }
        // The same rules as the document view (`FigureSelection`): switching clears it.
        .onChange(of: showPreview) { selectedFigure = nil }
        .onAppear {
            textTools.onEscape = {
                guard let page = set.page(pageID), let id = drawingFigure(page) else { return false }
                drawingCancelled(id)
                return true
            }
        }
            .border(Color(nsColor: .separatorColor))
            .task(id: FigureThumbnails.sources(for: page, imageURL: set.url(for: page))) {
                let sources = FigureThumbnails.sources(for: page, imageURL: set.url(for: page))
                previewImages = await FigureThumbnails.make(sources, maxSide: 900)
                    .compactMapValues { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            }
    }

    /// Current text and Claude's text side by side, read-only. The user decides which to keep.
    @ViewBuilder
    private func compareView(_ page: Page, aiText: String) -> some View {
        HStack {
            Spacer()
            Button("Use AI Text") {
                set.setEditedText(aiText, for: page.id)
                draft = aiText
                textMode = .yours
            }
            .controlSize(.small)
            .disabled(page.text == aiText)
            .help("Replace this page's text with Claude's transcription. You can still edit it afterwards.")
            let gaps = Gaps.count(in: aiText)
            if gaps > 0 {
                Button("Fill Gaps (\(gaps))") {
                    set.setEditedText(aiText, for: page.id)
                    draft = aiText
                    textMode = .yours
                    gapFilling = GapFillSession(text: aiText, ocrLines: page.ocrLines ?? [], imageURL: set.url(for: page))
                }
                .controlSize(.small)
                .help("Use the AI text, then fill in the words it marked [?]")
            }
        }
        HStack(alignment: .top, spacing: 8) {
            readOnlyText(title: page.editedText != nil ? String(localized: "Your text") : String(localized: "Recognized text"), text: page.text)
            readOnlyText(title: String(localized: "AI text"), text: aiText)
        }
    }

    private func readOnlyText(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(text.isEmpty ? " " : text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(6)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
        }
        .frame(maxWidth: .infinity)
    }
}

/// In the page view, once every page is checked and the set isn't combined: a quiet note with
/// the way on to Viimeistely.
struct AllCheckedBanner: View {
    let onFinish: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
            Text("All pages are checked.").font(.callout)
            Spacer()
            Button("Go to Finishing", action: onFinish)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// The page image, zoomable: drag to move, scroll or pinch to zoom, double-click to zoom in
/// or back out. Never takes keyboard focus from the text.
struct PagePreview: View {
    let url: URL
    let version: Int
    let marks: PageMarks
    let figures: [Figure]
    let onChange: (String, Quad) -> Void
    let onSnap: (String) -> Void
    let onRemove: (String) -> Void
    let selectedFigure: String?
    let drawing: String?
    let onDrawn: (String, CGRect) -> Void
    let onSelect: (String?) -> Void
    /// Drawing `drawing`'s area was given up.
    var onDrawCancelled: (String) -> Void = { _ in }
    /// Where to scroll to, following the text.
    var follow: ZoomableImageView.Follow? = nil
    @State private var image: CGImage?
    @State private var command = ZoomableImageView.Command(kind: .none, token: 0)
    @AppStorage("pageViewFit") private var fit = ZoomableImageView.FitMode.page

    var body: some View {
        Group {
            if let image {
                ZoomableImageView(image: image, focus: nil, focusToken: 0, command: command,
                                  marks: marks, doubleClickZoom: 2.5, preferredFit: $fit,
                                  figures: figures,
                                  onFigureChanged: onChange, onFigureSnap: onSnap,
                                  onFigureRemoved: onRemove,
                                  selectedFigure: selectedFigure, drawFigure: drawing, onFigureDrawn: onDrawn,
                                  onDrawCancelled: onDrawCancelled,
                                  onFigureSelected: onSelect, follow: follow)
                    .overlay(alignment: .topTrailing) {
                        ZoomFitButtons(command: $command)
                    }

            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .help("Drag to move the page. Scroll or pinch to zoom. Double-click to zoom in or back out. Click an image's area to select it and adjust its corners.")
        .task(id: "\(url.path)#\(version)") {
            let url = url, version = version
            image = await Task.detached {
                ThumbnailCache.shared.image(for: url, version: version, maxPixel: 2000)?
                    .cgImage(forProposedRect: nil, context: nil, hints: nil)
            }.value
        }
    }
}

/// What can be done to the page shown on a scan pane.
struct PageActions {
    var rescan: (UUID) -> Void = { _ in }
    var readAgain: (UUID) -> Void = { _ in }
    var improveWithAI: (UUID) -> Void = { _ in }
}

/// Skannaa uudelleen, Lue uudelleen and Paranna tekoälyllä for the page on the scan pane, as a
/// small bar over the scan (in the page view and in the document view alike).
struct ScanPageToolbar: View {
    @ObservedObject var set: DocumentSet
    let pageID: UUID
    let actions: PageActions

    var body: some View {
        let reading = set.reading.contains(pageID), missing = set.isImageMissing(pageID)
        let improving = set.improving.contains(pageID)
        HStack(spacing: 2) {
            Button { actions.rescan(pageID) } label: {
                Label("Rescan", systemImage: "scanner")
            }
            .help("Scan this page again")
            Button { actions.readAgain(pageID) } label: {
                Label("Read Again", systemImage: "text.viewfinder")
            }
            .disabled(reading || missing)
            .help("Read this page's text from its scan again")
            Button { actions.improveWithAI(pageID) } label: {
                if improving {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("Improving…")
                    }
                } else {
                    Label("Improve with AI", systemImage: "sparkles")
                }
            }
            .disabled(improving || reading || missing)
            .help("Send this page image to Claude to read the text, for example handwriting")
        }
        .buttonStyle(.borderless)
        .labelStyle(.titleAndIcon)
        .controlSize(.small)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(8)
        .onHover { inside in (inside ? NSCursor.arrow : NSCursor.openHand).set() }
    }
}
