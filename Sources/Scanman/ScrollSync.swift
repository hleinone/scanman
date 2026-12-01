import Foundation

/// The scan following the document text: where on the page's scan the text at the reading
/// line is. Offsets are UTF-16 offsets, as in `NSString`. Pure, unit tested. (Places in the
/// text by line and column, and between the Markdown and its preview, are `TextPlaces`.)
///
/// The pipeline, from a scroll of the text (or a click in it) to the scan's place:
/// 1. The reading line (`readingLine`): a third of the way down the visible text, sliding to
///    the top or bottom edge over the first and last screenful, so every line passes under it.
/// 2. The follow point there (`NSTextView.followPoint`): its page and how far into it
///    (`pagePosition`), and the page's map (`NSTextView.pageMap`): the page's top edge, each
///    block's top (`blocks(in:)`, or the preview's rendered blocks) with where it starts on
///    the scan (`Anchor`: text found by its words, an image's area), and the bottom edge.
/// 3. `FollowPoint.following(_:)`: the point is on its map's page, even where its characters
///    already are on the next page's marker line.
/// 4. `DocumentViewSync.textScrolled`: within the page at once; to another page once the
///    scrolling settles (`pageChangeDelay`, at most `pageChangeMaxDelay`), or at once when the
///    reading line had reached the page's edge (`edgeReach`).
/// 5. `scanY(following:figures:lines:)` along the map (`scanY(along:start:)`): each knot's
///    place on the scan, never going back (monotonic), then speed-limited (`rateLimited`),
///    and between knots in proportion.
/// 6. The scan view (`ZoomableImageView`): on another page, placed at once at its top (going
///    forward) or bottom (going back) at the same zoom (`ScanPlacement`); then, never against
///    the scrolling's direction (`ScanFollow.offset`), eased to the place (`ScanFollow.eased`).
enum ScrollSync {
    /// Source page `page` (1-based), and how far into its text (0 at its start, 1 at its end).
    struct PagePosition: Equatable {
        var page: Int
        var fraction: Double
    }

    /// What the scan follows: the reading line's page and how far into it, where the reading
    /// line is in the text view (0 at the top, 1 at the bottom), and its page block by block
    /// as the text view shows it (`PageMap`; nil only for an empty text): the scan follows it
    /// through the page from its top to its bottom.
    struct FollowPoint: Equatable {
        var position: PagePosition
        var line: Double
        /// Set with `following(_:)`, so the page is the map's.
        var map: PageMap? = nil

        /// This point along `map`: on the map's page. (By its characters the reading line can
        /// already be on a page marker's line while by the blocks' tops it's still on the page
        /// before; the scan must not take one page's place for the other's.)
        func following(_ map: PageMap?) -> FollowPoint {
            var point = self
            point.map = map
            if let map, map.page != position.page {
                point.position = PagePosition(page: map.page, fraction: map.page < position.page ? 1 : 0)
            }
            return point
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
    /// rendered blocks (`TextPlaces.Span`, the same range in both): a page marker line, an
    /// image tag line or a heading on its own, and runs of other lines up to a blank line.
    static func blocks(in text: NSString) -> [TextPlaces.Span] {
        var blocks: [TextPlaces.Span] = []
        var current: NSRange?
        func close() {
            if let range = current { blocks.append(.init(source: range, preview: range)) }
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
                blocks.append(.init(source: line, preview: line))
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

    /// A block of the text for following it: its ranges, its page, whether it's the page's
    /// marker line, and where it starts on the scan. Found for the whole text at once
    /// (`followBlocks`), when the text changes, not on every scroll.
    struct FollowBlock: Equatable {
        var span: TextPlaces.Span
        var page: Int
        var isMarker: Bool
        var anchor: Anchor
    }

    /// The blocks (`spans`: their ranges in `source`, the stored text, and in `shown`, the
    /// view's text) with their pages and anchors, in one pass over the text: the text found
    /// by its words is the block's start in `shown`, how far through its page by `source`;
    /// `figure` tells the image a block is, by its first character in `shown`.
    static func followBlocks(_ spans: [TextPlaces.Span], source: NSString, shown: NSString,
                             figure: (Int) -> String?) -> [FollowBlock] {
        let pages = PageIndex(source)
        return spans.map { span in
            let location = span.source.location
            let position = pages.position(at: location)
            return FollowBlock(span: span, page: position.page,
                               isMarker: location < source.length && source.character(at: location) == DocumentText.markerPrefixUnit,
                               anchor: Anchor(snippet: snippet(in: shown, at: span.preview.location),
                                              fraction: position.fraction, figure: figure(span.preview.location)))
        }
    }

    /// The page map at `y` (in the text view's points, as `tops`, each block's top, which
    /// never go up): the page of the block last at or above `y` (found by halving), from its
    /// marker's top (or `textTop`) through its blocks' tops to the next marker's top (or
    /// `textBottom`).
    static func pageMap(at y: Double, blocks: [FollowBlock], tops: [Double], textTop: Double, textBottom: Double) -> PageMap? {
        guard !blocks.isEmpty, blocks.count == tops.count else { return nil }
        // The last block whose top is at or above y.
        var low = 0, high = tops.count
        while low < high {
            let mid = (low + high) / 2
            if tops[mid] <= y { low = mid + 1 } else { high = mid }
        }
        let index = low - 1
        // The page's marker: at or before the reading line's block (none: the first page).
        var marker: Int?
        if index >= 0 {
            var i = index
            while i >= 0, !blocks[i].isMarker { i -= 1 }
            marker = i >= 0 ? i : nil
        }
        let page = marker.map { blocks[$0].page } ?? 1
        var knots = [Knot(y: marker.map { tops[$0] } ?? textTop, anchor: .pageTop)]
        var next = (marker ?? -1) + 1
        while next < blocks.count, !blocks[next].isMarker {
            knots.append(Knot(y: tops[next], anchor: blocks[next].anchor))
            next += 1
        }
        let bottom = next < blocks.count ? tops[next] : textBottom
        knots.append(Knot(y: max(bottom, knots.last?.y ?? bottom), anchor: .pageBottom))
        return PageMap(knots: knots, y: y, page: page)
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

    /// Where on the scan (normalized, 0 at the top) the reading line is, along its page's
    /// blocks (`point.map`): going through a block, the scan goes evenly from where the block
    /// starts on the scan to where the next one does (an image's area, text found by its
    /// words, the page's edges), so a tall image moves it as much as its area, and the space
    /// between blocks moves it on too, at a limited speed (`rateLimited`). Without a map (an
    /// empty text), by how far through the page the point is.
    static func scanY(following point: FollowPoint, figures: [Figure], lines: [TextLine]) -> Double {
        scanY(following: point, figures: figures, scan: ScanText(lines))
    }

    /// `scanY(following:figures:lines:)` with the page's letters found already (`ScanText`).
    static func scanY(following point: FollowPoint, figures: [Figure], scan: ScanText) -> Double {
        guard let map = point.map else { return scanY(fraction: point.position.fraction, lines: scan.lines) }
        func start(_ anchor: Anchor) -> Double {
            if let edge = anchor.edge { return edge }
            if let id = anchor.figure, let rect = figures.first(where: { $0.id == id })?.rect, rect.height > 0 {
                return Double(rect.minY)
            }
            return scanY(snippet: anchor.snippet, fraction: anchor.fraction, in: scan)
        }
        return min(max(scanY(along: map, start: start), 0), 1)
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

    /// A text's page markers, found in one pass, for `pagePosition(at:in:)` at many offsets
    /// without walking the text each time.
    struct PageIndex {
        /// Each marker line: where it starts, where its page's text starts (after its line),
        /// and the page it starts (the page before when its number can't be read).
        private(set) var markers: [(start: Int, body: Int, page: Int)] = []
        let length: Int

        init(_ text: NSString) {
            length = text.length
            var page = 1
            var start = 0
            while start < text.length {
                let line = text.lineRange(for: NSRange(location: start, length: 0))
                if text.character(at: start) == DocumentText.markerPrefixUnit {
                    let content = text.substring(with: line).trimmingCharacters(in: .newlines)
                    page = DocumentText.page(ofMarkerLine: content) ?? page
                    markers.append((start, NSMaxRange(line), page))
                }
                start = NSMaxRange(line)
            }
        }

        /// The same as `ScrollSync.pagePosition(at:in:)`.
        func position(at offset: Int) -> PagePosition {
            // The last marker starting at or before offset (found by halving).
            var low = 0, high = markers.count
            while low < high {
                let mid = (low + high) / 2
                if markers[mid].start <= offset { low = mid + 1 } else { high = mid }
            }
            let page = low > 0 ? markers[low - 1].page : 1
            let bodyStart = low > 0 ? markers[low - 1].body : 0
            let bodyEnd = low < markers.count ? markers[low].start : length
            let count = bodyEnd - bodyStart
            guard count > 0 else { return PagePosition(page: page, fraction: 0) }
            let fraction = Double(offset - bodyStart) / Double(count)
            return PagePosition(page: page, fraction: min(max(fraction, 0), 1))
        }
    }

    /// Where the eye reads at `offset`: `pagePosition`, except that scrolled to the very top
    /// it is always the start of page 1, even when the text starts with a page marker.
    static func readingPosition(at offset: Int, in text: NSString, atTop: Bool) -> PagePosition {
        atTop ? PagePosition(page: 1, fraction: 0) : pagePosition(at: offset, in: text)
    }

    // MARK: Text on the scan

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

    /// A page's recognized lines as one run of letters and digits, lowercased (so line breaks,
    /// hyphenation and Markdown don't matter), with each letter's line: what
    /// `scanY(snippet:fraction:in:)` searches. Made once per page and kept while the page's
    /// lines stay the same, not for every snippet.
    struct ScanText {
        let lines: [TextLine]
        let letters: [Character]
        /// The line of each of `letters`.
        let lineOf: [Int]
        /// Where each line's letters start in `letters`, and how many it has.
        let lineStart: [Int]
        let lineCount: [Int]

        init(_ lines: [TextLine]) {
            self.lines = lines
            var letters: [Character] = [], lineOf: [Int] = [], lineStart: [Int] = [], lineCount: [Int] = []
            for (index, line) in lines.enumerated() {
                let l = ScrollSync.letters(line.text)
                lineStart.append(letters.count)
                lineCount.append(l.count)
                letters += l
                lineOf += repeatElement(index, count: l.count)
            }
            self.letters = letters
            self.lineOf = lineOf
            self.lineStart = lineStart
            self.lineCount = lineCount
        }
    }

    /// Letters and digits only, lowercased.
    static func letters(_ s: String) -> [Character] { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Where on the scan (normalized, 0 at the top) the text `snippet` is, the text `fraction`
    /// of the way through the page: found by the snippet's words on the recognized lines (the
    /// place nearest the fraction if they're on several), between the lines' tops as far as
    /// its first letter is into its line; else by the fraction alone. A short snippet's match
    /// counts only near where the fraction puts it.
    static func scanY(snippet: String, fraction: Double, lines: [TextLine]) -> Double {
        scanY(snippet: snippet, fraction: fraction, in: ScanText(lines))
    }

    static func scanY(snippet: String, fraction: Double, in scan: ScanText) -> Double {
        let lines = scan.lines, text = scan.letters
        let estimate = scanY(fraction: fraction, lines: lines)
        func top(_ index: Int) -> Double { 1 - Double(lines[index].box.maxY) }
        /// Letter `q` on the scan: between its line's top and the next one's.
        func y(atLetter q: Int) -> Double {
            let i = scan.lineOf[q]
            let count = Double(max(scan.lineCount[i], 1))
            let within = min(max(Double(q - scan.lineStart[i]) / count, 0), 1)
            let next = i + 1 < lines.count ? top(i + 1) : 1 - Double(lines[i].box.minY)
            return top(i) + within * (next - top(i))
        }
        let wanted = letters(snippet)
        for length in [24, 16, 10] where wanted.count >= length {
            let needle = wanted[..<length]
            let first = needle[needle.startIndex]
            var best: (start: Int, y: Double)?
            var start = 0
            while start + length <= text.count {
                if text[start] == first, text[start..<start + length].elementsEqual(needle) {
                    let y = top(scan.lineOf[start])
                    let near = length == 24 || abs(y - estimate) <= shortMatchReach
                    if near, best.map({ abs(y - estimate) < abs($0.y - estimate) }) ?? true { best = (start, y) }
                }
                start += 1
            }
            if let best { return min(max(y(atLetter: best.start), 0), 1) }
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
}
