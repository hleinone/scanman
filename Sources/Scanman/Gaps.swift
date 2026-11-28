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

    /// Where to show a gap on the page. Rects are normalized (0...1), origin bottom-left,
    /// like Vision's boxes.
    struct Location: Equatable {
        /// Part of the page to show, a bit larger than the line.
        var crop: CGRect
        /// Estimated spot of the missing word.
        var highlight: CGRect
        /// True when the line couldn't be matched to the scan and the spot is a guess.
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

    // MARK: Location on the page

    /// Where the gap is on the page. `textLines` are the lines of the text the gap is in;
    /// `ocrLines` are the page's recognized lines with their normalized boxes.
    static func locate(_ gap: Gap, textLines: [String], ocrLines: [(text: String, box: CGRect)]) -> Location {
        let ocrTexts = ocrLines.map(\.text)
        if let match = bestMatch(for: gap.line, among: ocrTexts) {
            let box = ocrLines[match].box
            return Location(crop: cropRect(around: box), highlight: highlight(in: box, gap: gap), isApproximate: false)
        }

        // The line wasn't found (often because the scan was hard to read there). Estimate it
        // from the nearest lines above and below that were found.
        let area = ocrLines.map(\.box).reduce(CGRect.null) { $0.union($1) }
        let text = area.isNull ? CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9) : area
        let spacing = lineSpacing(ocrLines.map(\.box)) ?? max(text.height / CGFloat(max(textLines.count, 1)), 0.03)
        let height = min(spacing, ocrLines.map(\.box.height).max() ?? spacing)

        func matchedBox(_ index: Int) -> CGRect? {
            guard textLines.indices.contains(index), !normalize(textLines[index]).isEmpty,
                  let m = bestMatch(for: textLines[index], among: ocrTexts) else { return nil }
            return ocrLines[m].box
        }
        let above = (0..<gap.lineIndex).reversed().lazy.compactMap { i in matchedBox(i).map { (i, $0) } }.first
        let below = (gap.lineIndex + 1..<max(textLines.count, gap.lineIndex + 1)).lazy.compactMap { i in matchedBox(i).map { (i, $0) } }.first

        let centerY: CGFloat
        switch (above, below) {
        case let (a?, b?):
            let t = CGFloat(gap.lineIndex - a.0) / CGFloat(b.0 - a.0)
            centerY = a.1.midY + (b.1.midY - a.1.midY) * t
        case let (a?, nil):
            centerY = a.1.midY - CGFloat(gap.lineIndex - a.0) * spacing
        case let (nil, b?):
            centerY = b.1.midY + CGFloat(b.0 - gap.lineIndex) * spacing
        case (nil, nil):
            let rows = CGFloat(max(textLines.count, 1))
            centerY = text.maxY - (CGFloat(gap.lineIndex) + 0.5) / rows * text.height
        }
        let clampedY = min(max(centerY, height / 2), 1 - height / 2)
        let line = CGRect(x: text.minX, y: clampedY - height / 2, width: text.width, height: height)
        return Location(crop: cropRect(around: line, linesAround: 2), highlight: line, isApproximate: true)
    }

    /// Typical distance between neighbouring recognized lines (median), if there are enough.
    static func lineSpacing(_ boxes: [CGRect]) -> CGFloat? {
        let ys = boxes.map(\.midY).sorted(by: >)
        let gaps = zip(ys, ys.dropFirst()).map { $0 - $1 }.filter { $0 > 0.003 }.sorted()
        guard !gaps.isEmpty else { return nil }
        return gaps[gaps.count / 2]
    }

    /// The line's box grown by `linesAround` line heights above and below and a side margin,
    /// kept inside the page.
    static func cropRect(around box: CGRect, linesAround: CGFloat = 1, sideMargin: CGFloat = 0.03) -> CGRect {
        let grown = box.insetBy(dx: -sideMargin, dy: -box.height * linesAround)
        return grown.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// Estimated spot of the gap inside its line's box: the box split in proportion to the
    /// characters before the gap, assuming the missing word is about `wordLength` characters.
    static func highlight(in box: CGRect, gap: Gap, wordLength: Int = 6) -> CGRect {
        let visible = max(gap.line.count - marker.count + wordLength, 1)
        let start = CGFloat(gap.column) / CGFloat(visible)
        let end = CGFloat(gap.column + wordLength) / CGFloat(visible)
        let pad = 0.02
        let x0 = max(0, start - pad), x1 = min(1, end + pad)
        return CGRect(x: box.minX + box.width * x0, y: box.minY,
                      width: box.width * (x1 - x0), height: box.height)
    }
}
