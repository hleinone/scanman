import SwiftUI
import AppKit

/// Read-only view of Markdown text as it will be exported: headings, emphasis, lists, tables,
/// image areas' crops and page markers, rendered by the exporter (`RichExport.attributed`).
struct MarkdownPreview: NSViewRepresentable {
    let text: String
    /// Image areas' crops by figure id.
    var images: [String: CGImage] = [:]
    /// The Markdown to show at the top when the preview opens.
    var startAt: ScrollSync.SourcePoint? = nil
    /// The preview scrolled: the Markdown now at the top, its page and how far into it, and
    /// whether the user scrolled.
    var onScroll: ((ScrollSync.SourcePoint, ScrollSync.Reading, Bool) -> Void)? = nil
    /// Go to a place: the Markdown at `point` to the reading line (a new `token` asks again).
    struct ScrollRequest: Equatable {
        var point: ScrollSync.SourcePoint
        var token: Int
    }
    var scrollRequest: ScrollRequest? = nil

    /// The image to show selected (its area is selected on the scan), scrolled into view.
    var selectedFigure: String? = nil
    /// An image was clicked (its figure id), or somewhere else in the text (nil).
    var onSelectFigure: ((String?) -> Void)? = nil
    /// Text (not an image) was clicked: the Markdown there, its page and how far into it, and
    /// where its line is in the view.
    var onTextClicked: ((ScrollSync.Reading) -> Void)? = nil

    /// The preview's text view: tells where it was clicked.
    final class PreviewTextView: NSTextView {
        var onClick: (CGPoint) -> Void = { _ in }

        /// Escape: clears the selected image.
        var onEscape: () -> Void = {}

        override func mouseDown(with event: NSEvent) {
            onClick(convert(event.locationInWindow, from: nil))
            super.mouseDown(with: event)
        }

        override func cancelOperation(_ sender: Any?) { onEscape() }
    }

    /// The ring around the selected image.
    final class HighlightView: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.borderWidth = 3
            layer?.cornerRadius = 4
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func updateLayer() { layer?.borderColor = NSColor.controlAccentColor.cgColor }
        override var wantsUpdateLayer: Bool { true }
        // Clicks go through to the text.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    /// What the preview was rendered from: the text and the very images (a changed image area
    /// gives its figure a new crop under the same id).
    struct RenderKey: Equatable {
        var text: String
        /// Kept, so an identical-looking new crop can't take an old one's place in memory.
        var images: [String: CGImage]

        static func == (a: RenderKey, b: RenderKey) -> Bool {
            a.text == b.text && a.images.count == b.images.count
                && a.images.allSatisfy { id, image in b.images[id].map { $0 === image } ?? false }
        }
    }

    final class Coordinator {
        var rendered: RenderKey?
        var parent: MarkdownPreview
        /// The rendered blocks' places in the Markdown and in the preview.
        var spans: [ScrollSync.Span] = []
        var source: NSString = ""
        var started = false
        var handledRequest: Int?
        var scrollObserver: NSObjectProtocol?
        var resizeObserver: NSObjectProtocol?
        /// Where each figure's image is in the preview.
        var figures: [String: NSRange] = [:]
        let highlight = HighlightView(frame: .zero)
        var highlighted: String?

        /// The rectangle of figure `id`'s image in the text view.
        func rect(of id: String, in view: NSTextView) -> CGRect? {
            guard let range = figures[id], let layoutManager = view.layoutManager, let container = view.textContainer else { return nil }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
            rect.origin.x += view.textContainerOrigin.x
            rect.origin.y += view.textContainerOrigin.y
            return rect.isEmpty ? nil : rect
        }

        /// What the scan follows for a click at `point`: the clicked line.
        func reading(at point: CGPoint, in view: NSTextView) -> ScrollSync.Reading? {
            guard view.string.utf16.count > 0, !spans.isEmpty else { return nil }
            let line = view.lineStart(ofCharacter: view.characterIndexForInsertion(at: point))
            let offset = ScrollSync.sourceOffset(forPreview: line, spans: spans)
            return ScrollSync.Reading(position: ScrollSync.pagePosition(at: offset, in: source),
                                      snippet: view.snippet(at: line), line: view.visibleFraction(ofCharacter: line))
        }

        /// The figure whose image is at `point` in the text view.
        func figure(at point: CGPoint, in view: NSTextView) -> String? {
            figures.keys.first { rect(of: $0, in: view)?.contains(point) == true }
        }

        /// Puts the ring around figure `id`'s image (none for nil), scrolling it into view
        /// when it newly got it.
        func showHighlight(_ id: String?, in view: NSTextView, reveal: Bool) {
            let changed = id != highlighted
            highlighted = id
            guard let id, let rect = rect(of: id, in: view) else {
                highlight.removeFromSuperview()
                return
            }
            if highlight.superview !== view { view.addSubview(highlight) }
            highlight.frame = rect.insetBy(dx: -4, dy: -4)
            guard reveal, changed, let scroll = view.enclosingScrollView else { return }
            let clip = scroll.contentView
            if let y = ScrollSync.offsetRevealing(highlight.frame, visible: clip.bounds) {
                var bounds = clip.bounds
                bounds.origin.y = y
                let apply = {
                    clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
                    scroll.reflectScrolledClipView(clip)
                }
                if let scroll = scroll as? SyncScrollView { scroll.scrollProgrammatically(apply) } else { apply() }
            }
        }

        init(_ parent: MarkdownPreview) { self.parent = parent }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        }

        func scrolled(_ scroll: SyncScrollView, force: Bool = false) {
            guard started, let onScroll = parent.onScroll, let view = scroll.documentView as? NSTextView else { return }
            let top = ScrollSync.sourceOffset(forPreview: view.topVisibleCharacter, spans: spans)
            let spans = spans
            let storage = view.textStorage
            var reading = view.reading(atLine: view.readingLine, in: source, atTop: view.isScrolledToTop,
                                       sourceOffset: { ScrollSync.sourceOffset(forPreview: $0, spans: spans) },
                                       figure: { index in
                                           guard let storage, index < storage.length else { return nil }
                                           return storage.attribute(RichExport.figureIDKey, at: index, effectiveRange: nil) as? String
                                       })
            reading.passage = passage(in: view, atLine: view.readingLine)
            onScroll(ScrollSync.point(at: top, in: source), reading, force || scroll.isUserScrolling)
        }

        /// The rendered block at the reading line `line`, and how far through it from its top
        /// to the next block's (`ScrollSync.Passage`). On a page marker, the next block.
        func passage(in view: NSTextView, atLine line: Double) -> ScrollSync.Passage? {
            guard !spans.isEmpty, let layoutManager = view.layoutManager, let storage = view.textStorage,
                  storage.length > 0 else { return nil }
            let character = view.visibleCharacter(at: line)
            guard let index = spans.lastIndex(where: { $0.preview.location <= character }) else { return nil }
            func top(_ span: ScrollSync.Span) -> CGFloat {
                layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: span.preview.location),
                                               effectiveRange: nil).minY
            }
            func bottom(_ span: ScrollSync.Span) -> CGFloat {
                let last = max(NSMaxRange(span.preview) - 1, span.preview.location)
                return layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: last),
                                                      effectiveRange: nil).maxY
            }
            func isMarker(_ span: ScrollSync.Span) -> Bool {
                span.source.location < source.length && source.character(at: span.source.location) == DocumentText.markerPrefixUnit
            }
            func anchor(_ span: ScrollSync.Span) -> ScrollSync.Anchor {
                ScrollSync.Anchor(snippet: view.snippet(at: span.preview.location),
                                  fraction: ScrollSync.pagePosition(at: span.source.location, in: source).fraction,
                                  figure: storage.attribute(RichExport.figureIDKey, at: span.preview.location,
                                                            effectiveRange: nil) as? String)
            }
            let span = spans[index]
            let next = spans[safe: index + 1].flatMap { isMarker($0) ? nil : $0 }
            if isMarker(span) {
                return next.map { ScrollSync.Passage(from: anchor($0), to: nil, through: 0) }
            }
            let visible = view.visibleRect
            let y = visible.minY + visible.height * line - view.textContainerOrigin.y
            let from = top(span), to = next.map(top) ?? bottom(span)
            let through = to > from ? Double((y - from) / (to - from)) : 0
            return ScrollSync.Passage(from: anchor(span), to: next.map(anchor), through: min(max(through, 0), 1))
        }

        /// Scrolls so that the Markdown at `point` is at the top.
        func scroll(_ view: NSTextView, to point: ScrollSync.SourcePoint) {
            let offset = ScrollSync.offset(of: point, in: source)
            view.scrollToTop(character: ScrollSync.previewOffset(forSource: offset, spans: spans))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let preview = PreviewTextView(usingTextLayoutManager: false)
        let scroll = MarkdownEditor.textKit1ScrollView(preview)
        // The text wraps anew when the view's width changes: the ring follows its image.
        preview.postsFrameChangedNotifications = true
        context.coordinator.resizeObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: preview, queue: .main
        ) { [weak preview, weak coordinator = context.coordinator] _ in
            guard let preview, let coordinator else { return }
            coordinator.showHighlight(coordinator.highlighted, in: preview, reveal: false)
        }
        preview.onEscape = { [weak coordinator = context.coordinator] in coordinator?.parent.onSelectFigure?(nil) }
        preview.onClick = { [weak preview, weak coordinator = context.coordinator] point in
            guard let preview, let coordinator else { return }
            let figure = coordinator.figure(at: point, in: preview)
            coordinator.parent.onSelectFigure?(figure)
            if figure == nil, let reading = coordinator.reading(at: point, in: preview) {
                coordinator.parent.onTextClicked?(reading)
            }
        }
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.drawsBackground = true
            view.backgroundColor = .textBackgroundColor
            view.textContainerInset = NSSize(width: 10, height: 10)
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

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if coordinator.started, let request = scrollRequest, request.token != coordinator.handledRequest {
            coordinator.handledRequest = request.token
            let offset = ScrollSync.offset(of: request.point, in: coordinator.source)
            view.scroll(character: ScrollSync.previewOffset(forSource: offset, spans: coordinator.spans),
                        toFraction: ScrollSync.readingLineBase)
        }
        let key = RenderKey(text: text, images: images)
        guard coordinator.rendered != key else {
            coordinator.showHighlight(selectedFigure, in: view, reveal: true)
            return
        }
        coordinator.rendered = key
        // Keep the scroll position when the text changes underneath.
        let origin = scroll.contentView.bounds.origin
        let blocks = DocumentText.sourcedBlocks(of: text, markPageBreaks: true)
        let rendered = RichExport.attributed(blocks.map(\.block), images: images, style: .screen,
                                             sourceRanges: blocks.map(\.source))
        coordinator.spans = ScrollSync.spans(in: rendered)
        coordinator.figures = ScrollSync.figureRanges(in: rendered)
        coordinator.source = text as NSString
        view.textStorage?.setAttributedString(rendered)
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        coordinator.showHighlight(selectedFigure, in: view, reveal: coordinator.started)
        guard !coordinator.started else { return }
        // Opening: once laid out at its width, show the place the Markdown was showing.
        let start = startAt
        func open(_ tries: Int) {
            DispatchQueue.main.async { [weak view, weak coordinator] in
                guard let view, let coordinator else { return }
                if view.bounds.width < 50, tries > 0 { return open(tries - 1) }
                if let start { coordinator.scroll(view, to: start) }
                coordinator.started = true
                // The scan shows the text at the reading line from the start.
                if let scroll = view.enclosingScrollView as? SyncScrollView { coordinator.scrolled(scroll, force: true) }
            }
        }
        open(10)
    }
}

/// Markdown / Preview switch for the text editors, remembered across launches.
struct PreviewToggle: View {
    @Binding var preview: Bool

    var body: some View {
        Picker("Show", selection: $preview) {
            Text("Markdown").tag(false)
            Text("Preview").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Show the text as Markdown to edit it, or as a preview of how it will be exported")
    }
}
