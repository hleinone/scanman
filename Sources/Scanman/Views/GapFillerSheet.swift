import SwiftUI
import AppKit

/// One pass of filling the "[?]" gaps in a page's text.
struct GapFillSession: Identifiable {
    let id = UUID()
    let text: String
    let gaps: [Gaps.Gap]
    let locations: [Gaps.Location]
    let imageURL: URL

    init(text: String, ocrLines: [TextLine], imageURL: URL) {
        self.text = text
        self.imageURL = imageURL
        gaps = Gaps.find(in: text)
        let textLines = Gaps.lines(of: text)
        let ocr = ocrLines.map { (text: $0.text, box: $0.box) }
        locations = gaps.map { Gaps.locate($0, textLines: textLines, ocrLines: ocr) }
    }
}

/// Steps through the gaps one at a time: the place on the scan, the line with the gap,
/// and a field for the missing word. Done returns the filled text; Cancel discards it.
struct GapFillerSheet: View {
    let session: GapFillSession
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var current = 0
    @State private var answers: [String]
    @State private var page: CGImage?
    @State private var zoom: CGFloat = 1
    @State private var pinchStart: CGFloat?
    @State private var wholePage = false
    @FocusState private var fieldFocused: Bool

    init(session: GapFillSession, onDone: @escaping (String) -> Void) {
        self.session = session
        self.onDone = onDone
        _answers = State(initialValue: Array(repeating: "", count: session.gaps.count))
    }

    private var gap: Gaps.Gap { session.gaps[current] }
    private var location: Gaps.Location { session.locations[current] }
    private var isLast: Bool { current == session.gaps.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Fill Gaps").font(.headline)
                Spacer()
                Text("Gap \(current + 1) of \(session.gaps.count)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            imageArea

            HStack {
                if location.isApproximate {
                    Label("Approximate location", systemImage: "questionmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("This line couldn't be matched to the recognized text on the scan, so its place is estimated.")
                }
                Spacer()
                Toggle("Whole page", isOn: $wholePage)
                    .toggleStyle(.checkbox)
                Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
                Slider(value: $zoom, in: 1...4)
                    .frame(width: 140)
                    .help("Zoom")
                Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
            }

            context
                .frame(maxWidth: .infinity, alignment: .leading)

            TextField("Missing text", text: $answers[current], prompt: Text("Type what the scan says"))
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onSubmit(next)

            HStack {
                Button {
                    go(to: current - 1)
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                }
                .disabled(current == 0)
                Button("Leave as [?]") {
                    answers[current] = ""
                    next()
                }
                .help("Keep the [?] mark for this gap and go to the next one")
                Button {
                    go(to: current + 1)
                } label: {
                    Label("Next", systemImage: "chevron.right")
                }
                .disabled(isLast)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Done") {
                    onDone(Gaps.fill(session.text, with: answers))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 720)
        .task {
            let url = session.imageURL
            page = await Task.detached { try? ImageFiles.load(url) }.value
        }
        .onAppear { fieldFocused = true }
    }

    // MARK: Image

    private var imageArea: some View {
        GeometryReader { geo in
            ScrollView([.horizontal, .vertical]) {
                if let page {
                    let region = wholePage ? CGRect(x: 0, y: 0, width: 1, height: 1) : location.crop
                    if let cropped = Self.crop(page, to: region) {
                        let base = Self.fit(CGSize(width: cropped.width, height: cropped.height), in: geo.size)
                        let size = CGSize(width: base.width * zoom, height: base.height * zoom)
                        Image(nsImage: NSImage(cgImage: cropped, size: .zero))
                            .resizable()
                            .frame(width: size.width, height: size.height)
                            .overlay(alignment: .topLeading) {
                                highlight(in: region, size: size)
                            }
                            .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                    }
                } else {
                    ProgressView().frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .background(Color(nsColor: .underPageBackgroundColor))
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        if pinchStart == nil { pinchStart = zoom }
                        zoom = min(4, max(1, (pinchStart ?? 1) * value.magnification))
                    }
                    .onEnded { _ in pinchStart = nil }
            )
        }
        .frame(height: 300)
        .border(Color(nsColor: .separatorColor))
    }

    /// The estimated gap spot, in the coordinates of the shown region.
    private func highlight(in region: CGRect, size: CGSize) -> some View {
        let h = location.highlight
        let x = (h.minX - region.minX) / region.width * size.width
        let y = (region.maxY - h.maxY) / region.height * size.height
        return RoundedRectangle(cornerRadius: 3)
            .stroke(Color.accentColor, lineWidth: 2)
            .background(Color.accentColor.opacity(0.15))
            .frame(width: max(h.width / region.width * size.width, 8),
                   height: max(h.height / region.height * size.height, 8))
            .offset(x: x, y: y)
            .allowsHitTesting(false)
    }

    /// Crops a normalized, bottom-left-origin region out of the image.
    static func crop(_ image: CGImage, to region: CGRect) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let rect = CGRect(x: region.minX * w, y: (1 - region.maxY) * h,
                          width: region.width * w, height: region.height * h).integral
        return image.cropping(to: rect)
    }

    private static func fit(_ image: CGSize, in box: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let scale = min(box.width / image.width, box.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    // MARK: Text around the gap

    private var context: some View {
        let lines = Gaps.lines(of: session.text)
        let before = gap.lineIndex > 0 ? lines[gap.lineIndex - 1] : nil
        let after = gap.lineIndex + 1 < lines.count ? lines[gap.lineIndex + 1] : nil
        return VStack(alignment: .leading, spacing: 2) {
            if let before, !before.isEmpty {
                Text(verbatim: before).foregroundStyle(.secondary)
            }
            Text(highlightedLine)
            if let after, !after.isEmpty {
                Text(verbatim: after).foregroundStyle(.secondary)
            }
        }
        .font(.body)
        .lineLimit(2)
        .textSelection(.enabled)
        .padding(8)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }

    /// The gap's line with this gap marked, and earlier answers on the same line filled in.
    private var highlightedLine: AttributedString {
        let sameLine = session.gaps.filter { $0.lineIndex == gap.lineIndex }
        let parts = gap.line.components(separatedBy: Gaps.marker)
        var result = AttributedString(parts[0])
        for (i, part) in parts.dropFirst().enumerated() {
            let g = sameLine[i]
            let typed = answers[g.number].trimmingCharacters(in: .whitespaces)
            var piece = AttributedString(typed.isEmpty ? Gaps.marker : typed)
            if g.number == current {
                piece.backgroundColor = .accentColor.opacity(0.3)
                piece.font = .body.bold()
            }
            result += piece + AttributedString(part)
        }
        return result
    }

    // MARK: Navigation

    private func next() {
        if isLast {
            fieldFocused = true
        } else {
            go(to: current + 1)
        }
    }

    private func go(to index: Int) {
        guard session.gaps.indices.contains(index) else { return }
        current = index
        fieldFocused = true
    }
}
