import Foundation

/// Keeping the document text's views in step: the scan follows the page at the top of the
/// text, and the Markdown and its preview keep the same place when switching between them.
/// Offsets are UTF-16 offsets, as in `NSString`. Pure, unit tested.
enum ScrollSync {
    /// A place in the Markdown by line and column, the same in the stored text and in the
    /// editor's (whose page marker lines read differently, so offsets differ).
    struct SourcePoint: Equatable {
        var line: Int
        var column: Int
    }

    /// Source page `page` (1-based), and how far into its text (0 at its start, 1 at its end).
    struct PagePosition: Equatable {
        var page: Int
        var fraction: Double
    }

    /// A rendered block of the preview: its range in the Markdown and in the preview's text.
    struct Span: Equatable {
        var source: NSRange
        var preview: NSRange
    }

    /// What the scan follows: the text at the reading line, its page and how far into it,
    /// and where the reading line is in the text view (0 at the top, 1 at the bottom).
    struct Reading: Equatable {
        var position: PagePosition
        var snippet: String
        var line: Double
        /// How far into `snippet` (in characters, with a fraction) the reading line is: it
        /// goes on smoothly as the text scrolls through the snippet's line.
        var advance: Double = 0
        /// The image the reading line is on (its figure), and how far down it (0 its top,
        /// 1 its bottom): the scan goes through the image's area as the text scrolls past it.
        var figure: String? = nil
        var figurePassed: Double = 0
        /// The reading line's page, block by block, as the text view shows it
        /// (`PageMap`): the scan follows it through the page from its top to its bottom.
        /// Set with `following(_:)`, so the page is the map's.
        var map: PageMap? = nil

        /// This reading along `map`: on the map's page. (By its characters the reading line
        /// can already be on a page marker's line while by the blocks' tops it's still on the
        /// page before; the scan must not take one page's place for the other's.)
        func following(_ map: PageMap?) -> Reading {
            var reading = self
            reading.map = map
            if let map, map.page != position.page {
                reading.position = PagePosition(page: map.page, fraction: map.page < position.page ? 1 : 0)
            }
            return reading
        }
    }

    /// Where a block of the text starts on the scan: its text, found by its words (its first
    /// characters, and how far through the page they are), or an image's area.
    struct Anchor: Equatable {
        var snippet: String = ""
        var fraction: Double = 0
        var figure: String? = nil
        /// An edge of the page instead: 0 its top, 1 its bottom.
        var edge: Double? = nil

        static let pageTop = Anchor(edge: 0)
        static let pageBottom = Anchor(edge: 1)
    }

    /// The blocks of the Markdown as the editor shows it, for following it like the preview's
    /// rendered blocks (`Span`, the same range in both): a page marker line, an image tag line
    /// or a heading on its own, and runs of other lines up to a blank line.
    static func blocks(in text: NSString) -> [Span] {
        var blocks: [Span] = []
        var current: NSRange?
        func close() {
            if let range = current { blocks.append(Span(source: range, preview: range)) }
            current = nil
        }
        var start = 0
        while start < text.length {
            let line = text.lineRange(for: NSRange(location: start, length: 0))
            let content = text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
            let first = text.character(at: start)
            if content.isEmpty {
                close()
            } else if first == DocumentText.markerPrefixUnit || content.hasPrefix("#") || Markdown.figureID(inLine: content) != nil {
                close()
                blocks.append(Span(source: line, preview: line))
            } else if var range = current {
                range.length = NSMaxRange(line) - range.location
                current = range
            } else {
                current = line
            }
            start = NSMaxRange(line)
        }
        close()
        return blocks
    }

    /// A block's top in the text view (`y`, in points) and where it starts on the scan.
    struct Knot: Equatable {
        var y: Double
        var anchor: Anchor
    }

    /// The reading line's page in the text view: its top edge (at its page marker, or the top
    /// of the text), each block's top, and its bottom edge (at the next marker, or the end of
    /// the text), top-down; and where the reading line is (`y`, in the same points).
    struct PageMap: Equatable {
        var knots: [Knot]
        var y: Double
        /// The page (1-based) the map is of.
        var page: Int = 1
    }

    /// How much faster than on average over its page the scan may move through a part of the
    /// text: an image tag, one short line in the Markdown, covers a big area on the scan, so
    /// that area is spread over the text around it instead of racing past.
    static let maxScanSpeed = 3.5

    /// The scan places `ys` for text places `xs` (both increasing), changed so that between
    /// two places the scan moves at most `cap` times its average speed: where it would move
    /// faster, the excess goes to the nearest parts on either side with room for it, nearest
    /// first. The first and last places stay; the result is increasing too.
    static func rateLimited(xs: [Double], ys: [Double], cap: Double = maxScanSpeed) -> [Double] {
        guard xs.count == ys.count, xs.count > 2, let x0 = xs.first, let xn = xs.last, xn > x0,
              let y0 = ys.first, let yn = ys.last, yn > y0 else { return ys }
        let n = xs.count - 1
        let limit = cap * (yn - y0) / (xn - x0)
        var rise = (0..<n).map { max(ys[$0 + 1] - ys[$0], 0) }
        let room = (0..<n).map { (xs[$0 + 1] - xs[$0]) * limit }
        for i in 0..<n where rise[i] > room[i] {
            var excess = rise[i] - room[i]
            rise[i] = room[i]
            var distance = 1
            while excess > 1e-12, distance <= n {
                for j in [i - distance, i + distance] where j >= 0 && j < n {
                    let spare = room[j] - rise[j]
                    guard spare > 0 else { continue }
                    let moved = min(spare, excess)
                    rise[j] += moved
                    excess -= moved
                }
                distance += 1
            }
        }
        // Back to places, ending exactly where it did.
        var out = [y0]
        for r in rise { out.append(out.last! + r) }
        let total = out.last! - y0
        return out.map { total > 0 ? y0 + ($0 - y0) * (yn - y0) / total : $0 }
    }

    /// Where on the scan the reading line is along a page map: each knot's place on the scan
    /// (going on, never back), rate limited (`rateLimited`), and between knots in proportion.
    static func scanY(along map: PageMap, start: (Anchor) -> Double) -> Double {
        let knots = map.knots
        guard let first = knots.first, let last = knots.last else { return 0 }
        if knots.count == 1 || map.y <= first.y { return start(first.anchor) }
        var ys: [Double] = []
        for knot in knots { ys.append(max(start(knot.anchor), ys.last ?? 0)) }
        let xs = knots.map(\.y)
        let limited = rateLimited(xs: xs, ys: ys)
        if map.y >= last.y { return limited[limited.count - 1] }
        let i = (xs.lastIndex { $0 <= map.y } ?? 0)
        let width = xs[i + 1] - xs[i]
        let through = width > 0 ? (map.y - xs[i]) / width : 1
        return limited[i] + through * (limited[i + 1] - limited[i])
    }

    /// Where on the scan (normalized, 0 at the top) the reading line is. Along its page's
    /// blocks (`map`): going through a block, the scan goes evenly from where the block
    /// starts on the scan to where the next one does (an image's area, text found by its
    /// words, the page's edges), so a tall image moves it as much as its area, and the space
    /// between blocks moves it on too, at a limited speed (`rateLimited`). Without a map: on
    /// an image, through its area; else by the text (`scanY(snippet:...)`).
    static func scanY(following reading: Reading, figures: [Figure], lines: [TextLine]) -> Double {
        func area(_ id: String?) -> CGRect? {
            guard let id, let rect = figures.first(where: { $0.id == id })?.rect, rect.height > 0 else { return nil }
            return rect
        }
        func clamped(_ y: Double) -> Double { min(max(y, 0), 1) }
        func start(_ anchor: Anchor) -> Double {
            if let edge = anchor.edge { return edge }
            if let rect = area(anchor.figure) { return Double(rect.minY) }
            return scanY(snippet: anchor.snippet, fraction: anchor.fraction, lines: lines)
        }
        if let map = reading.map {
            return clamped(scanY(along: map, start: start))
        }
        if let rect = area(reading.figure) {
            return clamped(Double(rect.minY) + min(max(reading.figurePassed, 0), 1) * Double(rect.height))
        }
        return scanY(snippet: reading.snippet, advance: reading.advance, fraction: reading.position.fraction, lines: lines)
    }

    /// Where the eye reads: a third of the way down the visible text. Near the top or end of
    /// the document it slides to the top or bottom edge, over the first or last screenful of
    /// scrolling (or half the scrolling, for a short text), so that scrolled to the very top
    /// it is the top edge and scrolled to the end the bottom edge, and every line of the text
    /// passes under it. Returns the line's place in the visible height, 0 at the top.
    static let readingLineBase = 1.0 / 3

    static func readingLine(scrollOffset: Double, contentHeight: Double, visibleHeight: Double,
                            base: Double = readingLineBase) -> Double {
        let range = contentHeight - visibleHeight
        guard range > 0, visibleHeight > 0 else { return base }
        let scrolled = min(max(scrollOffset, 0), range)
        let ramp = min(visibleHeight, range / 2)
        let left = range - scrolled
        if scrolled < ramp { return base * scrolled / ramp }
        if left < ramp { return 1 - (1 - base) * left / ramp }
        return base
    }

    // MARK: Images in the preview

    /// Where each figure's image is in the preview's text (its attachment character).
    static func figureRanges(in preview: NSAttributedString) -> [String: NSRange] {
        var ranges: [String: NSRange] = [:]
        preview.enumerateAttribute(RichExport.figureIDKey, in: NSRange(location: 0, length: preview.length)) { value, range, _ in
            if let id = value as? String, ranges[id] == nil { ranges[id] = range }
        }
        return ranges
    }

    /// The clip origin that brings `target` into view by moving the page only (never zooming):
    /// as little as needed, centring an axis the area fits in and showing its start on one it
    /// doesn't. Nil when it already shows whole.
    static func panRevealing(_ target: CGRect, visible: CGRect, margin: CGFloat = 12) -> CGPoint? {
        if visible.contains(target) { return nil }
        func axis(_ minT: CGFloat, _ maxT: CGFloat, _ minV: CGFloat, _ size: CGFloat) -> CGFloat {
            if maxT - minT + 2 * margin > size { return minT - margin }
            if minT - margin < minV { return minT - margin }
            if maxT + margin > minV + size { return maxT + margin - size }
            return minV
        }
        return CGPoint(x: axis(target.minX, target.maxX, visible.minX, visible.width),
                       y: axis(target.minY, target.maxY, visible.minY, visible.height))
    }

    /// The scroll offset that shows `rect` whole, moving as little as needed (nil when it
    /// already shows whole); a rect taller than the view shows from its top.
    static func offsetRevealing(_ rect: CGRect, visible: CGRect, margin: CGFloat = 12) -> CGFloat? {
        let wanted = rect.insetBy(dx: 0, dy: -margin)
        if visible.minY <= rect.minY && rect.maxY <= visible.maxY { return nil }
        if wanted.height >= visible.height || wanted.minY < visible.minY { return wanted.minY }
        return wanted.maxY - visible.height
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

    // MARK: Pages

    /// The page whose text has `offset`: the last page marker line at or before it (page 1
    /// before any marker), and how far `offset` is between that marker and the next one, by
    /// characters. Works on the stored text and on the editor's alike.
    static func pagePosition(at offset: Int, in text: NSString) -> PagePosition {
        var page = 1
        var bodyStart = 0
        var bodyEnd = text.length
        var start = 0
        while start < text.length {
            let line = text.lineRange(for: NSRange(location: start, length: 0))
            if text.character(at: start) == DocumentText.markerPrefixUnit {
                if start <= offset {
                    let content = text.substring(with: line).trimmingCharacters(in: .newlines)
                    page = DocumentText.page(ofMarkerLine: content) ?? page
                    bodyStart = NSMaxRange(line)
                } else {
                    bodyEnd = start
                    break
                }
            }
            start = NSMaxRange(line)
        }
        let length = bodyEnd - bodyStart
        guard length > 0 else { return PagePosition(page: page, fraction: 0) }
        let fraction = Double(offset - bodyStart) / Double(length)
        return PagePosition(page: page, fraction: min(max(fraction, 0), 1))
    }

    /// The cursor after the editor's text was set from outside (which leaves it at the end):
    /// at the start when opening, else where it was, within the new text.
    static func cursorAfterReplacingText(selection: NSRange, length: Int, opening: Bool) -> NSRange {
        guard !opening, selection.location != NSNotFound else { return NSRange(location: 0, length: 0) }
        return NSRange(location: min(max(selection.location, 0), length), length: 0)
    }

    /// Where the eye reads at `offset`: `pagePosition`, except that scrolled to the very top
    /// it is always the start of page 1, even when the text starts with a page marker.
    static func readingPosition(at offset: Int, in text: NSString, atTop: Bool) -> PagePosition {
        atTop ? PagePosition(page: 1, fraction: 0) : pagePosition(at: offset, in: text)
    }

    /// Up to 300 characters of `text` from `index` on (a whole line of text and more),
    /// ending at the end of the paragraph.
    static func snippet(in text: NSString, at index: Int) -> String {
        let index = min(max(index, 0), text.length)
        var range = NSRange(location: index, length: min(300, text.length - index))
        let lineBreak = text.rangeOfCharacter(from: .newlines, range: range)
        if lineBreak.location != NSNotFound { range.length = lineBreak.location - index }
        return text.substring(with: range)
    }

    /// How far from where the fraction puts it a shorter match may be on the scan: short
    /// runs of letters recur on a page, so one far off is more likely other text.
    static let shortMatchReach = 0.12

    /// Where on the scan (normalized, 0 at the top) the text `snippet` is, `advance`
    /// characters into it, the text `fraction` of the way through the page: found by the
    /// snippet's words on the recognized lines (the place nearest the fraction if they're on
    /// several), and from there as many letters on, between the lines' tops; else by the
    /// fraction alone. A short snippet's match counts only near where the fraction puts it.
    /// As the reading line moves smoothly through the text, so does this, from line to line.
    static func scanY(snippet: String, advance: Double = 0, fraction: Double, lines: [TextLine]) -> Double {
        let estimate = scanY(fraction: fraction, lines: lines)
        // Letters and digits only, so line breaks, hyphenation and Markdown don't matter.
        func isLetter(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        func letters(_ s: String) -> [Character] { s.lowercased().filter(isLetter) }
        var text: [Character] = []
        var lineOf: [Int] = []
        var lineStart: [Int] = []
        for (index, line) in lines.enumerated() {
            let l = letters(line.text)
            lineStart.append(text.count)
            text += l
            lineOf += Array(repeating: index, count: l.count)
        }
        func top(_ index: Int) -> Double { 1 - Double(lines[index].box.maxY) }
        /// Letter `q` (with a fraction) on the scan: between its line's top and the next one's.
        func y(atLetter q: Double) -> Double {
            let q = min(max(q, 0), Double(max(text.count - 1, 0)))
            let i = lineOf[Int(q)]
            let count = Double(max(letters(lines[i].text).count, 1))
            let within = min(max((q - Double(lineStart[i])) / count, 0), 1)
            let next = i + 1 < lines.count ? top(i + 1) : 1 - Double(lines[i].box.minY)
            return top(i) + within * (next - top(i))
        }
        let wanted = letters(snippet)
        // The letters before the reading line's place in the snippet.
        let characters = Array(snippet)
        let whole = min(max(Int(advance), 0), characters.count)
        var passed = Double(characters[..<whole].filter(isLetter).count)
        if whole < characters.count, isLetter(characters[whole]) { passed += advance - Double(whole) }
        for length in [24, 16, 10] where wanted.count >= length {
            let needle = Array(wanted.prefix(length))
            var best: (start: Int, y: Double)?
            var start = 0
            while start + length <= text.count {
                if text[start] == needle[0], Array(text[start..<start + length]) == needle {
                    let y = top(lineOf[start])
                    let near = length == 24 || abs(y - estimate) <= shortMatchReach
                    if near, best.map({ abs(y - estimate) < abs($0.y - estimate) }) ?? true { best = (start, y) }
                }
                start += 1
            }
            if let best { return min(max(y(atLetter: Double(best.start) + passed), 0), 1) }
        }
        return estimate
    }

    /// Where on the scan (normalized, 0 at the top) the text `fraction` of the way through a
    /// page is: through the recognized lines, by their characters, so margins and big
    /// letters count as they are on paper. Without lines, the same fraction of the page.
    static func scanY(fraction: Double, lines: [TextLine]) -> Double {
        let f = min(max(fraction, 0), 1)
        let weighted = lines.map { (top: 1 - Double($0.box.maxY), bottom: 1 - Double($0.box.minY), weight: Double(max($0.text.count, 1))) }
        let total = weighted.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return f }
        let target = f * total
        var sum = 0.0
        for line in weighted {
            if sum + line.weight >= target {
                let within = (target - sum) / line.weight
                return min(max(line.top + within * (line.bottom - line.top), 0), 1)
            }
            sum += line.weight
        }
        return min(max(weighted.last!.bottom, 0), 1)
    }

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
