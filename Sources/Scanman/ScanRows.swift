import Foundation
import CoreGraphics

/// The rows of writing on a page's scan, and where a line of its text is on the page: for
/// placing an image's tag in the text where the image is, and for finding a gap on the scan
/// (`Gaps.locate`). Pure functions, unit tested.
enum ScanRows {
    /// Finds the rows of writing in a grayscale image (row-major, top row first) from its
    /// horizontal projection profile: dark pixels per pixel row, smoothed and thresholded into
    /// bands. Returns normalized rects, origin bottom-left, top row first, each spanning the
    /// row's ink from left to right.
    static func detect(pixels: [UInt8], width: Int, height: Int) -> [CGRect] {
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
        guard var typical = bands.map(\.count).median else { return [] }

        // Merge pieces of one row (dots, accents) separated by a small gap.
        var merged: [ClosedRange<Int>] = []
        for band in bands {
            if let last = merged.last, band.lowerBound - last.upperBound <= max(2, typical / 4) {
                merged[merged.count - 1] = last.lowerBound...band.upperBound
            } else {
                merged.append(band)
            }
        }
        typical = merged.map(\.count).median ?? typical
        // Drop specks.
        merged.removeAll { $0.count < max(2, typical / 3) }
        guard let typicalRow = merged.map(\.count).median else { return [] }
        typical = typicalRow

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

    // MARK: Where the lines are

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
    /// Image tag lines aren't rows of writing on the page, so they don't count.
    static func writtenLines(_ textLines: [String]) -> [Int] {
        textLines.indices.filter {
            !textLines[$0].trimmingCharacters(in: .whitespaces).isEmpty && !Markdown.isImageLine(textLines[$0])
        }
    }

    /// Where in `textLines` a line for something whose top is at `top` (normalized, origin
    /// top-left) goes: before the first written line below it, or at the end. A line that
    /// matches recognized text is where its box is (exact, and right on pages where pictures
    /// break the even spacing); for the others, the even-spacing estimate is used.
    static func insertionIndex(forTop top: CGFloat, textLines: [String], ocrLines: [(text: String, box: CGRect)],
                               rows: [CGRect]) -> Int {
        let written = writtenLines(textLines)
        let ocrTexts = ocrLines.map(\.text)
        let layout = layout(textLines: textLines, ocrLines: ocrLines,
                            extent: !rows.isEmpty ? rows : ocrLines.map(\.box), checkSpacing: !rows.isEmpty)
        // Each written line's centre (origin top-left), where it can be told.
        let centers: [CGFloat?] = written.enumerated().map { position, index in
            if let m = Gaps.bestMatch(for: textLines[index], among: ocrTexts) { return 1 - ocrLines[m].box.midY }
            return layout.map { 1 - CGFloat($0.centerY(of: position)) }
        }
        // Lines matched to recognized text are in reading order; trust them where they are.
        for (position, index) in written.enumerated() {
            if let center = centers[position], center > top { return index }
        }
        return textLines.count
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
            guard let m = Gaps.bestMatch(for: textLines[i], among: ocrTexts) else { continue }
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
}
