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
    @State private var focusToken = 0
    @State private var zoomCommand = ZoomableImageView.Command(kind: .none, token: 0)
    @AppStorage("gapFillerFit") private var fit = ZoomableImageView.FitMode.page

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
                Button("Back to Gap") { focusToken += 1 }
                    .disabled(location == nil)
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
                    focus: location?.focus,
                    focusToken: focusToken,
                    command: zoomCommand,
                    preferredFit: $fit
                )
                .overlay(alignment: .topTrailing) { ZoomFitButtons(command: $zoomCommand) }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(height: 380)
        .help("Drag to move the page. Scroll or pinch to zoom. Double-click to switch between the whole page and the gap.")
        .background(Color(nsColor: .underPageBackgroundColor))
        .border(Color(nsColor: .separatorColor))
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
        location = Gaps.locate(gap, textLines: lines,
                               ocrLines: session.ocrLines.map { (text: $0.text, box: $0.box) },
                               rows: rows)
        focusToken += 1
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
