import SwiftUI
import AppKit

/// The set's text as one document, with lines joined over all pages. Shown when the
/// "Document text" row above the page list is selected.
struct DocumentTextView: View {
    @ObservedObject var set: DocumentSet
    let onJoin: () -> Void

    @State private var draft = ""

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
                    DocumentEditor(text: $draft)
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

/// Plain-text editor for the document text. Page marker lines show as a grey, centred
/// "— Page 4 —" and can't be edited, so they stay intact.
struct DocumentEditor: NSViewRepresentable {
    @Binding var text: String

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: DocumentEditor
        var restyling = false

        init(_ parent: DocumentEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = DocumentEditor.stored(view.string)
            restyle(view)
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            let string = textView.string as NSString
            for content in DocumentEditor.markerLineRanges(in: string) {
                // The line and its line break: deleting the break would pull the next line into it.
                var marker = content
                if NSMaxRange(marker) < string.length { marker.length += 1 }
                // Any change touching a marker line (including typing at its start) is refused.
                if NSIntersectionRange(marker, range).length > 0
                    || (range.length == 0 && range.location >= marker.location && range.location < NSMaxRange(content)) {
                    NSSound.beep()
                    return false
                }
            }
            return true
        }

        func restyle(_ view: NSTextView) {
            guard !restyling, let storage = view.textStorage else { return }
            restyling = true
            defer { restyling = false }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes(DocumentEditor.bodyAttributes, range: full)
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
        let scroll = NSTextView.scrollableTextView()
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
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        if Self.stored(view.string) != text {
            view.string = Self.display(text)
            context.coordinator.restyle(view)
        }
    }
}
