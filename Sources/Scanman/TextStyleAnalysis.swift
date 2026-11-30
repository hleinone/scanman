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

    /// The lines with their stroke thickness measured from the page image.
    static func measured(_ lines: [TextLine], in image: CGImage) -> [TextLine] {
        guard !lines.isEmpty, let page = Pixels(image: image) else { return lines }
        return lines.map { line in
            var line = line
            line.stroke = stroke(in: line.box, of: page)
            return line
        }
    }
}
