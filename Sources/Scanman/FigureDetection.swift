import CoreGraphics
import Vision

/// On-device detection of image areas, for pages Claude hasn't looked at. Detected areas go
/// into the page's text like any other (`Figure.Source.vision`). Two sources:
/// dense blocks of non-paper ink that recognized text doesn't explain (printed photos,
/// halftones, forms), and regions Vision finds salient. Only sizeable regions that don't
/// read as text are kept.
enum FigureDetection {
    /// A recognized line: normalized box (origin bottom-left) and its text.
    typealias TextLineBox = (box: CGRect, text: String)

    /// Smallest and largest share of the page a detected area may cover.
    static let minArea: CGFloat = 0.015
    static let maxArea: CGFloat = 0.6
    /// Shortest side, as a share of the page.
    static let minSide: CGFloat = 0.06
    /// Most of a detected area that recognized text lines may cover.
    static let maxTextCoverage: CGFloat = 0.25

    /// The image areas on a page image, given its recognized lines. Origin top-left.
    static func detect(in image: CGImage, lines: [TextLineBox]) -> [CGRect] {
        var candidates: [CGRect] = []
        if let gray = ImageFiles.grayscalePixels(image, maxSide: 480) {
            candidates += inkRegions(pixels: gray.pixels, width: gray.width, height: gray.height,
                                     textBoxes: lines.map(\.box))
        }
        candidates += salientRegions(in: image)
        return detect(candidates: candidates, lines: lines)
    }

    /// Salient regions of the image (normalized, origin bottom-left, as Vision gives them).
    static func salientRegions(in image: CGImage) -> [CGRect] {
        let request = VNGenerateObjectnessBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let result = request.results?.first as? VNSaliencyImageObservation else { return [] }
        return (result.salientObjects ?? []).map(\.boundingBox)
    }

    /// Blocks of dense ink outside the text lines (normalized, origin bottom-left). The
    /// image is divided into cells; a cell with enough non-paper pixels is ink; touching ink
    /// cells form a block; a block that fills enough of its bounding box counts.
    static func inkRegions(pixels: [UInt8], width: Int, height: Int, textBoxes: [CGRect]) -> [CGRect] {
        guard width > 40, height > 40, pixels.count >= width * height else { return [] }
        let sorted = pixels.sorted()
        let paper = Int(sorted[sorted.count / 2])
        let ink = UInt8(max(20, Int(Double(paper) * 0.92)))
        let cell = 6
        let cols = width / cell, rows = height / cell
        // Text lines, in pixel rows top-first, slightly enlarged: their ink isn't a picture.
        let textRects = textBoxes.map { b in
            CGRect(x: b.minX * CGFloat(width), y: (1 - b.maxY) * CGFloat(height),
                   width: b.width * CGFloat(width), height: b.height * CGFloat(height)).insetBy(dx: -2, dy: -3)
        }
        let margin = max(cols, rows) / 40
        var dense = [Bool](repeating: false, count: cols * rows)
        for r in margin..<max(margin, rows - margin) {
            for c in margin..<max(margin, cols - margin) {
                let center = CGPoint(x: CGFloat(c * cell + cell / 2), y: CGFloat(r * cell + cell / 2))
                if textRects.contains(where: { $0.contains(center) }) { continue }
                var count = 0
                for y in (r * cell)..<(r * cell + cell) {
                    for x in (c * cell)..<(c * cell + cell) where pixels[y * width + x] < ink { count += 1 }
                }
                dense[r * cols + c] = count * 100 >= cell * cell * 25
            }
        }
        // Close small holes: a cell between dense cells counts too.
        var filled = dense
        for r in 1..<max(1, rows - 1) {
            for c in 1..<max(1, cols - 1) where !dense[r * cols + c] {
                let around = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)]
                    .filter { dense[(r + $0.0) * cols + c + $0.1] }.count
                if around >= 5 { filled[r * cols + c] = true }
            }
        }
        // Connected blocks.
        var seen = [Bool](repeating: false, count: cols * rows)
        var regions: [CGRect] = []
        for start in 0..<(cols * rows) where filled[start] && !seen[start] {
            var stack = [start]
            seen[start] = true
            var minC = cols, maxC = 0, minR = rows, maxR = 0, cells = 0
            while let i = stack.popLast() {
                let r = i / cols, c = i % cols
                cells += 1
                minC = min(minC, c); maxC = max(maxC, c); minR = min(minR, r); maxR = max(maxR, r)
                for dr in -1...1 {
                    for dc in -1...1 where dr != 0 || dc != 0 {
                        let rr = r + dr, cc = c + dc
                        guard rr >= 0, rr < rows, cc >= 0, cc < cols else { continue }
                        let j = rr * cols + cc
                        if filled[j] && !seen[j] { seen[j] = true; stack.append(j) }
                    }
                }
            }
            let boxCells = (maxC - minC + 1) * (maxR - minR + 1)
            guard cells * 100 >= boxCells * 45 else { continue }
            let x = CGFloat(minC * cell) / CGFloat(width), w = CGFloat((maxC - minC + 1) * cell) / CGFloat(width)
            let top = CGFloat(minR * cell) / CGFloat(height), h = CGFloat((maxR - minR + 1) * cell) / CGFloat(height)
            regions.append(CGRect(x: x, y: 1 - top - h, width: w, height: h))
        }
        return regions.sorted { $0.width * $0.height > $1.width * $1.height }
    }

    /// The plausible image areas among `candidates` (origin bottom-left), in order of
    /// preference, given the recognized lines. Returned with origin top-left, like `Figure.rect`.
    static func detect(candidates: [CGRect], lines: [TextLineBox]) -> [CGRect] {
        var kept: [CGRect] = []
        for box in candidates {
            let clipped = box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !clipped.isNull else { continue }
            let r = trimmed(clipped, lines: lines)
            let area = r.width * r.height
            guard area >= minArea, area <= maxArea, min(r.width, r.height) >= minSide else { continue }
            guard !readsAsText(r, lines: lines) else { continue }
            let topLeft = CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
            // Skip one mostly inside (or mostly covering) an area already kept.
            if kept.contains(where: { k in
                let i = k.intersection(topLeft)
                guard !i.isNull else { return false }
                let shared = i.width * i.height
                return shared > 0.6 * min(k.width * k.height, area)
            }) { continue }
            kept.append(topLeft)
        }
        return kept
    }

    /// The region without the caption its ink ran into: a text line that crosses its top or
    /// bottom edge, or a wide one (40%+ of its width) lying along that edge, within a line's
    /// height of it. A form's text inside a picture is narrower, or away from the edges, and
    /// stays inside. Origin bottom-left, like the lines.
    static func trimmed(_ rect: CGRect, lines: [TextLineBox]) -> CGRect {
        var minY = rect.minY, maxY = rect.maxY
        var changed = true
        while changed {
            changed = false
            for line in lines.map(\.box) where line.maxX > rect.minX && line.minX < rect.maxX {
                guard line.maxY < maxY || line.minY > minY else { continue }
                let wide = line.width >= rect.width * 0.4
                // At the bottom edge: the region starts above the line.
                if line.maxY > minY && line.maxY < maxY
                    && (line.minY < minY || (wide && line.minY - minY <= line.height)) {
                    minY = line.maxY
                    changed = true
                }
                // At the top edge: it ends below the line.
                if line.minY < maxY && line.minY > minY
                    && (line.maxY > maxY || (wide && maxY - line.maxY <= line.height)) {
                    maxY = line.minY
                    changed = true
                }
            }
        }
        return CGRect(x: rect.minX, y: minY, width: rect.width, height: max(0, maxY - minY))
    }

    /// A region that's mostly text: covered by text lines, many lines, or several lines of prose.
    static func readsAsText(_ rect: CGRect, lines: [TextLineBox]) -> Bool {
        if textCoverage(of: rect, by: lines.map(\.box)) > maxTextCoverage { return true }
        let inside = lines.filter { rect.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
        if inside.count >= 20 { return true }
        let characters = inside.map(\.text.count).reduce(0, +)
        return inside.count >= 3 && characters > 25 * inside.count
    }

    /// Share of `rect` covered by the text boxes (overlaps counted once, by sampling a grid).
    static func textCoverage(of rect: CGRect, by boxes: [CGRect]) -> CGFloat {
        let relevant = boxes.filter { $0.intersects(rect) }
        guard !relevant.isEmpty else { return 0 }
        let steps = 40
        var covered = 0
        for i in 0..<steps {
            for j in 0..<steps {
                let p = CGPoint(x: rect.minX + rect.width * (CGFloat(i) + 0.5) / CGFloat(steps),
                                y: rect.minY + rect.height * (CGFloat(j) + 0.5) / CGFloat(steps))
                if relevant.contains(where: { $0.contains(p) }) { covered += 1 }
            }
        }
        return CGFloat(covered) / CGFloat(steps * steps)
    }
}
