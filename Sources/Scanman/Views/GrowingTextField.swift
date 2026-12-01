import SwiftUI
import AppKit

/// A wrapping text field that shows all of its text, focused or not: it grows with the text
/// up to `maxLines`, then scrolls. (SwiftUI's vertical TextField shows only its first lines
/// when it isn't focused, and its scroll only works while editing.)
struct GrowingTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder = ""
    var maxLines = 6
    /// For one-line values (keywords): a line break becomes a space.
    var singleParagraph = false

    private static let inset = NSSize(width: 4, height: 4)

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: GrowingTextField
        init(_ parent: GrowingTextField) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            var string = view.string
            if parent.singleParagraph, string.contains(where: \.isNewline) {
                string = string.replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
                let selection = view.selectedRange()
                view.string = string
                view.setSelectedRange(selection)
            }
            parent.text = string
            (view.enclosingScrollView?.superview as? Container)?.updatePlaceholder()
            view.enclosingScrollView?.superview?.invalidateIntrinsicContentSize()
        }
    }

    /// The scroll view, with the placeholder drawn over it while the text is empty.
    final class Container: NSView {
        let scroll = NSScrollView()
        let text = NSTextView(usingTextLayoutManager: false)
        let placeholder = NSTextField(labelWithString: "")

        init() {
            super.init(frame: .zero)
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .noBorder
            text.isRichText = false
            text.allowsUndo = true
            text.drawsBackground = false
            text.font = .systemFont(ofSize: NSFont.systemFontSize)
            text.textContainerInset = GrowingTextField.inset
            text.isVerticallyResizable = true
            text.isHorizontallyResizable = false
            text.autoresizingMask = [.width]
            text.textContainer?.widthTracksTextView = true
            text.textContainer?.lineFragmentPadding = 2
            scroll.documentView = text
            placeholder.textColor = .placeholderTextColor
            placeholder.font = text.font
            addSubview(scroll)
            addSubview(placeholder)
            wantsLayer = true
            layer?.cornerRadius = 6
            layer?.borderWidth = 1
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            scroll.frame = bounds
            let inset = GrowingTextField.inset
            let height = ceil(placeholder.intrinsicContentSize.height)
            placeholder.frame = CGRect(x: inset.width + 2, y: inset.height,
                                       width: bounds.width - 2 * inset.width - 4, height: height)
        }

        override func updateLayer() {
            layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }

        override var isFlipped: Bool { true }

        func updatePlaceholder() { placeholder.isHidden = !text.string.isEmpty }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Container {
        let container = Container()
        container.text.delegate = context.coordinator
        container.text.string = text
        container.placeholder.stringValue = placeholder
        container.updatePlaceholder()
        return container
    }

    func updateNSView(_ container: Container, context: Context) {
        context.coordinator.parent = self
        // The same size of text as the other fields around it.
        let size = context.environment.controlSize == .small || context.environment.controlSize == .mini
            ? NSFont.smallSystemFontSize : NSFont.systemFontSize
        if container.text.font?.pointSize != size {
            container.text.font = .systemFont(ofSize: size)
            container.placeholder.font = container.text.font
            container.needsLayout = true
        }
        if container.text.string != text {
            container.text.string = text
            container.updatePlaceholder()
        }
        container.placeholder.stringValue = placeholder
    }

    /// As tall as the text at the offered width, from one line up to `maxLines`.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView container: Container, context: Context) -> CGSize? {
        let width = proposal.width ?? 280
        let view = container.text
        guard let layout = view.layoutManager, let textContainer = view.textContainer, let font = view.font else { return nil }
        textContainer.containerSize = NSSize(width: max(width - 2 * Self.inset.width, 20), height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: textContainer)
        let lineHeight = layout.defaultLineHeight(for: font)
        let used = max(layout.usedRect(for: textContainer).height, lineHeight)
        return CGSize(width: width, height: min(used, lineHeight * CGFloat(maxLines)) + 2 * Self.inset.height)
    }
}
