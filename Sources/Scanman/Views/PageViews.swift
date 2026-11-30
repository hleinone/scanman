import SwiftUI
import AppKit

struct PageRow: View {
    let number: Int
    let page: Page
    let imageURL: URL
    let isReading: Bool
    var isImageMissing = false

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.title3.monospacedDigit())
                .foregroundStyle(.secondary)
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
    }

    private var snippet: String {
        let text = Markdown.plainSnippet(page.finalText)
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
    /// Set by the set view to open the gap filler for this page (from Join Lines…).
    var gapFillRequested = false
    var onGapFillRequestHandled: () -> Void = {}

    @State private var draft = ""
    @State private var textMode: TextMode = .yours
    @State private var showDismissed = false
    @State private var gapFilling: GapFillSession?
    @StateObject private var textTools = DocumentEditorTools()
    /// The area whose image tag has the text cursor: selected and editable on the scan.
    @State private var cursorFigure: String?
    /// The image tag Add Image put in the text, waiting for its area to be drawn.
    @State private var addingImage: String?
    /// A typed tag without an area whose drawing was cancelled with Esc (until the cursor moves).
    @State private var drawDismissed: String?
    @State private var dismissedThumbnails: [String: NSImage] = [:]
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
                draft = page.finalText
                if gapFillRequested {
                    onGapFillRequestHandled()
                    DispatchQueue.main.async { if let page = self.set.page(pageID) { openGapFiller(page) } }
                }
            }
            .onChange(of: page.finalText) { oldValue, newValue in
                draft = Page.draft(draft, afterFinalTextChangedFrom: oldValue, to: newValue)
            }
            // Keep typed text when the page is left without pressing Save Text: another page is
            // selected (also after a new scan or import), another set is opened, or the window closes.
            .onDisappear(perform: saveDraft)
            .sheet(item: $gapFilling) { session in
                GapFillerSheet(session: session) { filled in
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

    /// Changes the page's image areas (and the placeholders in its text) as one undoable step.
    /// Typed text is saved first, so the placeholder change doesn't fight unsaved edits.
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
    private func saveDraft() {
        guard let page = self.set.page(pageID), draft != page.finalText,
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
                            onAdd: { rect in editFigures(String(localized: "Add Image Area")) { set.addFigure(rect, page: pageID) } },
                            onChange: { id, quad in
                                editFigures(String(localized: "Change Image Area")) { set.updateFigure(id, quad: quad, page: pageID) }
                            },
                            onSnap: { id in
                                editFigures(String(localized: "Fit Corners")) {
                                    if !set.fitFigureCorners(id, page: pageID) { NSSound.beep() }
                                }
                            },
                            onRemove: { id in editFigures(String(localized: "Remove Image Area")) { set.removeFigure(id, page: pageID) } },
                            active: cursorFigure,
                            drawing: drawingFigure(page),
                            onDrawn: { id, rect in
                                editFigures(String(localized: "Add Image Area")) { set.addFigure(rect, id: id, page: pageID) }
                                addingImage = nil
                            },
                            onSelect: { id in if let id { textTools.revealFigure(id) } })
                    // A new page (or a new image) starts at the last chosen fit.
                    .id("\(page.id)#\(page.imageVersion)")
                    .padding(16)
            }
        }
    }

    // MARK: Image tags and their areas

    /// The image tag whose area the next drag on the scan draws: the one Add Image just put in
    /// the text, or a tag with the cursor in it whose figure has no area.
    private func drawingFigure(_ page: Page) -> String? {
        if let id = addingImage { return DocumentSet.lines(draft, referTo: id) ? id : nil }
        guard let id = cursorFigure, id != drawDismissed, !page.figureList.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    /// Puts a new image tag at the cursor and waits for its area to be drawn on the scan; again
    /// (or Esc) takes the tag back out.
    private func addImage() {
        if addingImage != nil { cancelAddingImage(); return }
        var used = set.figureIDs
        for line in draft.components(separatedBy: "\n") {
            if let id = Markdown.figureID(inLine: line) { used.insert(id) }
        }
        let id = Figure.newID(avoiding: used)
        textTools.insertImageTag(id: id, description: String(localized: "Image"))
        addingImage = id
    }

    /// Add Image: a button that adds a tag and waits for its area, or, when detected images
    /// were removed from this page, a menu that can also bring them back.
    @ViewBuilder
    private func addImageControl(_ page: Page) -> some View {
        let dismissed = (page.dismissedFigures ?? []).sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
        if dismissed.isEmpty || addingImage != nil {
            Toggle(isOn: Binding(get: { addingImage != nil }, set: { _ in addImage() })) {
                Label("Add Image", systemImage: "photo.badge.plus")
            }
            .toggleStyle(.button)
            .labelStyle(.iconOnly)
            .help("Add an image tag at the cursor, then drag on the scan to mark the image")
        } else {
            Menu {
                ForEach(Array(dismissed.enumerated()), id: \.element.id) { number, figure in
                    Button {
                        editFigures(String(localized: "Restore Detected Image")) {
                            set.restoreDetectedFigure(figure.id, page: pageID)
                        }
                    } label: {
                        Label {
                            Text(dismissed.count == 1 ? String(localized: "Restore Detected Image")
                                                      : String(localized: "Restore Detected Image \(number + 1)"))
                        } icon: {
                            if let thumbnail = dismissedThumbnails[figure.id] { Image(nsImage: thumbnail) }
                        }
                    }
                }
                Divider()
                Button("Draw New Image") { addImage() }
            } label: {
                Label("Add Image", systemImage: "photo.badge.plus")
            }
            .menuIndicator(.visible)
            .fixedSize()
            .labelStyle(.iconOnly)
            .help("Add an image, or bring back one found on the scan that was removed")
            .task(id: dismissed.map(\.id)) {
                let sources = dismissed.map {
                    FigureThumbnails.Source(id: $0.id, imageURL: set.url(for: page), imageVersion: page.imageVersion, quad: $0.quad)
                }
                dismissedThumbnails = await FigureThumbnails.make(sources, maxSide: 32)
            }
        }
    }

    private func cancelAddingImage() {
        if let id = addingImage { textTools.removeImageTag(id: id) }
        addingImage = nil
    }

    /// Esc in the text: stops drawing an image's area.
    private func escapeInText() -> Bool {
        if addingImage != nil { cancelAddingImage(); return true }
        if let page, let id = drawingFigure(page) { drawDismissed = id; return true }
        return false
    }

    // MARK: Check result and text

    private func bottomPanel(_ page: Page) -> some View {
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
                // One button per row, full width, so long labels (e.g. in Finnish) aren't cut.
                VStack(alignment: .leading, spacing: 6) {
                    Button(action: onRescan) {
                        Label("Rescan", systemImage: "scanner")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(action: onReadAgain) {
                        Label("Read Again", systemImage: "text.viewfinder")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(set.reading.contains(page.id) || set.isImageMissing(page.id))
                    Button(action: onImproveWithAI) {
                        Group {
                            if set.improving.contains(page.id) {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Improving…")
                                }
                            } else {
                                Label("Improve with AI", systemImage: "sparkles")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(set.improving.contains(page.id) || set.reading.contains(page.id) || set.isImageMissing(page.id))
                    .help("Send this page image to Claude to read the text, for example handwriting")
                }
            }
            .padding(12)
            .frame(width: 260, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if let aiText = page.aiText {
                    Picker("", selection: $textMode) {
                        Text("Your text").tag(TextMode.yours)
                        Text("Compare with AI").tag(TextMode.compare)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    if textMode == .compare {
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
        gapFilling = GapFillSession(text: draft, ocrLines: page.ocrLines ?? [], imageURL: set.url(for: page))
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
            .disabled(draft == page.finalText)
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
                if addingImage == nil, drawingFigure(page) != nil {
                    // The cursor is in a tag (typed by hand) whose picture isn't marked yet.
                    Text("Image has no area")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Drag on the scan to mark the image for this tag")
                }
                addImageControl(page)
                TextToolButtons(tools: textTools)
                    .labelStyle(.iconOnly)
            }
            PreviewToggle(preview: $showPreview)
        }
        .controlSize(.small)
        // The same editor as the document text: find and replace, spell checking in the set's language.
        ZStack {
        DocumentEditor(text: $draft, language: set.textLanguage, tools: textTools,
                       onCursorFigure: { id in
                           cursorFigure = id
                           if id != drawDismissed { drawDismissed = nil }
                       },
                       onEscape: escapeInText)
            // Kept (hidden) under the preview, so its cursor and scroll stay where they were.
            .opacity(showPreview ? 0 : 1)
            .allowsHitTesting(!showPreview)
            if showPreview {
                MarkdownPreview(text: draft, images: previewImages)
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
            .disabled(page.finalText == aiText)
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
            readOnlyText(title: page.editedText != nil ? String(localized: "Your text") : String(localized: "Recognized text"), text: page.finalText)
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

/// Shows the page image fitted to the space and hands the overlay the image's displayed size.
/// The page image, zoomable: drag to move, scroll or pinch to zoom, double-click to zoom in
/// or back out. Never takes keyboard focus from the text.
private struct PagePreview: View {
    let url: URL
    let version: Int
    let marks: PageMarks
    let figures: [Figure]
    let onAdd: (CGRect) -> Void
    let onChange: (String, Quad) -> Void
    let onSnap: (String) -> Void
    let onRemove: (String) -> Void
    let active: String?
    let drawing: String?
    let onDrawn: (String, CGRect) -> Void
    let onSelect: (String?) -> Void
    @State private var image: CGImage?
    @AppStorage("editingImageAreas") private var editingFigures = false
    @State private var command = ZoomableImageView.Command(kind: .none, token: 0)
    @AppStorage("pageViewFit") private var fit = ZoomableImageView.FitMode.page

    var body: some View {
        Group {
            if let image {
                ZoomableImageView(image: image, focus: nil, focusToken: 0, command: command,
                                  marks: marks, doubleClickZoom: 2.5, preferredFit: $fit,
                                  figures: figures, editingFigures: editingFigures,
                                  onFigureAdded: onAdd, onFigureChanged: onChange, onFigureSnap: onSnap,
                                  onFigureRemoved: onRemove,
                                  activeFigure: active, drawFigure: drawing, onFigureDrawn: onDrawn,
                                  onFigureSelected: onSelect)
                    .overlay(alignment: .topTrailing) {
                        ZoomFitButtons(command: $command, editingFigures: $editingFigures)
                    }
                    .overlay(alignment: .top) {
                        if drawing != nil {
                            Label("Drag on the scan to mark the image", systemImage: "crop")
                                .font(.callout)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(.regularMaterial, in: Capsule())
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .help("Drag to move the page. Scroll or pinch to zoom. Double-click to zoom in or back out.")
        .task(id: "\(url.path)#\(version)") {
            let url = url, version = version
            image = await Task.detached {
                ThumbnailCache.shared.image(for: url, version: version, maxPixel: 2000)?
                    .cgImage(forProposedRect: nil, context: nil, hints: nil)
            }.value
        }
    }
}
