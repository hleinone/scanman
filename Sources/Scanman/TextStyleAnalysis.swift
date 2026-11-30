import CoreGraphics

/// Looks at how recognized text is printed, from the scan's pixels: how thick its strokes are
/// (bold text has thicker ones). Pure apart from reading pixels, unit tested.
enum TextStyleAnalysis {
    /// A grayscale page, row-major, top row first.
    struct Pixels {
        var data: [UInt8]
        var width: Int
        var height: Int
        /// Below this is ink.
        var ink: UInt8

        init(data: [UInt8], width: Int, height: Int) {
            self.data = data
            self.width = width
            self.height = height
            let sorted = data.sorted()
            let paper = Int(sorted[sorted.count / 2])
            ink = UInt8(max(30, Int(Double(paper) * 0.6)))
        }

        init?(image: CGImage, maxSide: Int = 2400) {
            guard let gray = ImageFiles.grayscalePixels(image, maxSide: maxSide) else { return nil }
            self.init(data: gray.pixels, width: gray.width, height: gray.height)
        }

        /// A normalized box (origin bottom-left, Vision's) in pixel rows and columns.
        func pixelRect(_ box: CGRect) -> (x0: Int, x1: Int, y0: Int, y1: Int)? {
            let x0 = max(0, Int(box.minX * CGFloat(width))), x1 = min(width, Int(box.maxX * CGFloat(width)))
            let y0 = max(0, Int((1 - box.maxY) * CGFloat(height))), y1 = min(height, Int((1 - box.minY) * CGFloat(height)))
            return x1 - x0 >= 4 && y1 - y0 >= 4 ? (x0, x1, y0, y1) : nil
        }
    }

    /// Stroke thickness in a box, relative to its height: the mean length of horizontal runs
    /// of ink (a bold letter's stems are longer runs). nil when there's too little ink to tell.
    static func stroke(in box: CGRect, of page: Pixels) -> Double? {
        guard let r = page.pixelRect(box) else { return nil }
        var inkPixels = 0, runs = 0
        for y in r.y0..<r.y1 {
            var inRun = false
            for x in r.x0..<r.x1 {
                let dark = page.data[y * page.width + x] < page.ink
                if dark { inkPixels += 1; if !inRun { runs += 1 } }
                inRun = dark
            }
        }
        guard runs >= 10 else { return nil }
        return Double(inkPixels) / Double(runs) / Double(r.y1 - r.y0)
    }

    /// Bump when what `measured` stores changes, so pages are measured again.
    static let version = 2

    /// The lines with their stroke thickness and their words' emphasis measured from the
    /// page image. `words` gives a line's words with boxes (Vision's when the page was just
    /// read); by default they're estimated from the line.
    static func measured(_ lines: [TextLine], in image: CGImage,
                         words: (TextLine) -> [(text: String, box: CGRect)] = estimatedWords) -> [TextLine] {
        guard !lines.isEmpty, let page = Pixels(image: image) else { return lines }
        let lineWords = lines.map(words)
        let all = lineWords.flatMap { $0 }
        let strokes = all.compactMap { stroke(in: $0.box, of: page) }.sorted()
        let slants = all.filter { $0.text.count >= 4 }.compactMap { slant(in: $0.box, of: page) }.sorted()
        let typicalStroke = strokes.isEmpty ? nil : strokes[strokes.count / 2]
        let typicalSlant = slants.isEmpty ? 0 : slants[slants.count / 2]
        return zip(lines, lineWords).map { line, words in
            var line = line
            line.stroke = stroke(in: line.box, of: page)
            if let typicalStroke {
                let styles = wordStyles(words, page: page, typicalStroke: typicalStroke, typicalSlant: typicalSlant)
                line.styledText = styledText(words.map(\.text), styles)
            }
            return line
        }
    }

    // MARK: Words

    struct WordStyle: Equatable {
        var bold = false
        var italic = false
        var underline = false
        var isPlain: Bool { !bold && !italic && !underline }
    }

    /// Words of a line with estimated boxes: the line's box shared out by character count
    /// (printed text is close enough to even for this). Origin bottom-left, like the line.
    static func estimatedWords(_ line: TextLine) -> [(text: String, box: CGRect)] {
        let words = line.text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let total = CGFloat(max(line.text.count, 1))
        var offset = 0
        var result: [(String, CGRect)] = []
        for word in words {
            guard let range = line.text.range(of: word, range: line.text.index(line.text.startIndex, offsetBy: offset)..<line.text.endIndex) else { continue }
            let start = line.text.distance(from: line.text.startIndex, to: range.lowerBound)
            offset = start + word.count
            let x = line.box.minX + line.box.width * CGFloat(start) / total
            let w = line.box.width * CGFloat(word.count) / total
            result.append((word, CGRect(x: x, y: line.box.minY, width: w, height: line.box.height)))
        }
        return result
    }

    /// The slant of the writing in a box: the shear (x shift per unit of height) that makes its
    /// strokes most upright. Positive leans right, as italics do.
    static func slant(in box: CGRect, of page: Pixels) -> Double? {
        guard let r = page.pixelRect(box) else { return nil }
        let h = r.y1 - r.y0, w = r.x1 - r.x0
        var ink: [(x: Int, up: Int)] = []
        for y in r.y0..<r.y1 {
            for x in r.x0..<r.x1 where page.data[y * page.width + x] < page.ink { ink.append((x - r.x0, r.y1 - 1 - y)) }
        }
        guard ink.count >= 20 else { return nil }
        var best = (shear: 0.0, score: -1.0)
        for step in -8...8 {
            let shear = Double(step) * 0.05
            var columns = [Int](repeating: 0, count: w + h + 2)
            for p in ink {
                let x = Int((Double(p.x) - shear * Double(p.up)).rounded()) + h / 2 + 1
                if x >= 0 && x < columns.count { columns[x] += 1 }
            }
            let score = columns.reduce(0.0) { $0 + Double($1 * $1) }
            if score > best.score { best = (shear, score) }
        }
        return best.shear
    }

    /// Whether a thin line of ink runs under most of the word, at or just below its bottom.
    static func isUnderlined(_ box: CGRect, of page: Pixels) -> Bool {
        guard let r = page.pixelRect(box) else { return false }
        let h = r.y1 - r.y0, w = r.x1 - r.x0
        guard w >= 6 else { return false }
        let from = max(0, r.y1 - h / 6), to = min(page.height, r.y1 + h / 3)
        var rows: [Bool] = []
        for y in from..<to {
            var count = 0
            for x in r.x0..<r.x1 where page.data[y * page.width + x] < page.ink { count += 1 }
            rows.append(Double(count) >= Double(w) * 0.8)
        }
        // A thin band of such rows, not a block of them.
        guard let first = rows.firstIndex(of: true) else { return false }
        let band = rows[first...].prefix { $0 }.count
        return band <= max(2, h / 6)
    }

    /// Styles of a line's words, marked only where a word clearly stands out from the page's
    /// typical word (`typical` stroke and slant). A line bold as a whole is a heading's
    /// business, not emphasis, so all-bold lines get no bold.
    static func wordStyles(_ words: [(text: String, box: CGRect)], page: Pixels,
                           typicalStroke: Double, typicalSlant: Double) -> [WordStyle] {
        var styles = words.map { word -> WordStyle in
            let letters = word.text.filter(\.isLetter).count
            var style = WordStyle()
            guard letters >= 2 else { return style }
            if let s = stroke(in: word.box, of: page), s >= typicalStroke * 1.35 { style.bold = true }
            if letters >= 4, let slant = slant(in: word.box, of: page), slant - typicalSlant >= 0.15 { style.italic = true }
            if letters >= 3 { style.underline = isUnderlined(word.box, of: page) }
            return style
        }
        if words.count >= 2, styles.allSatisfy(\.bold) { for i in styles.indices { styles[i].bold = false } }
        return styles
    }

    /// The line's text with emphasis: **bold**, *italic*, <u>underline</u>; adjacent words with
    /// the same style share one span. nil when nothing is emphasized.
    static func styledText(_ words: [String], _ styles: [WordStyle]) -> String? {
        guard words.count == styles.count, styles.contains(where: { !$0.isPlain }) else { return nil }
        var out: [String] = []
        var i = 0
        while i < words.count {
            var j = i
            while j + 1 < words.count, styles[j + 1] == styles[i] { j += 1 }
            var span = words[i...j].joined(separator: " ")
            let style = styles[i]
            // Punctuation at the edges stays outside the marks.
            let lead = span.prefix { !$0.isLetter && !$0.isNumber }
            let trail = span.reversed().prefix { !$0.isLetter && !$0.isNumber }
            if !style.isPlain, lead.count + trail.count < span.count {
                span = String(span.dropFirst(lead.count).dropLast(trail.count))
                if style.underline { span = "<u>" + span + "</u>" }
                if style.italic { span = "*" + span + "*" }
                if style.bold { span = "**" + span + "**" }
                span = String(lead) + span + String(trail.reversed())
            }
            out.append(span)
            i = j + 1
        }
        return out.joined(separator: " ")
    }
}
