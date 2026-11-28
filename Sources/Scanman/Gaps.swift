import Foundation
import CoreGraphics

/// Finding and filling the "[?]" marks Claude leaves for words it couldn't read, and
/// working out where on the scan each one is. Pure functions, unit tested.
enum Gaps {
    static let marker = "[?]"

    /// One "[?]" in a text.
    struct Gap: Equatable {
        /// 0-based position among all gaps in the text.
        var number: Int
        /// 0-based line of the text the gap is on, and that line's text.
        var lineIndex: Int
        var line: String
        /// Characters before the gap on its line.
        var column: Int
    }

    /// Where a gap probably is on the page. Normalized (0...1), origin bottom-left, like
    /// Vision's boxes.
    struct Location: Equatable {
        /// The text row the gap's line is estimated to be on.
        var row: CGRect
        /// Estimated centre of the missing word, for zooming in.
        var focus: CGPoint
        /// False only when the gap's own line was matched to recognized text on the scan.
        var isApproximate: Bool
    }

    // MARK: Finding and filling

    static func count(in text: String) -> Int {
        text.components(separatedBy: marker).count - 1
    }

    static func find(in text: String) -> [Gap] {
        var gaps: [Gap] = []
        for (lineIndex, line) in lines(of: text).enumerated() {
            var searchStart = line.startIndex
            while let r = line.range(of: marker, range: searchStart..<line.endIndex) {
                gaps.append(Gap(number: gaps.count, lineIndex: lineIndex, line: line,
                                column: line.distance(from: line.startIndex, to: r.lowerBound)))
                searchStart = r.upperBound
            }
        }
        return gaps
    }

    /// Replaces the gaps in order. A nil or blank answer leaves that "[?]" in place.
    static func fill(_ text: String, with answers: [String?]) -> String {
        let parts = text.components(separatedBy: marker)
        var result = parts[0]
        for i in 1..<max(parts.count, 1) {
            let answer = i - 1 < answers.count ? answers[i - 1]?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            result += (answer?.isEmpty == false ? answer! : marker) + parts[i]
        }
        return result
    }

    static func lines(of text: String) -> [String] {
        text.components(separatedBy: "\n")
    }

    // MARK: Matching a line to the scan

    /// Lowercased letters and digits, single spaces, without the gap mark.
    static func normalize(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: marker, with: " ").lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }

    /// 0...1, where 1 means the same text after normalizing.
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(normalize(a)), y = Array(normalize(b))
        if x.isEmpty && y.isEmpty { return 1 }
        if x.isEmpty || y.isEmpty { return 0 }
        var previous = Array(0...y.count)
        for i in 1...x.count {
            var current = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1,
                                 previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return 1 - Double(previous[y.count]) / Double(max(x.count, y.count))
    }

    /// Below this, a line is treated as not found on the scan.
    static let matchThreshold = 0.45

    /// The OCR line most like `line`, if it's similar enough.
    static func bestMatch(for line: String, among ocrLines: [String]) -> Int? {
        let scored = ocrLines.enumerated().map { ($0.offset, similarity(line, $0.element)) }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= matchThreshold else { return nil }
        return best.0
    }

    // MARK: Editing around a gap

    /// A place in the text: line and character column.
    struct Position: Comparable {
        var line: Int
        var column: Int
        static func < (a: Position, b: Position) -> Bool {
            (a.line, a.column) < (b.line, b.column)
        }
    }

    static func position(of gap: Gap) -> Position { Position(line: gap.lineIndex, column: gap.column) }

    /// The first gap after `position` (strictly), if any.
    static func gap(after position: Position, in text: String) -> Gap? {
        find(in: text).first { Self.position(of: $0) > position }
    }

    /// The last gap before `position` (strictly), if any.
    static func gap(before position: Position, in text: String) -> Gap? {
        find(in: text).last { Self.position(of: $0) < position }
    }

    /// Lines shown for editing around a line: the one before, the line, and the one after.
    static func contextRange(around line: Int, lineCount: Int) -> Range<Int> {
        let lo = max(0, line - 1), hi = min(lineCount, line + 2)
        return lo..<max(hi, lo)
    }

    /// Replaces `range` of `lines` with the edited text (which may have more or fewer lines).
    /// Returns the new lines and the range the edited text now covers.
    static func replace(_ range: Range<Int>, of lines: [String], with edited: String) -> (lines: [String], range: Range<Int>) {
        let replacement = edited.components(separatedBy: "\n")
        var result = lines
        result.replaceSubrange(range, with: replacement)
        return (result, range.lowerBound..<(range.lowerBound + replacement.count))
    }

    /// Where a gap's "[?]" is inside the context text that starts at line `contextStart`,
    /// in UTF-16 units for selecting it in a text view.
    static func selection(of gap: Gap, lines: [String], contextStart: Int) -> NSRange? {
        guard gap.lineIndex >= contextStart, gap.lineIndex < lines.count else { return nil }
        var offset = 0
        for i in contextStart..<gap.lineIndex { offset += lines[i].utf16.count + 1 }
        let line = lines[gap.lineIndex]
        guard let start = line.index(line.startIndex, offsetBy: gap.column, limitedBy: line.endIndex) else { return nil }
        offset += line[..<start].utf16.count
        return NSRange(location: offset, length: marker.utf16.count)
    }

    // MARK: Text rows in the image

    /// Finds the rows of writing in a grayscale image (row-major, top row first) from its
    /// horizontal projection profile: dark pixels per pixel row, smoothed and thresholded into
    /// bands. Returns normalized rects, origin bottom-left, top row first, each spanning the
    /// row's ink from left to right.
    static func detectRows(pixels: [UInt8], width: Int, height: Int) -> [CGRect] {
        guard width > 20, height > 20, pixels.count >= width * height else { return [] }
        // Ignore a thin border, where the scanner lid or paper edge often shows as dark.
        let x0 = width * 3 / 100, x1 = width - x0
        let y0 = height * 15 / 1000, y1 = height - y0
        let usable = x1 - x0

        // "Dark" is relative to the paper: well below the typical brightness.
        var histogram = [Int](repeating: 0, count: 256)
        for y in stride(from: y0, to: y1, by: 2) {
            for x in stride(from: x0, to: x1, by: 2) { histogram[Int(pixels[y * width + x])] += 1 }
        }
        let total = histogram.reduce(0, +)
        var seen = 0, paper = 255
        for v in 0..<256 { seen += histogram[v]; if seen * 2 >= total { paper = v; break } }
        let dark = UInt8(max(30, Int(Double(paper) * 0.65)))

        var profile = [Double](repeating: 0, count: height)
        for y in y0..<y1 {
            var count = 0
            for x in x0..<x1 where pixels[y * width + x] < dark { count += 1 }
            profile[y] = Double(count)
        }
        // Smooth over a few pixel rows so thin strokes and gaps inside letters don't split rows.
        let radius = max(1, height / 400)
        var smooth = profile
        for y in y0..<y1 {
            let lo = max(y0, y - radius), hi = min(y1 - 1, y + radius)
            smooth[y] = profile[lo...hi].reduce(0, +) / Double(hi - lo + 1)
        }

        // Rows with some ink, but not solid lines (rules, borders, shadows).
        let minInk = max(1.5, Double(usable) * 0.003)
        let maxInk = Double(usable) * 0.6
        var bands: [ClosedRange<Int>] = []
        var start: Int?
        for y in y0...y1 {
            let ink = y < y1 && smooth[y] >= minInk && smooth[y] <= maxInk
            if ink, start == nil { start = y }
            if !ink, let s = start { bands.append(s...(y - 1)); start = nil }
        }
        guard !bands.isEmpty else { return [] }

        func median(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }
        var typical = median(bands.map(\.count))

        // Merge pieces of one row (dots, accents) separated by a small gap.
        var merged: [ClosedRange<Int>] = []
        for band in bands {
            if let last = merged.last, band.lowerBound - last.upperBound <= max(2, typical / 4) {
                merged[merged.count - 1] = last.lowerBound...band.upperBound
            } else {
                merged.append(band)
            }
        }
        typical = median(merged.map(\.count))
        // Drop specks.
        merged.removeAll { $0.count < max(2, typical / 3) }
        guard !merged.isEmpty else { return [] }
        typical = median(merged.map(\.count))

        // Split bands where touching handwriting merged several rows, at the profile's
        // lowest point near each expected cut.
        var rows: [ClosedRange<Int>] = []
        for band in merged {
            let parts = Int((Double(band.count) / Double(typical)).rounded())
            guard parts >= 2, Double(band.count) > Double(typical) * 1.6 else { rows.append(band); continue }
            var cuts: [Int] = []
            for p in 1..<parts {
                let ideal = band.lowerBound + band.count * p / parts
                let window = max(1, typical / 3)
                let lo = max(band.lowerBound + 1, ideal - window), hi = min(band.upperBound - 1, ideal + window)
                guard lo <= hi else { continue }
                cuts.append((lo...hi).min { smooth[$0] < smooth[$1] }!)
            }
            var from = band.lowerBound
            for cut in cuts where cut > from {
                rows.append(from...cut)
                from = cut + 1
            }
            if from <= band.upperBound { rows.append(from...band.upperBound) }
        }

        // Left and right ink extent of each row.
        return rows.compactMap { band in
            var columns = [Int](repeating: 0, count: width)
            for y in band {
                for x in x0..<x1 where pixels[y * width + x] < dark { columns[x] += 1 }
            }
            let inked = (x0..<x1).filter { columns[$0] > 0 }
            guard !inked.isEmpty else { return nil }
            let left = inked[inked.count / 100], right = inked[inked.count - 1 - inked.count / 100]
            let w = CGFloat(width), h = CGFloat(height)
            return CGRect(x: CGFloat(left) / w, y: 1 - CGFloat(band.upperBound + 1) / h,
                          width: CGFloat(right - left + 1) / w, height: CGFloat(band.count) / h)
        }
    }

    // MARK: Location on the page

    /// Where the written lines are on the page. The text's line breaks follow the paper, so
    /// written line `k` (counting only non-blank lines) sits about `k + 0.5` line pitches below
    /// the top of the writing. Lines matched to recognized text pin the mapping locally.
    struct LineLayout {
        /// Half a line above the first row's centre and below the last's (normalized, origin
        /// bottom-left), so that `count` lines fill the span evenly.
        var top: Double
        var bottom: Double
        /// Number of written (non-blank) lines.
        var count: Int
        /// Written-line positions pinned to a recognized line's box, in reading order.
        var anchors: [(position: Int, box: CGRect)] = []

        var pitch: Double { (top - bottom) / Double(max(count, 1)) }

        /// Estimated vertical centre of written line `position`: linear between the top and
        /// bottom of the writing, corrected piecewise between anchors.
        func centerY(of position: Int) -> Double {
            let points = [(x: -0.5, y: top)]
                + anchors.map { (x: Double($0.position), y: Double($0.box.midY)) }
                + [(x: Double(count) - 0.5, y: bottom)]
            let x = Double(position)
            for k in 1..<points.count where x <= points[k].x {
                let a = points[k - 1], b = points[k]
                return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
            }
            // Past the last line: keep going at the last segment's spacing.
            let a = points[points.count - 2], b = points[points.count - 1]
            return b.y + (b.y - a.y) * (x - b.x) / (b.x - a.x)
        }
    }

    /// Lines of the text with writing on them (indices into `textLines`).
    static func writtenLines(_ textLines: [String]) -> [Int] {
        textLines.indices.filter { !textLines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// The layout of the writing: its vertical span from the first and last rows of `extent`
    /// (the ink rows, or failing that the recognized lines), and anchors where a written line matches recognized text
    /// and, with `checkSpacing`, its box falls where the even spacing roughly expects it.
    static func layout(textLines: [String], ocrLines: [(text: String, box: CGRect)], extent: [CGRect],
                       checkSpacing: Bool = true) -> LineLayout? {
        let written = writtenLines(textLines)
        guard !written.isEmpty, let firstY = extent.map(\.midY).max(), let lastY = extent.map(\.midY).min() else { return nil }
        // Centres of the first and last rows, not the ink's outer edges: a tall first line
        // (a signature, a heading) or a small page number would otherwise shift every line.
        let n = Double(written.count)
        let pitch = n > 1 ? Double(firstY - lastY) / (n - 1)
            : Double(extent.map(\.maxY).max()! - extent.map(\.minY).min()!)
        guard pitch > 0 else { return nil }
        var layout = LineLayout(top: Double(firstY) + pitch / 2, bottom: Double(lastY) - pitch / 2, count: written.count)
        let ocrTexts = ocrLines.map(\.text)
        var last = (x: -0.5, y: layout.top)
        for (p, i) in written.enumerated() {
            guard let m = bestMatch(for: textLines[i], among: ocrTexts) else { continue }
            let y = Double(ocrLines[m].box.midY)
            // In reading order, inside the writing, and spaced like lines of writing (a match
            // whose spacing from the previous anchor is far off is probably the wrong line).
            let spacing = (last.y - y) / (Double(p) - last.x)
            guard y > layout.bottom, y < layout.top,
                  !checkSpacing || (spacing > pitch * 0.5 && spacing < pitch * 2) else { continue }
            layout.anchors.append((p, ocrLines[m].box))
            last = (Double(p), y)
        }
        return layout
    }

    /// Where a gap is on the page.
    /// - Parameters:
    ///   - textLines: lines of the text the gap is in; their breaks follow the paper.
    ///   - ocrLines: the page's recognized lines with their boxes.
    ///   - rows: text rows detected in the image (`detectRows`), top first. They give the
    ///     extent of the writing, and an estimate snaps to one that is close enough.
    static func locate(_ gap: Gap, textLines: [String], ocrLines: [(text: String, box: CGRect)], rows: [CGRect]) -> Location {
        let written = writtenLines(textLines)
        let extent = !rows.isEmpty ? rows : ocrLines.map(\.box)
        // Without ink rows the extent comes from recognized lines, which may miss some, so
        // the spacing can't be used to doubt an anchor.
        guard let layout = layout(textLines: textLines, ocrLines: ocrLines, extent: extent,
                                  checkSpacing: !rows.isEmpty) else {
            let page = CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
            let fromTop = (CGFloat(gap.lineIndex) + 0.5) / CGFloat(max(textLines.count, 1))
            let y = page.maxY - fromTop * page.height
            let row = CGRect(x: page.minX, y: y - 0.02, width: page.width, height: 0.04)
            return Location(row: row, focus: focus(in: row, gap: gap), isApproximate: true)
        }
        let position = written.firstIndex(of: gap.lineIndex)
            ?? written.firstIndex { $0 > gap.lineIndex } ?? written.count - 1
        let pitch = layout.pitch
        let anchor = layout.anchors.first { $0.position == position }
        let estimate = layout.centerY(of: position)

        // Snap to a detected row whose centre is close to the estimate.
        let nearest = rows.min { abs(Double($0.midY) - estimate) < abs(Double($1.midY) - estimate) }
        let snapped = nearest.flatMap { abs(Double($0.midY) - estimate) <= pitch * 0.35 ? $0 : nil }

        // Horizontal span: the snapped row's ink, else the page's typical line.
        let typicalLeft = median(extent.map { Double($0.minX) })
        let typicalWidth = median(extent.map { Double($0.width) })
        let row: CGRect
        if let snapped {
            row = CGRect(x: snapped.minX, y: snapped.midY - pitch / 2, width: snapped.width, height: pitch)
        } else if let anchor {
            row = anchor.box
        } else {
            row = CGRect(x: typicalLeft, y: estimate - pitch / 2, width: typicalWidth, height: pitch)
        }

        let focusPoint: CGPoint
        if snapped != nil || anchor != nil {
            // The row's ink is this line's writing: measure along it.
            focusPoint = focus(in: row, gap: gap)
        } else {
            // No ink to measure: place the gap by characters at the page's typical letter
            // width, so a short line isn't stretched over the full width.
            let typicalChars = median(written.map { Double(textLines[$0].count) })
            let before = Double(gap.column) + Double(marker.count) / 2
            let x = typicalLeft + typicalWidth * min(before / max(typicalChars, Double(gap.line.count), 1), 1)
            focusPoint = CGPoint(x: x, y: row.midY)
        }
        return Location(row: row, focus: focusPoint, isApproximate: anchor == nil)
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.sorted()[values.count / 2]
    }

    // MARK: Correcting the row by hand

    /// The detected row just above (`step` < 0) or below (`step` > 0) `row`, or nil when there
    /// is none. `row` needn't be one of `rows`: a row less than half a typical row height
    /// away counts as the same line.
    static func neighbourRow(of row: CGRect, step: Int, in rows: [CGRect]) -> CGRect? {
        guard step != 0, !rows.isEmpty else { return nil }
        let heights = rows.map(\.height).sorted()
        let same = heights[heights.count / 2] / 2
        if step < 0 {
            return rows.filter { $0.midY > row.midY + same }.min { $0.midY < $1.midY }
        } else {
            return rows.filter { $0.midY < row.midY - same }.max { $0.midY < $1.midY }
        }
    }

    /// The row for a click at height `y` (normalized, origin bottom-left): the detected row
    /// there, or a band of typical size around `y` when no row is close.
    static func row(at y: CGFloat, in rows: [CGRect]) -> CGRect {
        guard !rows.isEmpty else { return CGRect(x: 0.05, y: y - 0.015, width: 0.9, height: 0.03) }
        let heights = rows.map(\.height).sorted()
        let typical = heights[heights.count / 2]
        let nearest = rows.min { abs($0.midY - y) < abs($1.midY - y) }!
        if abs(nearest.midY - y) <= max(nearest.height / 2, typical / 2) { return nearest }
        let lefts = rows.map(\.minX).sorted(), widths = rows.map(\.width).sorted()
        return CGRect(x: lefts[lefts.count / 2], y: y - typical / 2,
                      width: widths[widths.count / 2], height: typical)
    }

    /// The gap's character position in its line, measured along the row's ink.
    static func focus(in row: CGRect, gap: Gap) -> CGPoint {
        let length = max(gap.line.count, 1)
        let fraction = min(max((Double(gap.column) + Double(marker.count) / 2) / Double(length), 0), 1)
        return CGPoint(x: row.minX + row.width * fraction, y: row.midY)
    }
}
