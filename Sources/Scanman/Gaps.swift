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

    // MARK: Location on the page

    /// Where a gap is on the page.
    /// - Parameters:
    ///   - textLines: lines of the text the gap is in; their breaks follow the paper.
    ///   - ocrLines: the page's recognized lines with their boxes.
    ///   - rows: text rows detected in the image (`ScanRows.detect`), top first. They give the
    ///     extent of the writing, and an estimate snaps to one that is close enough.
    static func locate(_ gap: Gap, textLines: [String], ocrLines: [(text: String, box: CGRect)], rows: [CGRect]) -> Location {
        let written = ScanRows.writtenLines(textLines)
        let extent = !rows.isEmpty ? rows : ocrLines.map(\.box)
        // Without ink rows the extent comes from recognized lines, which may miss some, so
        // the spacing can't be used to doubt an anchor.
        guard let layout = ScanRows.layout(textLines: textLines, ocrLines: ocrLines, extent: extent,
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
        let typicalLeft = extent.map { Double($0.minX) }.median ?? 0
        let typicalWidth = extent.map { Double($0.width) }.median ?? 0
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
            let typicalChars = written.map { Double(textLines[$0].count) }.median ?? 0
            let before = Double(gap.column) + Double(marker.count) / 2
            let x = typicalLeft + typicalWidth * min(before / max(typicalChars, Double(gap.line.count), 1), 1)
            focusPoint = CGPoint(x: x, y: row.midY)
        }
        return Location(row: row, focus: focusPoint, isApproximate: anchor == nil)
    }

    /// The gap's character position in its line, measured along the row's ink.
    static func focus(in row: CGRect, gap: Gap) -> CGPoint {
        let length = max(gap.line.count, 1)
        let fraction = min(max((Double(gap.column) + Double(marker.count) / 2) / Double(length), 0), 1)
        return CGPoint(x: row.minX + row.width * fraction, y: row.midY)
    }
}
