import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImageFileError: LocalizedError {
    case unreadable(URL)
    case unwritable(URL)

    var errorDescription: String? {
        switch self {
        case .unreadable(let url): return String(localized: "Couldn't read the image \(url.lastPathComponent).")
        case .unwritable(let url): return String(localized: "Couldn't write the image \(url.lastPathComponent).")
        }
    }
}

enum ImageFiles {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "tif", "tiff", "heic", "bmp"]

    /// The image upright: a file with an EXIF orientation (photos, some imported scans) is
    /// turned the way the previews and the AI upload show it, so OCR boxes, page checks, gap
    /// locations and the PDF all match what the user sees.
    static func load(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw ImageFileError.unreadable(url) }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if orientation != 1,
           let w = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let h = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue {
            if let upright = uprightImage(source, maxPixel: max(w, h), cache: true) { return upright }
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { throw ImageFileError.unreadable(url) }
        return image
    }

    /// The image turned upright (EXIF orientation applied) and scaled down so its longest side
    /// is at most `maxPixel` (never up). Used for loading, previews and the AI upload alike.
    static func uprightImage(_ source: CGImageSource, maxPixel: Int, cache: Bool = false) -> CGImage? {
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        if cache { options[kCGImageSourceShouldCacheImmediately] = true }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Dots per inch stored in the file, if any.
    static func dpi(of url: URL) -> CGFloat? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        if let d = props[kCGImagePropertyDPIWidth] as? NSNumber { return CGFloat(d.doubleValue) }
        return nil
    }

    static func writePNG(_ image: CGImage, to url: URL, dpi: CGFloat?) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw ImageFileError.unwritable(url) }
        var props: [CFString: Any] = [:]
        if let dpi {
            props[kCGImagePropertyDPIWidth] = dpi
            props[kCGImagePropertyDPIHeight] = dpi
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ImageFileError.unwritable(url) }
    }

    /// JPEG data for embedding in the PDF, which keeps exported files small.
    static func jpegData(_ image: CGImage, quality: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// The image backed by JPEG data, which PDF drawing embeds as it is (keeping the PDF
    /// small); nil if it can't be encoded.
    static func jpegBacked(_ image: CGImage, quality: CGFloat) -> CGImage? {
        guard let data = jpegData(image, quality: quality), let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// JPEG of the image at `url`, scaled down so its longest side is at most `maxSide` pixels
    /// (never scaled up). Used for sending a page to the Claude API.
    static func downscaledJPEG(_ url: URL, maxSide: Int, quality: CGFloat) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = uprightImage(source, maxPixel: maxSide) else { return nil }
        return jpegData(image, quality: quality)
    }

    /// Rotates by 90 degrees.
    static func rotate(_ image: CGImage, clockwise: Bool) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(
            data: nil, width: h, height: w, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        if clockwise {
            ctx.translateBy(x: 0, y: CGFloat(w))
            ctx.rotate(by: -.pi / 2)
        } else {
            ctx.translateBy(x: CGFloat(h), y: 0)
            ctx.rotate(by: .pi / 2)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Grayscale copy, scaled so its longest side is at most `maxSide` pixels.
    /// Returns the pixel bytes (row-major, top row first) and the size.
    static func grayscalePixels(_ image: CGImage, maxSide: Int) -> (pixels: [UInt8], width: Int, height: Int)? {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        var pixels = [UInt8](repeating: 255, count: w * h)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? (pixels, w, h) : nil
    }
}

/// Small in-memory cache of downscaled images for the page list and preview.
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    func image(for url: URL, version: Int, maxPixel: Int) -> NSImage? {
        let key = "\(url.path)#\(version)#\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = ImageFiles.uprightImage(source, maxPixel: maxPixel) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(image, forKey: key)
        return image
    }
}
