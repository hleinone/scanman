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
        var scrollObserver: NSObjectProtocol?

        init(_ parent: MarkdownPreview) { self.parent = parent }

        deinit {
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        func scrolled(_ scroll: SyncScrollView, force: Bool = false) {
            guard started, let onScroll = parent.onScroll, let view = scroll.documentView as? NSTextView else { return }
            let top = ScrollSync.sourceOffset(forPreview: view.topVisibleCharacter, spans: spans)
            let line = view.readingLine
            let reading = view.visibleCharacter(at: line)
            let offset = ScrollSync.sourceOffset(forPreview: reading, spans: spans)
            onScroll(ScrollSync.point(at: top, in: source),
                     ScrollSync.Reading(position: ScrollSync.readingPosition(at: offset, in: source, atTop: view.isScrolledToTop),
                                        snippet: view.snippet(at: reading), line: line),
                     force || scroll.isUserScrolling)
        }

        /// Scrolls so that the Markdown at `point` is at the top.
        func scroll(_ view: NSTextView, to point: ScrollSync.SourcePoint) {
            let offset = ScrollSync.offset(of: point, in: source)
            view.scrollToTop(character: ScrollSync.previewOffset(forSource: offset, spans: spans))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = DocumentEditor.textKit1ScrollView()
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
        let key = RenderKey(text: text, images: images)
        guard coordinator.rendered != key else { return }
        coordinator.rendered = key
        // Keep the scroll position when the text changes underneath.
        let origin = scroll.contentView.bounds.origin
        let blocks = DocumentText.sourcedBlocks(of: text, markPageBreaks: true)
        let rendered = RichExport.attributed(blocks.map(\.block), images: images, title: "", style: .screen,
                                             sourceRanges: blocks.map(\.source))
        coordinator.spans = ScrollSync.spans(in: rendered)
        coordinator.source = text as NSString
        view.textStorage?.setAttributedString(rendered)
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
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
