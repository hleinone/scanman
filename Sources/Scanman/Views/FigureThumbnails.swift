import AppKit
import SwiftUI

/// Small pictures of image areas, cropped from the page previews, for the text editors.
enum FigureThumbnails {
    struct Source: Hashable {
        var id: String
        var imageURL: URL
        var imageVersion: Int
        var quad: Quad
    }

    /// The image areas of `pages` whose scans are there.
    @MainActor
    static func sources(for pages: [Page], in set: DocumentSet) -> [Source] {
        pages.filter { !set.isImageMissing($0.id) }.flatMap { page in
            page.figureList.map { Source(id: $0.id, imageURL: set.url(for: page), imageVersion: page.imageVersion, quad: $0.quad) }
        }
    }

    /// Thumbnails by figure id, at most `maxSide` pixels. Off the main thread.
    static func make(_ sources: [Source], maxSide: CGFloat) async -> [String: CGImage] {
        await Task.detached(priority: .utility) {
            var result: [String: CGImage] = [:]
            for source in sources {
                guard let preview = ThumbnailCache.shared.image(for: source.imageURL, version: source.imageVersion, maxPixel: 1400),
                      let image = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                // The same perspective-corrected crop as the export, from the preview.
                guard let cropped = QuadImage.crop(image, quad: source.quad), cropped.width > 0, cropped.height > 0 else { continue }
                let scale = min(maxSide / CGFloat(cropped.width), maxSide / CGFloat(cropped.height), 1)
                result[source.id] = scale < 1 ? scaled(cropped, by: scale) ?? cropped : cropped
            }
            return result
        }.value
    }

    private static func scaled(_ image: CGImage, by scale: CGFloat) -> CGImage? {
        let w = max(1, Int(CGFloat(image.width) * scale)), h = max(1, Int(CGFloat(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}

extension View {
    /// Keeps `images` the thumbnails (by figure id) of the image areas in `sources`, for a
    /// Markdown preview.
    func figureThumbnails(_ sources: [FigureThumbnails.Source], into images: Binding<[String: CGImage]>) -> some View {
        task(id: sources) { images.wrappedValue = await FigureThumbnails.make(sources, maxSide: 900) }
    }
}
