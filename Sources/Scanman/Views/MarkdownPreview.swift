import SwiftUI
import AppKit

/// Read-only view of Markdown text as it will be exported: headings, emphasis, lists, tables,
/// image areas' crops and page markers, rendered by the exporter (`RichExport.attributed`).
struct MarkdownPreview: NSViewRepresentable {
    let text: String
    /// Image areas' crops by figure id.
    var images: [String: CGImage] = [:]

    final class Coordinator {
        var rendered: (String, Int)?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = DocumentEditor.textKit1ScrollView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.drawsBackground = true
            view.backgroundColor = .textBackgroundColor
            view.textContainerInset = NSSize(width: 10, height: 10)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let key = (text, images.keys.sorted().joined().hashValue)
        guard context.coordinator.rendered.map({ $0 != key }) ?? true else { return }
        context.coordinator.rendered = key
        // Keep the scroll position when the text changes underneath.
        let origin = scroll.contentView.bounds.origin
        let blocks = DocumentText.blocks(of: text, markPageBreaks: true)
        view.textStorage?.setAttributedString(RichExport.attributed(blocks, images: images, title: "", style: .screen))
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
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
