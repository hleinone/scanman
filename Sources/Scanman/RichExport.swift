import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Exports the set's Markdown text with its images: as Markdown or HTML next to an images
/// folder, or as the text of the PDF from the document text. Image tags
/// (`![…](figure:ID)`) are resolved to crops of the full-resolution scans here, and only here.
enum RichExport {
    /// An image tag's image: the source page (1-based), the area, the scan, and the crop's
    /// file name (`p3-fig1.jpg`, numbered per page in reading order).
    struct ResolvedFigure: Equatable {
        var page: Int
        var figure: Figure
        var imageURL: URL
        var fileName: String
    }

    static let imagesFolderName = "images"

    // MARK: Resolving image tags

    /// The figures the blocks' image tags refer to, by figure id. `pages` are the
    /// set's pages in order; a page without its image file has no images to give.
    static func resolve(_ blocks: [DocumentText.Block], pages: [(figures: [Figure], imageURL: URL?)]) -> [String: ResolvedFigure] {
        var resolved: [String: ResolvedFigure] = [:]
        var perPage: [Int: Int] = [:]
        for target in blocks.flatMap(\.imageTargets) {
            guard let id = Markdown.figureID(target: target), resolved[id] == nil,
                  let index = pages.firstIndex(where: { $0.figures.contains { $0.id == id } }),
                  let url = pages[index].imageURL,
                  let figure = pages[index].figures.first(where: { $0.id == id }) else { continue }
            let n = (perPage[index] ?? 0) + 1
            perPage[index] = n
            resolved[id] = ResolvedFigure(page: index + 1, figure: figure, imageURL: url, fileName: "p\(index + 1)-fig\(n).jpg")
        }
        return resolved
    }

    // MARK: Images

    /// The area cut out of the full-resolution scan, perspective-corrected into an upright
    /// rectangle when its corners aren't a rectangle.
    static func crop(_ figure: Figure, from url: URL) throws -> CGImage {
        let image = try ImageFiles.load(url)
        guard let cropped = QuadImage.crop(image, quad: figure.quad) else { throw ImageFileError.unreadable(url) }
        return cropped
    }

    /// Crops of all resolved figures as JPEG files in `folder`, named by `fileName`.
    static func writeCrops(_ resolved: [String: ResolvedFigure], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for item in resolved.values {
            let image = try crop(item.figure, from: item.imageURL)
            guard let data = ImageFiles.jpegData(image, quality: 0.9) else { throw ImageFileError.unreadable(item.imageURL) }
            try data.write(to: folder.appendingPathComponent(item.fileName))
        }
    }

    /// Crops in memory, for the PDF.
    static func crops(_ resolved: [String: ResolvedFigure]) -> [String: CGImage] {
        resolved.compactMapValues { try? crop($0.figure, from: $0.imageURL) }
    }

    /// A copy for the PDF: at most `maxSide` pixels (about 300 dpi at the largest size shown)
    /// and backed by JPEG data, which PDF drawing embeds as JPEG. Keeps the PDF small.
    static func compactForPDF(_ image: CGImage, maxSide: Int = 1800) -> CGImage {
        var source = image
        let longest = max(image.width, image.height)
        if longest > maxSide {
            let scale = Double(maxSide) / Double(longest)
            let w = max(1, Int(Double(image.width) * scale)), h = max(1, Int(Double(image.height) * scale))
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                if let scaled = ctx.makeImage() { source = scaled }
            }
        }
        return ImageFiles.jpegBacked(source, quality: 0.85) ?? source
    }
}
