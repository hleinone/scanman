import SwiftUI
import AppKit

/// One pass of filling the "[?]" gaps in a page's text.
struct GapFillSession: Identifiable {
    let id = UUID()
    let text: String
    let ocrLines: [TextLine]
    let imageURL: URL
}

/// Steps through the gaps: the whole page, zoomed to where the gap's row probably is, and the
/// lines around the gap for editing, with the "[?]" selected so typing replaces it.
/// Done returns the edited text; Cancel discards the whole session.
struct GapFillerSheet: View {
    let session: GapFillSession
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var lines: [String]
    @State private var current: Gaps.Position?
    @State private var context: Range<Int> = 0..<0
    @State private var editorText = ""
    @State private var selection: NSRange?
    @State private var selectionToken = 0

    @State private var image: CGImage?
    @State private var rows: [CGRect]?
    @State private var location: Gaps.Location?
    /// A row picked by hand for the current gap (Line Up/Down or a click), and the clicked spot.
    @State private var manualRow: CGRect?
    @State private var manualFocus: CGPoint?
    @State private var focusToken = 0
    @State private var zoomCommand = ZoomableImageView.Command(kind: .none, token: 0)
    @AppStorage("gapFillerShowsRow") private var showRow = true

    init(session: GapFillSession, onDone: @escaping (String) -> Void) {
        self.session = session
        self.onDone = onDone
        _lines = State(initialValue: Gaps.lines(of: session.text))
    }

    private var text: String { lines.joined(separator: "\n") }
    private var gaps: [Gaps.Gap] { Gaps.find(in: text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Fill Gaps").font(.headline)
                Spacer()
                Text(counter)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            imageArea

            HStack(spacing: 8) {
                Button { zoom(.zoomOut) } label: { Image(systemName: "minus.magnifyingglass") }
                    .help("Zoom Out")
                Button { zoom(.zoomIn) } label: { Image(systemName: "plus.magnifyingglass") }
                    .help("Zoom In")
                Button("Whole Page") { zoom(.fit) }
                Button("Back to Gap") { focusToken += 1 }
                    .disabled(location == nil)
                Button { moveLine(-1) } label: { Label("Line Up", systemImage: "arrow.up") }
                    .keyboardShortcut(.upArrow, modifiers: .option)
                    .disabled(neighbour(-1) == nil)
                    .help("Mark the line above instead (⌥↑). You can also click a line on the page.")
                Button { moveLine(1) } label: { Label("Line Down", systemImage: "arrow.down") }
                    .keyboardShortcut(.downArrow, modifiers: .option)
                    .disabled(neighbour(1) == nil)
                    .help("Mark the line below instead (⌥↓). You can also click a line on the page.")
                Toggle("Mark the row", isOn: $showRow)
                    .toggleStyle(.checkbox)
                Spacer()
                if location?.isApproximate == true {
                    Label("Approximate location", systemImage: "questionmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("The place is estimated from the rows of writing on the scan. Pan and zoom to find the exact spot.")
                }
            }
            .controlSize(.small)

            VStack(alignment: .leading, spacing: 4) {
                Text("Text around the gap. The [?] is selected: type to replace it, and correct other words too if needed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ContextEditor(
                    text: $editorText,
                    selection: selection,
                    selectionToken: selectionToken,
                    onReturn: next
                )
                .frame(height: 74)
                .border(Color(nsColor: .separatorColor))
                .onChange(of: editorText) { _, edited in apply(edited) }
                Text("Return goes to the next gap. Shift-Return starts a new line.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    previous()
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                }
                .disabled(current.map { Gaps.gap(before: $0, in: text) == nil } ?? true)
                Button("Leave as [?]") { next() }
                    .help("Keep the [?] mark for this gap and go to the next one")
                Button {
                    next()
                } label: {
                    Label("Next", systemImage: "chevron.right")
                }
                .disabled(nextGap == nil)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Done") {
                    onDone(text)
                    dismiss()
                }
                .keyboardShortcut("s", modifiers: .command)
            }
        }
        .padding(20)
        .frame(width: 760)
        .onAppear {
            if let first = gaps.first { go(to: first) }
        }
        .task {
            let url = session.imageURL
            let result = await Task.detached { () -> (CGImage, [CGRect])? in
                guard let image = try? ImageFiles.load(url) else { return nil }
                guard let gray = ImageFiles.grayscalePixels(image, maxSide: 1400) else { return (image, []) }
                return (image, Gaps.detectRows(pixels: gray.pixels, width: gray.width, height: gray.height))
            }.value
            image = result?.0
            rows = result?.1 ?? []
            updateLocation()
        }
    }

    // MARK: Image

    private var imageArea: some View {
        Group {
            if let image {
                ZoomableImageView(
                    image: image,
                    band: showRow ? location?.row : nil,
                    focus: location?.focus,
                    focusToken: focusToken,
                    command: zoomCommand,
                    onClick: pick,
                    onStep: moveLine
                )
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 380)
        .background(Color(nsColor: .underPageBackgroundColor))
        .border(Color(nsColor: .separatorColor))
    }

    private func neighbour(_ step: Int) -> CGRect? {
        guard let rows, let row = location?.row else { return nil }
        return Gaps.neighbourRow(of: row, step: step, in: rows)
    }

    /// Marks the line above or below and zooms to it.
    private func moveLine(_ step: Int) {
        guard let row = neighbour(step) else { return }
        manualRow = row
        manualFocus = nil
        updateLocation()
    }

    /// Marks the line clicked on the page, with the gap where the click was. Doesn't move
    /// the view: the click is already where the user is looking.
    private func pick(_ point: CGPoint) {
        guard let rows else { return }
        let row = Gaps.row(at: point.y, in: rows)
        manualRow = row
        manualFocus = CGPoint(x: point.x, y: row.midY)
        location = Gaps.Location(row: row, focus: manualFocus!, isApproximate: false)
    }

    private func zoom(_ kind: ZoomableImageView.Command.Kind) {
        zoomCommand = .init(kind: kind, token: zoomCommand.token + 1)
    }

    // MARK: Gaps

    private var counter: String {
        let all = gaps
        guard !all.isEmpty else { return String(localized: "All gaps filled") }
        let before = current.map { pos in all.filter { Gaps.position(of: $0) < pos }.count } ?? 0
        return String(localized: "Gap \(min(before + 1, all.count)) of \(all.count)")
    }

    private var nextGap: Gaps.Gap? {
        guard let current else { return gaps.first }
        return Gaps.gap(after: current, in: text) ?? gaps.first { Gaps.position(of: $0) != current }
    }

    private func next() {
        if let gap = nextGap { go(to: gap) }
    }

    private func previous() {
        guard let current, let gap = Gaps.gap(before: current, in: text) else { return }
        go(to: gap)
    }

    private func go(to gap: Gaps.Gap) {
        current = Gaps.position(of: gap)
        manualRow = nil
        manualFocus = nil
        context = Gaps.contextRange(around: gap.lineIndex, lineCount: lines.count)
        editorText = lines[context].joined(separator: "\n")
        selection = Gaps.selection(of: gap, lines: lines, contextStart: context.lowerBound)
        selectionToken += 1
        updateLocation()
    }

    /// Writes the edited context lines back into the text.
    private func apply(_ edited: String) {
        guard edited != lines[context].joined(separator: "\n") else { return }
        (lines, context) = Gaps.replace(context, of: lines, with: edited)
    }

    private func updateLocation() {
        guard let rows, let current else { return }
        let gap = gaps.first { Gaps.position(of: $0) == current }
            ?? Gaps.Gap(number: 0, lineIndex: current.line,
                        line: lines.indices.contains(current.line) ? lines[current.line] : "",
                        column: current.column)
        if let manualRow {
            location = Gaps.Location(row: manualRow, focus: manualFocus ?? Gaps.focus(in: manualRow, gap: gap),
                                     isApproximate: false)
        } else {
            location = Gaps.locate(gap, textLines: lines,
                                   ocrLines: session.ocrLines.map { (text: $0.text, box: $0.box) },
                                   rows: rows)
        }
        focusToken += 1
    }
}

// MARK: - Zoomable page

/// The whole page in a native scroll view: pinch, scroll and drag to move around, with
/// commands to zoom and to centre on a point.
struct ZoomableImageView: NSViewRepresentable {
    struct Command: Equatable {
        enum Kind { case none, zoomIn, zoomOut, fit }
        var kind: Kind
        var token: Int
    }

    let image: CGImage
    /// Normalized, origin bottom-left.
    let band: CGRect?
    let focus: CGPoint?
    let focusToken: Int
    let command: Command
    /// A click on the page (normalized, origin bottom-left).
    var onClick: (CGPoint) -> Void = { _ in }
    /// ↑ (-1) or ↓ (+1) pressed while the page has keyboard focus.
    var onStep: (Int) -> Void = { _ in }

    static let gapZoom: CGFloat = 2.75

    final class Coordinator {
        var focusToken = -1
        var commandToken = 0
        var fitted = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.contentView = CenteringClipView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.allowsMagnification = true
        scroll.drawsBackground = false
        let page = PageView(image: image)
        page.frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        scroll.documentView = page
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let page = scroll.documentView as? PageView else { return }
        page.onClick = onClick
        page.onStep = onStep
        if page.band != band {
            page.band = band
            page.needsDisplay = true
        }
        let coordinator = context.coordinator
        let command = command, focus = focus, focusToken = focusToken
        // Sizes are known only after layout, so act on the next run loop turn.
        DispatchQueue.main.async {
            let fit = Self.fitMagnification(scroll)
            guard fit > 0 else { return }
            scroll.minMagnification = fit * 0.8
            scroll.maxMagnification = fit * 10
            if !coordinator.fitted {
                coordinator.fitted = true
                scroll.magnification = fit
            }
            if command.token != coordinator.commandToken {
                coordinator.commandToken = command.token
                switch command.kind {
                case .zoomIn: Self.animate(scroll, to: scroll.magnification * 1.5, center: nil)
                case .zoomOut: Self.animate(scroll, to: max(scroll.magnification / 1.5, fit), center: nil)
                case .fit: Self.animate(scroll, to: fit, center: CGPoint(x: page.bounds.midX, y: page.bounds.midY))
                case .none: break
                }
            }
            if focusToken != coordinator.focusToken, let focus {
                coordinator.focusToken = focusToken
                let point = CGPoint(x: focus.x * page.bounds.width, y: (1 - focus.y) * page.bounds.height)
                Self.animate(scroll, to: max(fit * Self.gapZoom, scroll.magnification), center: point)
            }
        }
    }

    private static func fitMagnification(_ scroll: NSScrollView) -> CGFloat {
        guard let doc = scroll.documentView, doc.bounds.width > 0, doc.bounds.height > 0 else { return 0 }
        let visible = scroll.contentSize
        return min(visible.width / doc.bounds.width, visible.height / doc.bounds.height)
    }

    /// Zooms to `magnification`, keeping `center` (document coordinates) in the middle.
    private static func animate(_ scroll: NSScrollView, to magnification: CGFloat, center: CGPoint?) {
        let m = min(max(magnification, scroll.minMagnification), scroll.maxMagnification)
        let clip = scroll.contentView
        let target = center ?? CGPoint(x: clip.bounds.midX, y: clip.bounds.midY)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            ctx.allowsImplicitAnimation = true
            scroll.animator().magnification = m
            let size = CGSize(width: clip.frame.width / m, height: clip.frame.height / m)
            var origin = CGPoint(x: target.x - size.width / 2, y: target.y - size.height / 2)
            if let doc = scroll.documentView?.bounds {
                origin.x = min(max(origin.x, 0), max(doc.width - size.width, 0))
                origin.y = min(max(origin.y, 0), max(doc.height - size.height, 0))
            }
            clip.animator().setBoundsOrigin(origin)
        }
        scroll.reflectScrolledClipView(clip)
    }

    /// Draws the page, top-left origin, with the optional row band.
    final class PageView: NSView {
        let image: CGImage
        var band: CGRect?
        var onClick: (CGPoint) -> Void = { _ in }
        var onStep: (Int) -> Void = { _ in }
        private var downAt: CGPoint?

        init(image: CGImage) {
            self.image = image
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            downAt = convert(event.locationInWindow, from: nil)
        }

        override func mouseUp(with event: NSEvent) {
            let up = convert(event.locationInWindow, from: nil)
            defer { downAt = nil }
            // A click, not a drag.
            guard let downAt, hypot(up.x - downAt.x, up.y - downAt.y) < 6,
                  bounds.width > 0, bounds.height > 0 else { return }
            onClick(CGPoint(x: up.x / bounds.width, y: 1 - up.y / bounds.height))
        }

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .upArrow?: onStep(-1)
            case .downArrow?: onStep(1)
            default: super.keyDown(with: event)
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.saveGState()
            // CGContext draws images bottom-up; flip back for this flipped view.
            ctx.translateBy(x: 0, y: bounds.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(image, in: bounds)
            ctx.restoreGState()

            if let band {
                let rect = CGRect(x: 0, y: (1 - band.maxY) * bounds.height,
                                  width: bounds.width, height: band.height * bounds.height)
                    .insetBy(dx: 0, dy: -band.height * bounds.height * 0.25)
                NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
                rect.fill(using: .sourceOver)
            }
        }
    }

    /// Keeps the page centred when it's smaller than the view.
    final class CenteringClipView: NSClipView {
        override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
            var rect = super.constrainBoundsRect(proposed)
            guard let doc = documentView else { return rect }
            if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
            if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
            return rect
        }
    }
}

// MARK: - Context editor

/// Multi-line plain-text editor that can select a range on request. Return calls `onReturn`;
/// Shift-Return inserts a new line.
struct ContextEditor: NSViewRepresentable {
    @Binding var text: String
    let selection: NSRange?
    let selectionToken: Int
    let onReturn: () -> Void

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ContextEditor
        var selectionToken = -1

        init(_ parent: ContextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
            parent.onReturn()
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasVerticalScroller = true
        if let view = scroll.documentView as? NSTextView {
            view.delegate = context.coordinator
            view.isRichText = false
            view.allowsUndo = true
            view.font = .preferredFont(forTextStyle: .body)
            view.isAutomaticSpellingCorrectionEnabled = false
            view.isAutomaticTextReplacementEnabled = false
            view.isAutomaticQuoteSubstitutionEnabled = false
            view.textContainerInset = NSSize(width: 4, height: 4)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != text { view.string = text }
        if selectionToken != context.coordinator.selectionToken {
            context.coordinator.selectionToken = selectionToken
            let selection = selection
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
                let length = (view.string as NSString).length
                if let selection, NSMaxRange(selection) <= length {
                    view.setSelectedRange(selection)
                    view.scrollRangeToVisible(selection)
                }
            }
        }
    }
}
