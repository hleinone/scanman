import SwiftUI
import AppKit

/// Read-only view of Markdown text as it will be exported: headings, emphasis, lists, tables,
/// image areas' crops and page markers, rendered by the exporter (`RichExport.attributed`).
struct MarkdownPreview: NSViewRepresentable {
    let text: String
    /// Image areas' crops by figure id.
    var images: [String: CGImage] = [:]
    /// The Markdown to show at the top when the preview opens.
    var startAt: TextPlaces.SourcePoint? = nil
    /// The preview scrolled: the Markdown now at the top, what the scan follows at the
    /// reading line, and whether the user scrolled.
    var onScroll: ((TextPlaces.SourcePoint, ScrollSync.FollowPoint, Bool) -> Void)? = nil
    /// Go to a place: the Markdown at `point` to the reading line (a new `token` asks again).
    struct ScrollRequest: Equatable {
        var point: TextPlaces.SourcePoint
        var token: Int
    }
    var scrollRequest: ScrollRequest? = nil

    /// The image to show selected (its area is selected on the scan), scrolled into view.
    var selectedFigure: String? = nil
    /// An image was clicked (its figure id), or somewhere else in the text (nil).
    var onSelectFigure: ((String?) -> Void)? = nil
    /// Text (not an image) was clicked: what the scan follows at the clicked line.
    var onTextClicked: ((ScrollSync.FollowPoint) -> Void)? = nil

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
        var spans: [TextPlaces.Span] = []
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

        /// What the scan follows at `line` of the visible text: the reading line, or a clicked one.
        func followPoint(atLine line: Double, in view: NSTextView, atTop: Bool = false) -> ScrollSync.FollowPoint {
            textView = view
            let spans = spans
            return view.followPoint(atLine: line, layout: follow, source: source, atTop: atTop,
                                    sourceOffset: { TextPlaces.sourceOffset(forPreview: $0, spans: spans) })
        }

        /// The rendered blocks with their pages and anchors, and their tops, found anew when
        /// the preview is rendered.
        private(set) lazy var follow = FollowLayout { [weak self] in
            guard let self, let storage = self.textView?.textStorage else { return [] }
            return ScrollSync.followBlocks(self.spans, source: self.source, shown: storage.string as NSString) { index in
                index < storage.length ? storage.attribute(RichExport.figureIDKey, at: index, effectiveRange: nil) as? String : nil
            }
        }
        private weak var textView: NSTextView?

        /// What the scan follows for a click at `point`: the clicked line, as scrolling it to
        /// the reading line would.
        func followPoint(clickedAt point: CGPoint, in view: NSTextView) -> ScrollSync.FollowPoint? {
            guard view.string.utf16.count > 0, !spans.isEmpty else { return nil }
            return followPoint(atLine: view.visibleFraction(ofCharacter: view.characterIndexForInsertion(at: point)), in: view)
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
            if let y = MarkdownPreview.offsetRevealing(highlight.frame, visible: clip.bounds) {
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

        /// Rendered for the first time, not yet scrolled to its place.
        var waitingToStart = false

        /// Opening, once the view has its width: the Markdown's place (or a page asked for
        /// meanwhile) at the top, and the scan shows the text at the reading line.
        func startIfLaidOut(_ view: NSTextView) {
            guard waitingToStart, !started, view.bounds.width >= 50 else { return }
            waitingToStart = false
            if let start = parent.startAt { scroll(view, to: start) }
            started = true
            if let request = parent.scrollRequest, request.token != handledRequest {
                handledRequest = request.token
                let offset = TextPlaces.offset(of: request.point, in: source)
                view.scroll(character: TextPlaces.previewOffset(forSource: offset, spans: spans), toFraction: ScrollSync.readingLineBase)
            }
            if let scroll = view.enclosingScrollView as? SyncScrollView { scrolled(scroll, force: true) }
        }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        }

        func scrolled(_ scroll: SyncScrollView, force: Bool = false) {
            guard started, let onScroll = parent.onScroll, let view = scroll.documentView as? NSTextView else { return }
            let top = TextPlaces.sourceOffset(forPreview: view.topVisibleCharacter, spans: spans)
            let point = followPoint(atLine: view.readingLine, in: view, atTop: view.isScrolledToTop)
            onScroll(TextPlaces.point(at: top, in: source), point, force || scroll.isUserScrolling)
        }

        /// Scrolls so that the Markdown at `point` is at the top.
        func scroll(_ view: NSTextView, to point: TextPlaces.SourcePoint) {
            let offset = TextPlaces.offset(of: point, in: source)
            let character = TextPlaces.previewOffset(forSource: offset, spans: spans)
            // The (unseen) insertion point goes there too: the text view keeps its selection
            // in view when it's resized, which would otherwise take it back to the start.
            if view.selectedRange().length == 0 {
                view.setSelectedRange(NSRange(location: min(max(character, 0), (view.string as NSString).length), length: 0))
            }
            view.scrollToTop(character: character)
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
            // Opening waits for the view's width. Not within the resize itself: as it ends,
            // the text view scrolls its selection back into view, undoing the scroll.
            guard coordinator.waitingToStart else { return }
            DispatchQueue.main.async { [weak preview, weak coordinator] in
                guard let preview, let coordinator else { return }
                coordinator.startIfLaidOut(preview)
            }
        }
        preview.onEscape = { [weak coordinator = context.coordinator] in coordinator?.parent.onSelectFigure?(nil) }
        preview.onClick = { [weak preview, weak coordinator = context.coordinator] point in
            guard let preview, let coordinator else { return }
            let figure = coordinator.figure(at: point, in: preview)
            coordinator.parent.onSelectFigure?(figure)
            if figure == nil, let followed = coordinator.followPoint(clickedAt: point, in: preview) {
                coordinator.parent.onTextClicked?(followed)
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
            let offset = TextPlaces.offset(of: request.point, in: coordinator.source)
            view.scroll(character: TextPlaces.previewOffset(forSource: offset, spans: coordinator.spans),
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
        coordinator.spans = TextPlaces.spans(in: rendered)
        coordinator.figures = Self.figureRanges(in: rendered)
        coordinator.source = text as NSString
        coordinator.follow.invalidate()
        view.textStorage?.setAttributedString(rendered)
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        coordinator.showHighlight(selectedFigure, in: view, reveal: coordinator.started)
        guard !coordinator.started else { return }
        // Opening: once laid out at its width (now, or when its frame gets it), show the place
        // the Markdown was showing.
        coordinator.waitingToStart = true
        DispatchQueue.main.async { [weak view, weak coordinator] in
            guard let view, let coordinator else { return }
            coordinator.startIfLaidOut(view)
        }
    }
}

extension MarkdownPreview {
    /// Where each figure's image is in the preview's text (its attachment character).
    static func figureRanges(in preview: NSAttributedString) -> [String: NSRange] {
        var ranges: [String: NSRange] = [:]
        preview.enumerateAttribute(RichExport.figureIDKey, in: NSRange(location: 0, length: preview.length)) { value, range, _ in
            if let id = value as? String, ranges[id] == nil { ranges[id] = range }
        }
        return ranges
    }

    /// The scroll offset that shows `rect` whole, moving as little as needed (nil when it
    /// already shows whole); a rect taller than the view shows from its top.
    static func offsetRevealing(_ rect: CGRect, visible: CGRect, margin: CGFloat = 12) -> CGFloat? {
        let wanted = rect.insetBy(dx: 0, dy: -margin)
        if visible.minY <= rect.minY && rect.maxY <= visible.maxY { return nil }
        if wanted.height >= visible.height || wanted.minY < visible.minY { return wanted.minY }
        return wanted.maxY - visible.height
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
