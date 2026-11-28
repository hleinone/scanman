import Foundation
import CoreGraphics
import Vision

/// Runs OCR and the "was the whole page captured?" checks on one page image.
enum PageAnalyzer {
    struct Analysis {
        var check: PageCheck
        var lines: [TextLine]
    }

    /// What the checks are computed from. Kept separate from Vision so the rules can be unit tested.
    struct Measurements {
        /// Normalized text line boxes, bottom-left origin.
        var textBoxes: [CGRect] = []
        var meanConfidence: Float?
        /// Share of dark pixels in a thin strip along each edge of the scan.
        var edgeInk: [PageCheck.Edge: Double] = [:]
        /// Share of dark pixels in the whole scan.
        var darkRatio: Double = 0
        /// How much the text lines are tilted, in degrees.
        var skewDegrees: Double?
    }

    /// Text closer than this (as a share of the page size) to the border counts as touching it.
    static let edgeMargin: CGFloat = 0.006
    /// Share of dark pixels in an edge strip above which the edge counts as having ink on it.
    static let edgeInkThreshold = 0.015
    static let darkLevel: UInt8 = 110

    static func analyze(imageURL: URL, language: String) throws -> Analysis {
        let image = try ImageFiles.load(imageURL)

        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        if language.isEmpty {
            textRequest.automaticallyDetectsLanguage = true
        } else {
            textRequest.recognitionLanguages = [language]
        }
        let paperRequest = VNDetectDocumentSegmentationRequest()

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([textRequest, paperRequest])

        let observations = textRequest.results ?? []
        var lines: [TextLine] = []
        var angles: [Double] = []
        let aspect = Double(image.width) / Double(max(1, image.height))
        for obs in observations {
            guard let best = obs.topCandidates(1).first else { continue }
            lines.append(TextLine(text: best.string, box: obs.boundingBox, confidence: best.confidence))
            // Tilt of the line's top edge, in pixel space.
            if obs.boundingBox.width > 0.15 {
                let dx = Double(obs.topRight.x - obs.topLeft.x) * aspect
                let dy = Double(obs.topRight.y - obs.topLeft.y)
                angles.append(atan2(dy, dx) * 180 / .pi)
            }
        }

        var m = Measurements()
        m.textBoxes = lines.map(\.box)
        if !lines.isEmpty {
            m.meanConfidence = lines.map(\.confidence).reduce(0, +) / Float(lines.count)
        }
        if angles.count >= 3 {
            m.skewDegrees = angles.sorted()[angles.count / 2]
        }
        if let gray = ImageFiles.grayscalePixels(image, maxSide: 1200) {
            let ink = inkStats(pixels: gray.pixels, width: gray.width, height: gray.height)
            m.edgeInk = ink.edges
            m.darkRatio = ink.total
        }

        var check = evaluate(m)
        if let paper = paperRequest.results?.first, paper.confidence > 0.5 {
            check.paperOutline = [paper.topLeft, paper.topRight, paper.bottomRight, paper.bottomLeft]
        }
        return Analysis(check: check, lines: lines)
    }

    /// Dark-pixel share along each edge and overall. `pixels` is grayscale, top row first.
    static func inkStats(pixels: [UInt8], width w: Int, height h: Int) -> (edges: [PageCheck.Edge: Double], total: Double) {
        let strip = min(min(w, h), max(2, Int(Double(min(w, h)) * 0.004)))
        func darkShare(xs: Range<Int>, ys: Range<Int>) -> Double {
            var dark = 0, count = 0
            for y in ys {
                let row = y * w
                for x in xs {
                    if pixels[row + x] < darkLevel { dark += 1 }
                    count += 1
                }
            }
            return count == 0 ? 0 : Double(dark) / Double(count)
        }
        let edges: [PageCheck.Edge: Double] = [
            .top: darkShare(xs: 0..<w, ys: 0..<strip),
            .bottom: darkShare(xs: 0..<w, ys: (h - strip)..<h),
            .left: darkShare(xs: 0..<strip, ys: 0..<h),
            .right: darkShare(xs: (w - strip)..<w, ys: 0..<h),
        ]
        return (edges, darkShare(xs: 0..<w, ys: 0..<h))
    }

    /// Turns measurements into issues the user sees.
    static func evaluate(_ m: Measurements) -> PageCheck {
        var check = PageCheck()

        // 1. Text running into the border means part of the page is almost certainly missing.
        var textEdges = Set<PageCheck.Edge>()
        for box in m.textBoxes {
            if box.maxY >= 1 - edgeMargin { textEdges.insert(.top) }
            if box.minY <= edgeMargin { textEdges.insert(.bottom) }
            if box.minX <= edgeMargin { textEdges.insert(.left) }
            if box.maxX >= 1 - edgeMargin { textEdges.insert(.right) }
        }
        for edge in PageCheck.Edge.allCases where textEdges.contains(edge) {
            check.issues.append(.init(
                severity: .error,
                message: textAtEdgeMessage(edge),
                edge: edge
            ))
        }

        // 2. Ink along the border (drawings, stamps, handwriting Vision didn't read) may also be cut off.
        for edge in PageCheck.Edge.allCases where !textEdges.contains(edge) {
            if let share = m.edgeInk[edge], share > edgeInkThreshold {
                check.issues.append(.init(
                    severity: .warning,
                    message: inkAtEdgeMessage(edge),
                    edge: edge
                ))
            }
        }

        // 3. Tilted page.
        if let skew = m.skewDegrees, abs(skew) > 2 {
            check.issues.append(.init(
                severity: .warning,
                message: String(localized: "The page is tilted by about \(Int(abs(skew).rounded()))°. Straighten it against the scanner's corner mark and rescan."),
                edge: nil
            ))
        }

        // 4. Blank or unreadable page.
        if m.textBoxes.isEmpty {
            if m.darkRatio < 0.0005 {
                check.issues.append(.init(severity: .warning, message: String(localized: "The page looks blank. Check it was placed face down."), edge: nil))
            } else {
                check.issues.append(.init(severity: .warning, message: String(localized: "No text was found on this page."), edge: nil))
            }
        } else if let conf = m.meanConfidence, conf < 0.5, m.textBoxes.count >= 3 {
            check.issues.append(.init(
                severity: .warning,
                message: String(localized: "The text was hard to read, which is common for handwriting. Check and correct the text below."),
                edge: nil
            ))
        }
        return check
    }

    // Whole sentences per edge, so each language can phrase the edge naturally.
    private static func textAtEdgeMessage(_ edge: PageCheck.Edge) -> String {
        switch edge {
        case .top: return String(localized: "Text runs into the top edge, so part of the page is probably cut off. Move the page and rescan.")
        case .bottom: return String(localized: "Text runs into the bottom edge, so part of the page is probably cut off. Move the page and rescan.")
        case .left: return String(localized: "Text runs into the left edge, so part of the page is probably cut off. Move the page and rescan.")
        case .right: return String(localized: "Text runs into the right edge, so part of the page is probably cut off. Move the page and rescan.")
        }
    }

    private static func inkAtEdgeMessage(_ edge: PageCheck.Edge) -> String {
        switch edge {
        case .top: return String(localized: "There is ink right at the top edge. Check that nothing is cut off there.")
        case .bottom: return String(localized: "There is ink right at the bottom edge. Check that nothing is cut off there.")
        case .left: return String(localized: "There is ink right at the left edge. Check that nothing is cut off there.")
        case .right: return String(localized: "There is ink right at the right edge. Check that nothing is cut off there.")
        }
    }

    static func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? []
    }
}
