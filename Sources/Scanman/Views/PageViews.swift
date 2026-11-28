import SwiftUI
import AppKit

struct PageRow: View {
    let number: Int
    let page: Page
    let imageURL: URL
    let isAnalyzing: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.title3.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
            Thumbnail(url: imageURL, version: page.imageVersion, maxPixel: 160)
                .frame(width: 56, height: 72)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    StatusLabel(page: page, isAnalyzing: isAnalyzing)
                    if page.aiText != nil {
                        Image(systemName: "sparkles")
                            .font(.caption)
                            .foregroundStyle(.purple)
                            .help("AI transcription available")
                    }
                }
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }

    private var snippet: String {
        let text = page.finalText.replacingOccurrences(of: "\n", with: " ")
        return text.isEmpty ? " " : text
    }
}

struct StatusLabel: View {
    let page: Page
    let isAnalyzing: Bool

    var body: some View {
        if isAnalyzing {
            Label("Checking…", systemImage: "hourglass").foregroundStyle(.secondary).font(.caption)
        } else if let check = page.check {
            switch check.worst {
            case .ok where check.dismissedCount > 0:
                Label("Checked by you", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
            case .ok:
                Label("Looks complete", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
            case .warning:
                Label("Check this page", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
            case .error:
                Label("May be cut off", systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.caption)
            }
        } else {
            Label("Not checked", systemImage: "circle.dashed").foregroundStyle(.secondary).font(.caption)
        }
    }
}

struct Thumbnail: View {
    let url: URL
    let version: Int
    let maxPixel: Int
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .shadow(radius: 1)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: "\(url.path)#\(version)") {
            let url = url, version = version, maxPixel = maxPixel
            image = await Task.detached {
                ThumbnailCache.shared.image(for: url, version: version, maxPixel: maxPixel)
            }.value
        }
    }
}

struct PageDetailView: View {
    @ObservedObject var set: DocumentSet
    let pageID: UUID
    let onRescan: () -> Void
    let onReanalyze: () -> Void
    let onImproveWithAI: () -> Void

    @State private var draft = ""
    @State private var showTextBoxes = false
    @State private var textMode: TextMode = .yours
    @State private var showDismissed = false
    @State private var gapFilling: GapFillSession?
    @State private var joiningLines = false
    @State private var fillGapsAfterJoinSheet = false

    private enum TextMode: Hashable { case yours, compare }

    private var page: Page? { self.set.page(pageID) }
    private var number: Int { (self.set.pages.firstIndex { $0.id == pageID } ?? 0) + 1 }

    var body: some View {
        if let page {
            VSplitView {
                preview(page)
                    .frame(minHeight: 280, maxHeight: .infinity)
                bottomPanel(page)
                    .frame(minHeight: 200, idealHeight: 260)
            }
            .onAppear { draft = page.finalText }
            .onChange(of: page.finalText) { oldValue, newValue in
                draft = Page.draft(draft, afterFinalTextChangedFrom: oldValue, to: newValue)
            }
            // Keep typed text when the page is left without pressing Save Text: another page is
            // selected (also after a new scan or import), another set is opened, or the window closes.
            .onDisappear(perform: saveDraft)
            .sheet(isPresented: $joiningLines, onDismiss: {
                if fillGapsAfterJoinSheet, let page = self.set.page(pageID) {
                    fillGapsAfterJoinSheet = false
                    openGapFiller(page)
                }
            }) {
                ReflowSheet(text: draft, language: self.set.ocrLanguage) { result in
                    set.applyReflow(result, original: draft, for: pageID)
                    draft = result
                } onFillGapsFirst: {
                    // Opened from onDismiss, once this sheet has gone.
                    fillGapsAfterJoinSheet = true
                }
            }
            .sheet(item: $gapFilling) { session in
                GapFillerSheet(session: session) { filled in
                    draft = filled
                    if let page = self.set.page(pageID) {
                        set.setEditedText(page.editedText(forDraft: filled), for: page.id)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                saveDraft()
            }
            .onChange(of: page.aiText) { _, newValue in
                if newValue == nil { textMode = .yours }
            }
        }
    }

    /// Saves the draft if it differs from the page's current text. Same rule as Save Text.
    private func saveDraft() {
        guard let page = self.set.page(pageID), draft != page.finalText,
              // The set may have just been moved to the Trash; don't recreate its folder.
              FileManager.default.fileExists(atPath: self.set.manifestURL.path)
        else { return }
        set.setEditedText(page.editedText(forDraft: draft), for: page.id)
    }

    // MARK: Preview with check overlay

    private func preview(_ page: Page) -> some View {
        let url = set.url(for: page)
        return ZStack {
            Color(nsColor: .underPageBackgroundColor)
            PreviewImage(url: url, version: page.imageVersion) { size in
                overlay(page, size: size)
            }
            .padding(16)
        }
        .overlay(alignment: .topTrailing) {
            HStack {
                Toggle("Show text areas", isOn: $showTextBoxes)
                    .toggleStyle(.checkbox)
                    .disabled(page.ocrLines?.isEmpty ?? true)
            }
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .padding(10)
        }
    }

    @ViewBuilder
    private func overlay(_ page: Page, size: CGSize) -> some View {
        let edges = page.check?.flaggedEdges ?? []
        let thickness: CGFloat = 6
        ZStack(alignment: .topLeading) {
            if showTextBoxes, let lines = page.ocrLines {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    let r = viewRect(line.box, in: size)
                    Rectangle()
                        .stroke(Color.accentColor.opacity(0.8), lineWidth: 1)
                        .background(Color.accentColor.opacity(0.08))
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
            }
            if let outline = page.check?.paperOutline, outline.count == 4 {
                Path { p in
                    let pts = outline.map { CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }
                    p.addLines(pts)
                    p.closeSubpath()
                }
                .stroke(Color.green.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
            let color = (page.check?.worst == .error ? Color.red : Color.orange).opacity(0.75)
            if edges.contains(.top) {
                color.frame(width: size.width, height: thickness)
            }
            if edges.contains(.bottom) {
                color.frame(width: size.width, height: thickness).offset(y: size.height - thickness)
            }
            if edges.contains(.left) {
                color.frame(width: thickness, height: size.height)
            }
            if edges.contains(.right) {
                color.frame(width: thickness, height: size.height).offset(x: size.width - thickness)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// Vision's normalized, bottom-left rect to a top-left rect in view points.
    private func viewRect(_ box: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width,
               y: (1 - box.maxY) * size.height,
               width: box.width * size.width,
               height: box.height * size.height)
    }

    // MARK: Check result and text

    private func bottomPanel(_ page: Page) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Page \(number)").font(.headline)
                StatusLabel(page: page, isAnalyzing: set.analyzing.contains(page.id))
                if let check = page.check, !check.issues.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(check.issues.enumerated()), id: \.offset) { index, issue in
                                if !issue.dismissed || showDismissed {
                                    issueRow(issue, index: index, page: page)
                                }
                            }
                            if check.activeIssues.isEmpty {
                                Text("No open warnings.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            if check.dismissedCount > 0 {
                                Button(showDismissed ? String(localized: "Hide dismissed warnings") : dismissedSummary(check.dismissedCount)) {
                                    showDismissed.toggle()
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }
                        }
                    }
                } else if page.check != nil {
                    Text("No text or ink touches the edges of the scan.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                // One button per row, full width, so long labels (e.g. in Finnish) aren't cut.
                VStack(alignment: .leading, spacing: 6) {
                    Button(action: onRescan) {
                        Label("Rescan", systemImage: "scanner")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(action: onReanalyze) {
                        Label("Read Again", systemImage: "text.viewfinder")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(set.analyzing.contains(page.id))
                    Button(action: onImproveWithAI) {
                        Group {
                            if set.improving.contains(page.id) {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Improving…")
                                }
                            } else {
                                Label("Improve with AI", systemImage: "sparkles")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(set.improving.contains(page.id) || set.analyzing.contains(page.id))
                    .help("Send this page image to Claude to read the text, for example handwriting")
                }
            }
            .padding(12)
            .frame(width: 260, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if let aiText = page.aiText {
                    Picker("", selection: $textMode) {
                        Text("Your text").tag(TextMode.yours)
                        Text("Compare with AI").tag(TextMode.compare)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    if textMode == .compare {
                        compareView(page, aiText: aiText)
                    } else {
                        textEditor(page)
                    }
                } else {
                    textEditor(page)
                }
            }
            .padding(12)
        }
    }

    private func openGapFiller(_ page: Page) {
        gapFilling = GapFillSession(text: draft, ocrLines: page.ocrLines ?? [], imageURL: set.url(for: page))
    }

    private func issueRow(_ issue: PageCheck.Issue, index: Int, page: Page) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Label(issue.displayMessage, systemImage: issue.severity == .error ? "xmark.octagon" : "exclamationmark.triangle")
                .foregroundStyle(issue.dismissed ? Color.secondary : (issue.severity == .error ? Color.red : Color.orange))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if issue.dismissed {
                Button {
                    set.setIssueDismissed(false, page: page.id, issue: index)
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle")
                }
                .buttonStyle(.borderless)
                .help("Restore this warning")
            } else {
                Button {
                    set.setIssueDismissed(true, page: page.id, issue: index)
                } label: {
                    Image(systemName: "checkmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Dismiss: I've checked this and it's fine")
            }
        }
    }

    private func dismissedSummary(_ count: Int) -> String {
        count == 1 ? String(localized: "1 dismissed warning – Show") : String(localized: "\(count) dismissed warnings – Show")
    }

    @ViewBuilder
    private func textEditor(_ page: Page) -> some View {
        HStack {
            Text("Text").font(.headline)
            if page.isReflowed {
                Text("lines joined").font(.caption).foregroundStyle(.secondary)
            } else if page.editedText != nil {
                Text("edited by you").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Save Text") {
                set.setEditedText(page.editedText(forDraft: draft), for: page.id)
            }
            .controlSize(.small)
            .disabled(draft == page.finalText)
        }
        HStack(spacing: 6) {
            if page.editedText != nil {
                Button("Use Recognized Text") {
                    set.setEditedText(nil, for: page.id)
                    draft = page.recognizedText
                }
            }
            let gaps = Gaps.count(in: draft)
            if page.isReflowed {
                if gaps > 0 {
                    Button("Fill Gaps (\(gaps))") {}
                        .disabled(true)
                        .help("Gap filling isn't available after joining lines. Use Undo Join Lines to fill gaps.")
                }
                Button("Undo Join Lines") {
                    set.undoReflow(for: page.id)
                    if let original = self.set.page(page.id)?.finalText { draft = original }
                }
                .help("Bring back the line breaks of the paper. Edits made after joining are lost.")
            } else {
                if gaps > 0 {
                    Button("Fill Gaps (\(gaps))") { openGapFiller(page) }
                        .help("Fill in the words marked [?], with the matching part of the scan shown")
                }
                Button("Join Lines") { joiningLines = true }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Join the lines into paragraphs and remove hyphenation at line ends")
            }
            Spacer()
        }
        .controlSize(.small)
        TextEditor(text: $draft)
            .font(.body)
            .scrollContentBackground(.hidden)
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
    }

    /// Current text and Claude's text side by side, read-only. The user decides which to keep.
    @ViewBuilder
    private func compareView(_ page: Page, aiText: String) -> some View {
        HStack {
            Spacer()
            Button("Use AI Text") {
                set.setEditedText(aiText, for: page.id, leavingJoinedLines: true)
                draft = aiText
                textMode = .yours
            }
            .controlSize(.small)
            .disabled(page.finalText == aiText)
            .help("Replace this page's text with Claude's transcription. You can still edit it afterwards.")
            let gaps = Gaps.count(in: aiText)
            if gaps > 0 {
                Button("Fill Gaps (\(gaps))") {
                    set.setEditedText(aiText, for: page.id, leavingJoinedLines: true)
                    draft = aiText
                    textMode = .yours
                    gapFilling = GapFillSession(text: aiText, ocrLines: page.ocrLines ?? [], imageURL: set.url(for: page))
                }
                .controlSize(.small)
                .help("Use the AI text, then fill in the words it marked [?]")
            }
        }
        HStack(alignment: .top, spacing: 8) {
            readOnlyText(title: page.editedText != nil ? String(localized: "Your text") : String(localized: "Recognized text"), text: page.finalText)
            readOnlyText(title: String(localized: "AI text"), text: aiText)
        }
    }

    private func readOnlyText(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(text.isEmpty ? " " : text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(6)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shows the page image fitted to the space and hands the overlay the image's displayed size.
private struct PreviewImage<Overlay: View>: View {
    let url: URL
    let version: Int
    @ViewBuilder let overlay: (CGSize) -> Overlay
    @State private var image: NSImage?

    var body: some View {
        GeometryReader { geo in
            if let image {
                let size = fittedSize(image.size, in: geo.size)
                Image(nsImage: image)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .shadow(radius: 3)
                    .overlay { overlay(size) }
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                ProgressView().frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .task(id: "\(url.path)#\(version)") {
            let url = url, version = version
            image = await Task.detached {
                ThumbnailCache.shared.image(for: url, version: version, maxPixel: 2000)
            }.value
        }
    }

    private func fittedSize(_ image: CGSize, in box: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return .zero }
        let scale = min(box.width / image.width, box.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}
