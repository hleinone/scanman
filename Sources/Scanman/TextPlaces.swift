import Foundation

/// Places in the document text that its views share: by line and column (the same in the
/// stored text and in the editor's, whose page marker lines read differently), and between
/// the Markdown and its rendered preview, block by block. Offsets are UTF-16 offsets, as in
/// `NSString`. Pure, unit tested.
enum TextPlaces {
    /// A place in the Markdown by line and column, the same in the stored text and in the
    /// editor's (whose page marker lines read differently, so offsets differ).
    struct SourcePoint: Equatable {
        var line: Int
        var column: Int
    }

    /// A rendered block of the preview: its range in the Markdown and in the preview's text.
    struct Span: Equatable {
        var source: NSRange
        var preview: NSRange
    }

    // MARK: Lines and columns

    static func point(at offset: Int, in text: NSString) -> SourcePoint {
        let offset = min(max(offset, 0), text.length)
        var line = 0
        var start = 0
        while start < text.length {
            let range = text.lineRange(for: NSRange(location: start, length: 0))
            if offset < NSMaxRange(range) { break }
            if NSMaxRange(range) == text.length, !isLineBreak(text.character(at: text.length - 1)) { break }
            // The very end of text that ends with a line break is on the (empty) next line.
            line += 1
            start = NSMaxRange(range)
        }
        return SourcePoint(line: line, column: offset - start)
    }

    /// The offset of `point`, its column kept within its line.
    static func offset(of point: SourcePoint, in text: NSString) -> Int {
        var start = 0
        for _ in 0..<max(point.line, 0) {
            guard start < text.length else { return text.length }
            start = NSMaxRange(text.lineRange(for: NSRange(location: start, length: 0)))
        }
        guard start < text.length else { return text.length }
        var content = text.lineRange(for: NSRange(location: start, length: 0))
        while content.length > 0, isLineBreak(text.character(at: NSMaxRange(content) - 1)) { content.length -= 1 }
        return start + min(max(point.column, 0), content.length)
    }

    private static func isLineBreak(_ c: unichar) -> Bool { c == 0x0A || c == 0x0D || c == 0x2028 || c == 0x2029 }

    // MARK: Markdown and preview

    /// The preview's blocks, from the source ranges `RichExport.attributed` marks them with.
    static func spans(in preview: NSAttributedString) -> [Span] {
        var spans: [Span] = []
        preview.enumerateAttribute(RichExport.sourceRangeKey, in: NSRange(location: 0, length: preview.length)) { value, range, _ in
            guard let source = (value as? NSValue)?.rangeValue else { return }
            // A block's text can come in several runs (an image, a table's cells).
            if let last = spans.last, last.source == source, NSMaxRange(last.preview) == range.location {
                spans[spans.count - 1].preview.length += range.length
            } else {
                spans.append(Span(source: source, preview: range))
            }
        }
        return spans
    }

    /// Where the Markdown at `offset` is in the preview: in its block, as far in as it is in
    /// the block's source. Between blocks (blank lines), the start of the next block.
    static func previewOffset(forSource offset: Int, spans: [Span]) -> Int {
        guard let first = spans.first else { return 0 }
        if offset < first.source.location { return first.preview.location }
        for (index, span) in spans.enumerated() {
            if offset <= NSMaxRange(span.source) || index == spans.count - 1 {
                if offset > NSMaxRange(span.source) { return NSMaxRange(span.preview) }
                return interpolate(offset, from: span.source, to: span.preview)
            }
            if offset < spans[index + 1].source.location { return spans[index + 1].preview.location }
        }
        return 0
    }

    /// Where the preview's text at `offset` comes from in the Markdown.
    static func sourceOffset(forPreview offset: Int, spans: [Span]) -> Int {
        guard let first = spans.first else { return 0 }
        if offset < first.preview.location { return first.source.location }
        let span = spans.last { $0.preview.location <= offset } ?? first
        return interpolate(offset, from: span.preview, to: span.source)
    }

    private static func interpolate(_ offset: Int, from a: NSRange, to b: NSRange) -> Int {
        guard a.length > 0 else { return b.location }
        let fraction = min(max(Double(offset - a.location) / Double(a.length), 0), 1)
        return b.location + Int((fraction * Double(b.length)).rounded(.down))
    }
}
