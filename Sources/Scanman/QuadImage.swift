import CoreGraphics
import CoreImage
import Vision

/// Image work on four-cornered areas: cutting one out as an upright rectangle (perspective
/// corrected), and finding a photo's real, possibly skewed, edges near an area.
enum QuadImage {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    /// The area cut out of `image` as an upright rectangle. A rectangle is cropped as it is;
    /// any other shape is perspective-corrected (its corners become the result's corners).
    static func crop(_ image: CGImage, quad: Quad) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        if quad.isRectangle {
            let r = quad.boundingBox
            let rect = CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h).integral
                .intersection(CGRect(x: 0, y: 0, width: w, height: h))
            guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }
            return image.cropping(to: rect)
        }
        // Core Image has its origin at the bottom-left.
        func vector(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: (1 - p.y) * h) }
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        filter.setValue(vector(quad.topLeft), forKey: "inputTopLeft")
        filter.setValue(vector(quad.topRight), forKey: "inputTopRight")
        filter.setValue(vector(quad.bottomRight), forKey: "inputBottomRight")
        filter.setValue(vector(quad.bottomLeft), forKey: "inputBottomLeft")
        guard let output = filter.outputImage else { return nil }
        let extent = output.extent.integral
        guard extent.width >= 1, extent.height >= 1 else { return nil }
        return context.createCGImage(output, from: extent)
    }

    /// The corners of a rectangular photo or card that Vision finds around `quad` (searched in
    /// the area plus a margin), if it finds one confidently and it's close to the area;
    /// otherwise nil, so nothing changes unexpectedly.
    static func detectedQuad(in image: CGImage, near quad: Quad) -> Quad? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let box = quad.boundingBox
        let pad: CGFloat = 0.1
        let region = box.insetBy(dx: -box.width * pad, dy: -box.height * pad)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixels = CGRect(x: region.minX * w, y: region.minY * h, width: region.width * w, height: region.height * h).integral
        guard let cut = image.cropping(to: pixels) else { return nil }
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 3
        request.minimumConfidence = 0.6
        request.minimumSize = 0.5
        request.minimumAspectRatio = 0.1
        request.maximumAspectRatio = 1
        request.quadratureTolerance = 30
        guard (try? VNImageRequestHandler(cgImage: cut, options: [:]).perform([request])) != nil else { return nil }
        // Back to page coordinates (origin top-left).
        func page(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (pixels.minX + p.x * pixels.width) / w, y: (pixels.minY + (1 - p.y) * pixels.height) / h)
        }
        let candidates = (request.results ?? []).map { r in
            Quad(topLeft: page(r.topLeft), topRight: page(r.topRight), bottomRight: page(r.bottomRight), bottomLeft: page(r.bottomLeft))
        }
        return candidates
            .filter { FigureEditing.isUsable($0) && Figure.overlap($0.boundingBox, box) > 0.6 }
            .max { Figure.overlap($0.boundingBox, box) < Figure.overlap($1.boundingBox, box) }
    }
}
