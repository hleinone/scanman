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

    /// Where a gap is on the page.
    /// - Parameters:
    ///   - textLines: lines of the text the gap is in.
    ///   - ocrLines: the page's recognized lines with their boxes.
    ///   - rows: text rows detected in the image (`detectRows`), top first. If empty, the
    ///     recognized lines' boxes are used as the rows.
    static func locate(_ gap: Gap, textLines: [String], ocrLines: [(text: String, box: CGRect)], rows detected: [CGRect]) -> Location {
        let rows = !detected.isEmpty ? detected
            : ocrLines.map(\.box).sorted { $0.midY > $1.midY }
        guard !rows.isEmpty else {
            let page = CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
            let fromTop = (CGFloat(gap.lineIndex) + 0.5) / CGFloat(max(textLines.count, 1))
            let y = page.maxY - fromTop * page.height
            let row = CGRect(x: page.minX, y: y - 0.02, width: page.width, height: 0.04)
            return Location(row: row, focus: focus(in: row, gap: gap), isApproximate: true)
        }
        let (index, exact) = rowIndex(for: gap.lineIndex, textLines: textLines, ocrLines: ocrLines, rows: rows)
        let row = rows[index]
        return Location(row: row, focus: focus(in: row, gap: gap), isApproximate: !exact)
    }

    /// Which row (index into `rows`, top first) a text line is on, and whether that came from
    /// matching the line itself to recognized text.
    static func rowIndex(for line: Int, textLines: [String], ocrLines: [(text: String, box: CGRect)], rows: [CGRect]) -> (index: Int, exact: Bool) {
        // Blank lines have no row on the page; count only lines with text.
        let written = textLines.indices.filter { !textLines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
        let position = written.firstIndex(of: line) ?? written.firstIndex { $0 > line } ?? max(written.count - 1, 0)

        // Anchors: written lines matched to recognized text, and the row their box is on.
        let ocrTexts = ocrLines.map(\.text)
        var anchors: [(position: Int, row: Int)] = []
        for (p, i) in written.enumerated() {
            guard let m = bestMatch(for: textLines[i], among: ocrTexts) else { continue }
            let y = ocrLines[m].box.midY
            let row = rows.indices.min { abs(rows[$0].midY - y) < abs(rows[$1].midY - y) }!
            // Keep anchors in reading order; a match out of order is probably wrong.
            if let last = anchors.last, row <= last.row { continue }
            anchors.append((p, row))
        }

        let clamp = { (r: Int) in min(max(r, 0), rows.count - 1) }
        if let a = anchors.first(where: { $0.position == position }) { return (a.row, true) }
        let above = anchors.last { $0.position < position }
        let below = anchors.first { $0.position > position }
        switch (above, below) {
        case let (a?, b?):
            // The k-th line between two anchors goes to the k-th row between their rows.
            let t = Double(position - a.position) / Double(b.position - a.position)
            return (clamp(a.row + Int((Double(b.row - a.row) * t).rounded())), false)
        case let (a?, nil):
            return (clamp(a.row + position - a.position), false)
        case let (nil, b?):
            return (clamp(b.row - (b.position - position)), false)
        case (nil, nil):
            let n = max(written.count, 1)
            return (clamp(Int((Double(position) * Double(rows.count) / Double(n)).rounded(.down))), false)
        }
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
