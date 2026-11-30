import SwiftUI
import AppKit

/// The set's text as one document, with lines joined over all pages. Shown when the
/// "Document text" row above the page list is selected.
struct DocumentTextView: View {
    @ObservedObject var set: DocumentSet
    let onJoin: () -> Void

    @State private var draft = ""
    @StateObject private var tools = DocumentEditorTools()
    @State private var thumbnails: [String: NSImage] = [:]
    @State private var previewImages: [String: CGImage] = [:]
    @AppStorage("markdownPreview") private var showPreview = false

    /// Every page's image areas, for the placeholders' thumbnails.
    private var thumbnailSources: [FigureThumbnails.Source] {
        self.set.pages.filter { !self.set.isImageMissing($0.id) }
            .flatMap { FigureThumbnails.sources(for: $0, imageURL: self.set.url(for: $0)) }
    }

    var body: some View {
        Group {
            if let document = set.document {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Document Text").font(.headline)
                        if document.edited {
                            Text("edited by you").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Join Again…", action: onJoin)
                            .controlSize(.small)
                        Button("Save Text", action: save)
                            .controlSize(.small)
                            .disabled(draft == document.text)
                    }
                    if set.documentIsStale {
                        staleBanner
                    }
                    toolRow
                    ZStack {
                        DocumentEditor(text: $draft, language: set.textLanguage, tools: tools, thumbnails: thumbnails)
                            .opacity(showPreview ? 0 : 1)
                            .allowsHitTesting(!showPreview)
                        if showPreview {
                            MarkdownPreview(text: draft, images: previewImages)
                        }
                    }
                    .task(id: thumbnailSources) {
                        thumbnails = await FigureThumbnails.make(thumbnailSources)
                        previewImages = await FigureThumbnails.make(thumbnailSources, maxSide: 900)
                            .compactMapValues { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
                    }
                        .border(Color(nsColor: .separatorColor))
                    Text("Grey “— Page —” lines mark where each scanned page starts. They're used for the page marks in the text-only PDF.")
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
            } else {
                ContentUnavailableView {
                    Label("Lines not joined yet", systemImage: "doc.text")
                } description: {
                    Text("Once all pages are scanned and the missing parts filled in, join the lines of the whole document into paragraphs. Hyphenated words and paragraphs that continue on the next page are joined too.")
                } actions: {
                    Button("Join Lines…", action: onJoin)
                        .disabled(set.pages.isEmpty)
                }
            }
        }
    }

    /// Find & Replace and spell checking, for tidying up before export.
    private var toolRow: some View {
        HStack(spacing: 8) {
            if !showPreview { TextToolButtons(tools: tools) }
            Spacer()
            PreviewToggle(preview: $showPreview)
        }
        .controlSize(.small)
    }

    static func unknownSummary(_ count: Int) -> String { TextToolButtons.unknownSummary(count) }

    private var staleBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Pages have changed since lines were joined. Join again?")
                    .font(.callout.weight(.semibold))
                Text("Joining again makes the document text anew from the pages. Edits made here will be lost.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Join Again…", action: onJoin)
        }
        .padding(8)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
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
    /// Thumbnails of image areas, by figure id, drawn next to their placeholder lines.
    var thumbnails: [String: NSImage] = [:]
    /// Suggested areas shown where their placeholder would go (page text only).
    var ghosts: [EditorTextView.Ghost] = []
    var onKeepSuggestion: (String) -> Void = { _ in }
    /// The figure whose placeholder line the cursor is on (nil when it's on another line).
    var onCursorFigure: (String?) -> Void = { _ in }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: DocumentEditor
        var restyling = false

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

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            if DocumentEditor.touches(range, DocumentEditor.protectedRanges(in: textView.string as NSString)) {
                NSSound.beep()
                return false
            }
            return true
        }

        private var lastCursorFigure: String??

        /// No spelling marks on image placeholder lines: their targets aren't words.
        func textView(_ textView: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int {
            let string = textView.string as NSString
            guard value != 0, range.location < string.length else { return value }
            let line = string.lineRange(for: NSRange(location: range.location, length: 0))
            return Markdown.isImageLine(string.substring(with: line).trimmingCharacters(in: .newlines)) ? 0 : value
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? EditorTextView else { return }
            let figure = view.figureAtCursor
            if lastCursorFigure != .some(figure) {
                lastCursorFigure = .some(figure)
                parent.onCursorFigure(figure)
            }
        }

        func restyle(_ view: NSTextView) {
            guard !restyling, let storage = view.textStorage else { return }
            restyling = true
            defer { restyling = false }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes(DocumentEditor.bodyAttributes, range: full)
            // Light Markdown styling: headings bold and larger, image lines dimmed. Only
            // attributes change, so find, spell checking and markers work as on plain text.
            let string = storage.string as NSString
            for line in DocumentEditor.lineRanges(in: string) {
                let text = string.substring(with: line)
                if let level = Markdown.headingLevel(text) {
                    storage.addAttribute(.font, value: DocumentEditor.headingFont(level: level), range: line)
                } else if Markdown.isTableLine(text) {
                    // A table's columns line up in a monospaced font.
                    let size = (DocumentEditor.bodyAttributes[.font] as? NSFont)?.pointSize ?? 13
                    storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size * 0.92, weight: .regular), range: line)
                } else if Markdown.isImageLine(text) {
                    storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line)
                    // Room for the thumbnail the view draws in front of the line.
                    if Markdown.figureID(inLine: text) != nil {
                        let style = NSMutableParagraphStyle()
                        style.minimumLineHeight = EditorTextView.placeholderLineHeight
                        style.maximumLineHeight = EditorTextView.placeholderLineHeight
                        style.firstLineHeadIndent = EditorTextView.placeholderIndent
                        style.headIndent = EditorTextView.placeholderIndent
                        storage.addAttribute(.paragraphStyle, value: style,
                                             range: string.paragraphRange(for: NSRange(location: line.location, length: 0)))
                        // Centre the text on the thumbnail.
                        let font = DocumentEditor.bodyAttributes[.font] as? NSFont
                        let textHeight = font.map { $0.ascender - $0.descender } ?? 17
                        storage.addAttribute(.baselineOffset, value: (EditorTextView.placeholderLineHeight - textHeight) / 2, range: line)
                    }
                }
            }
            // Room for suggested areas' ghost lines, after the line before where each would go
            // (TextKit ignores space before a text's first paragraph, so line 0 uses the inset).
            if let editor = view as? EditorTextView {
                let roomAtTop = CGFloat(editor.ghosts.filter { $0.beforeLine == 0 }.count)
                    * (EditorTextView.ghostHeight + EditorTextView.ghostGap)
                let inset = NSSize(width: 6, height: 6 + roomAtTop)
                if editor.textContainerInset != inset { editor.textContainerInset = inset }
            }
            if let editor = view as? EditorTextView, !editor.ghosts.isEmpty {
                let lines = DocumentEditor.lineRanges(in: string)
                var counts: [Int: Int] = [:]
                for ghost in editor.ghosts { counts[ghost.beforeLine, default: 0] += 1 }
                let step = EditorTextView.ghostHeight + EditorTextView.ghostGap
                for (before, count) in counts {
                    let room = CGFloat(count) * step + EditorTextView.ghostGap
                    if before == 0 {
                        continue // in the top inset
                    } else if let previous = lines[safe: min(before, lines.count) - 1] {
                        let range = string.paragraphRange(for: NSRange(location: previous.location, length: 0))
                        let style = ((storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?
                            .mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                        style.paragraphSpacing = room
                        storage.addAttribute(.paragraphStyle, value: style, range: range)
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

    static let bodyAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.preferredFont(forTextStyle: .body),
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
        let body = NSFont.preferredFont(forTextStyle: .body)
        let size = body.pointSize * (level == 1 ? 1.35 : level == 2 ? 1.2 : 1.08)
        return NSFont.boldSystemFont(ofSize: size)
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
        return scroll
    }

    /// A scrolling plain-text view on TextKit 1 with contiguous layout. With TextKit 2 (the
    /// default), the find bar doesn't paint its yellow match highlights, and long text could
    /// be left partly undrawn after the find bar scrolled to a match.
    static func textKit1ScrollView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let view = EditorTextView(usingTextLayoutManager: false)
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
        guard let view = scroll.documentView as? NSTextView else { return }
        var needsRestyle = false
        if Self.stored(view.string) != text {
            view.string = Self.display(text)
            needsRestyle = true
            tools.textChanged()
        }
        if let editor = view as? EditorTextView {
            if editor.thumbnails != thumbnails { editor.thumbnails = thumbnails }
            if editor.ghosts != ghosts { editor.ghosts = ghosts; needsRestyle = true }
            editor.onKeepGhost = onKeepSuggestion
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

    /// Scrolls the text to figure `id`'s placeholder line and selects it.
    func revealFigure(_ id: String) {
        (view as? EditorTextView)?.reveal(figure: id)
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
        view.showFindIndicator(for: range)
    }

    private func count() {
        guard let view else { return }
        unknownCount = unknownRanges(in: view).count
    }

    private func unknownRanges(in view: NSTextView) -> [NSRange] {
        let string = view.string
        let markers = DocumentEditor.uncheckedLineRanges(in: string as NSString)
        let tag = view.spellCheckerDocumentTag
        let language = spellLanguage
        return UnknownWords.ranges(length: (string as NSString).length, excluding: markers) { location in
            NSSpellChecker.shared.checkSpelling(of: string, startingAt: location, language: language,
                                                wrap: false, inSpellDocumentWithTag: tag, wordCount: nil)
        }
    }
}
