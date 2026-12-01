import SwiftUI
import AppKit

/// A text editor's draft of a text that's also kept elsewhere (a page's text, the document
/// text). Pure, unit tested.
enum Draft {
    /// The draft after the kept text changed underneath it (OCR or a rescan finished, a page's
    /// section of the document replaced): an untouched draft follows the new text; one the
    /// user has typed in is kept.
    static func updated(_ draft: String, keptTextChangedFrom oldText: String, to newText: String) -> String {
        draft == oldText ? newText : draft
    }
}

/// Lisää kuva: a new image tag at the cursor, whose area is then drawn on the scan.
struct AddImageButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Add Image", systemImage: "photo.badge.plus")
        }
        .labelStyle(.iconOnly)
        .help("Add an image at the cursor: then drag on the scan to mark its area (Escape cancels)")
    }
}

/// Find & Replace, Next Unknown Word and the unknown-word count, for a `MarkdownEditor`.
/// Shared by the document text and the page text.
struct TextToolButtons: View {
    @ObservedObject var tools: EditorTools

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
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    /// The set's text language (a Vision code such as "fi-FI"), for spell checking.
    let language: String
    let tools: EditorTools
    /// Figure ids that have an area. An image tag whose id isn't among them (typed or pasted
    /// by hand) is red; nil when not known (all tags are then shown alike).
    var figuresWithArea: Set<String>? = nil
    /// The figure whose image tag line the cursor is on (nil when it's on another line).
    var onCursorFigure: (String?) -> Void = { _ in }
    /// The source page (1-based) the cursor is on, from the page marker lines (document text).
    var onCursorPage: (Int) -> Void = { _ in }
    /// The text scrolled: the Markdown now at the top, what the scan follows at the reading
    /// line, and whether the user scrolled (rather than the program). Only while `isActive`.
    var onScroll: ((TextPlaces.SourcePoint, ScrollSync.FollowPoint, Bool) -> Void)? = nil
    /// False while the editor is hidden (under the preview).
    var isActive = true
    /// The user clicked text that isn't an image tag: what the scan follows at the clicked line.
    var onTextClicked: ((ScrollSync.FollowPoint) -> Void)? = nil
    /// False to show the text read-only (a page's text after combining).
    var isEditable = true

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: MarkdownEditor
        var restyling = false
        var scrollObserver: NSObjectProtocol?
        /// The stored text last sent to `parent.text` or set from it: a text the binding
        /// brings back unchanged needn't be compared with (or converted from) the view's.
        var lastText: String?
        /// The characters changed since the text was last styled: the range they're now in
        /// and the change in length, for one edit; nil when unknown (several edits), so all
        /// of the text is styled again.
        private var pendingEdit: (range: NSRange, delta: Int)?
        private var pendingEdits = 0

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        /// The text was set from outside (opening, or combined again): setting it leaves the
        /// cursor at its end, which would show the last page. Put the cursor back (at the start
        /// when opening) and the scroll position too, and once laid out, the scan shows the text
        /// at the reading line: the visible text wins over the cursor.
        var loaded = false
        func textReplaced(_ view: NSTextView, scroll: NSScrollView, selection: NSRange, origin: CGPoint) {
            follow.invalidate()
            let first = !loaded
            loaded = true
            DispatchQueue.main.async { [weak self, weak view, weak scroll] in
                guard let self, let view, let scroll = scroll as? SyncScrollView else { return }
                view.setSelectedRange(MarkdownEditor.cursorAfterReplacingText(selection: selection,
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
                self.parent.tools.textShown()
            }
        }

        func scrolled(_ scroll: SyncScrollView, force: Bool = false) {
            guard parent.isActive, let onScroll = parent.onScroll, let view = scroll.documentView as? NSTextView else { return }
            let point = followPoint(atLine: view.readingLine, in: view, atTop: view.isScrolledToTop)
            onScroll(TextPlaces.point(at: view.topVisibleCharacter, in: view.string as NSString), point,
                     force || scroll.isUserScrolling)
        }

        /// What the scan follows at `line` of the visible text: the reading line, or a clicked one.
        func followPoint(atLine line: Double, in view: NSTextView, atTop: Bool = false) -> ScrollSync.FollowPoint {
            textView = view
            return view.followPoint(atLine: line, layout: follow, source: view.string as NSString, atTop: atTop)
        }

        /// The text's blocks (`ScrollSync.blocks`) and their tops, found anew when the text
        /// changes (typed, `textDidChange`, or set from outside, `textReplaced`).
        private(set) lazy var follow = FollowLayout { [weak self] in
            guard let string = self?.textView?.string as NSString? else { return [] }
            return ScrollSync.followBlocks(ScrollSync.blocks(in: string), source: string, shown: string) { index in
                Markdown.figureID(inLine: string.substring(with: string.lineRange(for: NSRange(location: index, length: 0)))
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        private weak var textView: NSTextView?

        init(_ parent: MarkdownEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            follow.invalidate()
            guard let view = notification.object as? NSTextView else { return }
            let stored = MarkdownEditor.stored(view.string)
            lastText = stored
            parent.text = stored
            if pendingEdits == 1, let edit = pendingEdit {
                restyle(view, edited: edit.range, delta: edit.delta)
            } else {
                restyle(view)
            }
            parent.tools.textChanged()
        }

        /// Notes where the characters changed (not when only styles did), for `textDidChange`.
        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters), !restyling else { return }
            pendingEdits += 1
            pendingEdit = (editedRange, delta)
        }

        /// Every edit, typing included: refused if
        /// it touches a page marker line. Replace All is the exception: it replaces everywhere
        /// else and leaves the markers as they are.
        func textView(_ textView: NSTextView, shouldChangeTextInRanges affectedRanges: [NSValue],
                      replacementStrings: [String]?) -> Bool {
            let markers = MarkdownEditor.protectedRanges(in: textView.string as NSString)
            let ranges = affectedRanges.map(\.rangeValue)
            let allowed = MarkdownEditor.allowedReplacements(ranges, replacementStrings, markers: markers)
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

        private var lastCursorFigure: String??

        var styledFigures: Set<String>?
        private var lastCursorPage: Int?

        /// Code, links and web addresses, worked out when the text was last styled.
        var unchecked: [NSRange] = []

        /// No spelling marks on image tag lines (their targets aren't words), in code
        /// or on links and web addresses.
        func textView(_ textView: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int {
            let string = textView.string as NSString
            guard value != 0, range.location < string.length else { return value }
            if unchecked.contains(where: { NSIntersectionRange($0, range).length > 0 }) { return 0 }
            let line = string.lineRange(for: NSRange(location: range.location, length: 0))
            return Markdown.isImageLine(string.substring(with: line).trimmingCharacters(in: .newlines)) ? 0 : value
        }

        /// Whether the current event is a click in `view` (with `dragging`, a drag too).
        static func isClick(in view: NSView, dragging: Bool = true) -> Bool {
            let types: [NSEvent.EventType] = dragging ? [.leftMouseDown, .leftMouseUp, .leftMouseDragged] : [.leftMouseDown, .leftMouseUp]
            guard let event = NSApp.currentEvent, types.contains(event.type), event.window === view.window else { return false }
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
            for marker in MarkdownEditor.markerLineRanges(in: string) where marker.location <= cursor {
                page = DocumentText.page(ofMarkerLine: string.substring(with: marker)) ?? page
            }
            if lastCursorPage != page {
                lastCursorPage = page
                parent.onCursorPage(page)
            }
            // A click in the text (not a tag): the scan goes to the clicked line's place, as
            // scrolling it to the reading line would.
            if figure == nil, parent.isActive, let onTextClicked = parent.onTextClicked, Self.isClick(in: view, dragging: false) {
                onTextClicked(followPoint(atLine: view.visibleFraction(ofCharacter: cursor), in: view))
            }
        }

        /// Styles all of the text.
        func restyle(_ view: NSTextView) {
            guard let storage = view.textStorage else { return }
            restyle(view, lines: NSRange(location: 0, length: storage.length))
            pendingEdit = nil
            pendingEdits = 0
        }

        /// Styles the lines of one edit (`edited`, the range its characters are now in, and the
        /// change in length): only those lines, unless the edit may change how others look (a
        /// code fence anywhere in the text, or an indented line by the edit), then all of it.
        func restyle(_ view: NSTextView, edited: NSRange, delta: Int) {
            pendingEdit = nil
            pendingEdits = 0
            guard let storage = view.textStorage else { return }
            let string = storage.string as NSString
            guard let lines = MarkdownEditor.restyleRange(forEdit: edited, in: string) else { return restyle(view) }
            // Code and link ranges outside the restyled lines stay, moved by the edit.
            let oldEnd = NSMaxRange(lines) - delta
            unchecked = unchecked.compactMap { range in
                if NSMaxRange(range) <= lines.location { return range }
                if range.location >= oldEnd { return NSRange(location: range.location + delta, length: range.length) }
                return nil
            }
            restyle(view, lines: lines, keeping: true)
        }

        /// Styles the whole lines in `range`: body text, code and links dimmed, headings bold,
        /// image tag lines dimmed (red without an area), page markers as labels.
        /// The lines last styled (for tests).
        private(set) var lastRestyled: NSRange?

        private func restyle(_ view: NSTextView, lines range: NSRange, keeping: Bool = false) {
            guard !restyling, let storage = view.textStorage else { return }
            lastRestyled = range
            restyling = true
            defer { restyling = false }
            storage.beginEditing()
            storage.setAttributes(MarkdownEditor.bodyAttributes, range: range)
            let string = storage.string as NSString
            let codeAndLinks = MarkdownEditor.codeAndLinkRanges(in: string, lines: range)
            unchecked = keeping ? unchecked + codeAndLinks : codeAndLinks
            for range in codeAndLinks {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: range)
            }
            // Light Markdown styling: headings bold and larger, image lines dimmed. Only
            // attributes change, so find, spell checking and markers work as on plain text.
            for line in MarkdownEditor.lineRanges(in: string, within: range) {
                let text = string.substring(with: line)
                if line.length > 0, string.character(at: line.location) == DocumentText.markerPrefixUnit {
                    storage.addAttributes(MarkdownEditor.markerAttributes, range: line)
                    // Hide the private-use character that identifies the line.
                    storage.addAttributes([.foregroundColor: NSColor.clear, .font: NSFont.systemFont(ofSize: 1)],
                                          range: NSRange(location: line.location, length: 1))
                } else if let level = Markdown.headingLevel(text) {
                    // Headings in bold, their hashes dimmed; the same size, so nothing moves.
                    storage.addAttribute(.font, value: MarkdownEditor.headingFont, range: line)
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
            storage.endEditing()
            view.typingAttributes = MarkdownEditor.bodyAttributes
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

    /// The whole lines to style again after an edit whose characters are now in `edited`: its
    /// lines; nil when the edit may change how other lines look, so all of the text is styled
    /// again (a code fence anywhere: everything after it is code; an indented line by the
    /// edit: it may start or end an indented code block).
    static func restyleRange(forEdit edited: NSRange, in string: NSString) -> NSRange? {
        guard NSMaxRange(edited) <= string.length else { return nil }
        if string.range(of: "```").location != NSNotFound || string.range(of: "~~~").location != NSNotFound { return nil }
        let lines = string.lineRange(for: edited)
        // With the line after it: a line that became blank (or not) can make it code.
        let around = NSMaxRange(lines) < string.length ? string.lineRange(for: NSRange(location: NSMaxRange(lines), length: 0)) : lines
        let checked = NSUnionRange(lines, around)
        for line in lineRanges(in: string, within: checked) {
            let text = string.substring(with: line)
            if text.hasPrefix("    ") || text.hasPrefix("\t") { return nil }
        }
        return lines
    }

    /// Code blocks (fenced or indented), inline code, links' targets and web addresses: not
    /// words, so not spell checked. With `lines` (whole lines), only those lines'.
    static func codeAndLinkRanges(in string: NSString, lines: NSRange? = nil) -> [NSRange] {
        var ranges: [NSRange] = []
        var fence: Character?
        let all = lines ?? NSRange(location: 0, length: string.length)
        // An indented line starts a code block after a blank line (or at the start).
        var previousBlank = all.location == 0
            || string.substring(with: string.lineRange(for: NSRange(location: all.location - 1, length: 0)))
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var location = all.location
        while location < NSMaxRange(all) {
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
        let patterns = [#"`[^`\n]+`"#, #"\]\([^)\s]*\)"#, #"<[a-zA-Z][a-zA-Z0-9+.-]*:[^>\s]*>"#, #"\b(?:https?://|www\.)[^\s<>()]+"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            ranges += regex.matches(in: string as String, range: all).map(\.range)
        }
        return ranges
    }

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

    /// Headings: the body font in bold, the same size, so nothing moves.
    static let headingFont = NSFont.monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .bold)

    /// Every line's range, without its line break (with `range`, of the lines in it).
    static func lineRanges(in string: NSString, within range: NSRange? = nil) -> [NSRange] {
        var ranges: [NSRange] = []
        let end = range.map(NSMaxRange) ?? string.length
        var location = range?.location ?? 0
        while location < end {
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

    /// Lines whose words aren't checked for spelling: page markers and image tags.
    static func uncheckedLineRanges(in string: NSString) -> [NSRange] {
        markerLineRanges(in: string) + lineRanges(in: string).filter {
            Markdown.isImageLine(string.substring(with: $0))
        }
    }

    /// Ranges of marker lines (without their line break).
    static func markerLineRanges(in string: NSString) -> [NSRange] {
        lineRanges(in: string).filter { $0.length > 0 && string.character(at: $0.location) == DocumentText.markerPrefixUnit }
    }

    /// Stored form → editor form: marker lines get a readable label after the identifying character.
    static func display(_ stored: String) -> String {
        stored.components(separatedBy: "\n").map { line in
            guard let page = DocumentText.page(ofMarkerLine: line) else { return line }
            return String(DocumentText.markerPrefix) + String(localized: "— Page \(page) —")
        }.joined(separator: "\n")
    }

    /// The cursor after the editor's text was set from outside (which leaves it at the end):
    /// at the start when opening, else where it was, within the new text.
    static func cursorAfterReplacingText(selection: NSRange, length: Int, opening: Bool) -> NSRange {
        guard !opening, selection.location != NSNotFound else { return NSRange(location: 0, length: 0) }
        return NSRange(location: min(max(selection.location, 0), length), length: 0)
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
            view.textStorage?.delegate = context.coordinator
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
        // The text the editor sent itself comes back through the binding: nothing to compare.
        if text != context.coordinator.lastText, Self.stored(view.string) != text {
            let selection = view.selectedRange(), origin = scroll.contentView.bounds.origin
            context.coordinator.lastText = text
            view.string = Self.display(text)
            needsRestyle = true
            tools.textChanged()
            if !text.isEmpty {
                context.coordinator.textReplaced(view, scroll: scroll, selection: selection, origin: origin)
            } else {
                tools.textShown()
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

/// Find & Replace and spell checking for a `MarkdownEditor`. The spell checker's language
/// is the set's, set for the whole set by `SetSpellLanguage`.
@MainActor
final class EditorTools: ObservableObject {
    /// Unknown words in the text (outside page marker lines); nil until counted.
    @Published private(set) var unknownCount: Int?
    /// The set's language when the spell checker has no dictionary for it.
    @Published private(set) var languageWithoutDictionary: String?

    private weak var view: NSTextView?
    private var spellLanguage: String?
    private var textLanguage: String?
    private var countTask: Task<Void, Never>?
    /// Unknown words are counted again once the text has stopped changing this long (counting
    /// a long text on every keystroke would slow typing).
    private static let countDelay: Duration = .milliseconds(600)

    func attach(_ view: NSTextView, language: String) {
        self.view = view
        setLanguage(language)
        // Waiting actions run once the text view has its width.
        view.postsFrameChangedNotifications = true
        frameObserver = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view,
                                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.runWaiting() }
        }
    }

    func detach() {
        countTask?.cancel()
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
        frameObserver = nil
        waitingForText = []
        view = nil
    }

    // MARK: Waiting for the text to show

    /// Actions waiting for the editor to show its text laid out at its width (opening).
    private var waitingForText: [() -> Void] = []
    /// An image tag to go to once the text has it (`revealFigureWhenShown`).
    private var pendingReveal: String?
    /// The editor has shown a text set from outside (with the cursor and place put back).
    private var hasShownText = false
    private var frameObserver: NSObjectProtocol?

    private var isShowingText: Bool { hasShownText && (view?.bounds.width ?? 0) >= 50 }

    /// Runs `action` once the editor shows its text, laid out at its width: at once when it
    /// does, else as soon as it has (the view has only just opened).
    func whenTextShown(_ action: @escaping () -> Void) {
        if isShowingText { action() } else { waitingForText.append(action) }
    }

    /// Goes to image `id`'s tag (`revealFigure`, with the keyboard), now, or when the text
    /// doesn't have it yet (it was just added to the document), once the text is next set.
    func revealFigureWhenShown(_ id: String) {
        pendingReveal = revealFigure(id, focus: true) ? nil : id
    }

    /// A text set from outside is in place (the editor tells): what waited for it runs.
    func textShown() {
        hasShownText = true
        if let id = pendingReveal {
            pendingReveal = nil
            revealFigure(id, focus: true)
        }
        runWaiting()
    }

    private func runWaiting() {
        guard isShowingText, !waitingForText.isEmpty else { return }
        let actions = waitingForText
        waitingForText = []
        actions.forEach { $0() }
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
            try? await Task.sleep(for: Self.countDelay)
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
        return view.insertTagLine(Markdown.tag(id: id, description: String(localized: "Image")))
    }

    /// Drawing a just-added image's area was given up: its tag goes again.
    @discardableResult
    func removeImageTag(_ id: String) -> Bool {
        (view as? EditorTextView)?.removeTagLine(figure: id) ?? false
    }

    /// Escape in the text while an image's area is being drawn: given up (true if handled).
    var onEscape: () -> Bool = { false }

    // MARK: Lisää kuva

    /// An image just added with Lisää kuva, its area not drawn yet.
    private var newFigure: String?

    /// Lisää kuva: a new tag (an id not in `used`) at the cursor; the scan (the cursor then in
    /// the tag) waits for its area to be drawn. Escape, or a click without a drag, takes the
    /// tag out again (`drawingCancelled`). Beeps if the tag can't go there.
    func addImage(avoiding used: Set<String>) {
        let id = Figure.newID(avoiding: used)
        if insertImageTag(id) { newFigure = id } else { NSSound.beep() }
    }

    /// Image `id`'s area was drawn: its tag stays.
    func areaDrawn(_ id: String) {
        newFigure = nil
    }

    /// Drawing image `id`'s area was given up: a tag just added goes again; a tag typed by hand
    /// stays, without its area.
    func drawingCancelled(_ id: String) {
        if id == newFigure { removeImageTag(id) }
        newFigure = nil
    }

    /// Scrolls so that the Markdown at `point` is at the top.
    func scroll(to point: TextPlaces.SourcePoint, fraction: Double = 0) {
        guard let view else { return }
        view.scroll(character: TextPlaces.offset(of: point, in: view.string as NSString), toFraction: fraction)
    }

    /// Selects `range` of the stored text `stored` (as lines and columns, which the editor's
    /// text shares) and scrolls it into view.
    func selectSource(_ range: NSRange, in stored: String) {
        guard let view else { return }
        let s = stored as NSString, shown = view.string as NSString
        let start = TextPlaces.offset(of: TextPlaces.point(at: range.location, in: s), in: shown)
        let end = TextPlaces.offset(of: TextPlaces.point(at: NSMaxRange(range), in: s), in: shown)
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

    /// Scrolls the text to figure `id`'s image tag line and selects it.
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
        let markers = MarkdownEditor.uncheckedLineRanges(in: string as NSString) + MarkdownEditor.codeAndLinkRanges(in: string as NSString)
        let tag = view.spellCheckerDocumentTag
        let language = spellLanguage
        return UnknownWords.ranges(length: (string as NSString).length, excluding: markers) { location in
            NSSpellChecker.shared.checkSpelling(of: string, startingAt: location, language: language,
                                                wrap: false, inSpellDocumentWithTag: tag, wordCount: nil)
        }
    }
}
