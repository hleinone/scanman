import AppKit

/// Small pictures of image areas, cropped from the page previews, for the text editors.
enum FigureThumbnails {
    struct Source: Hashable {
        var id: String
        var imageURL: URL
        var imageVersion: Int
        var rect: CGRect
    }

    static func sources(for page: Page, imageURL: URL) -> [Source] {
        page.figureList.map { Source(id: $0.id, imageURL: imageURL, imageVersion: page.imageVersion, rect: $0.rect) }
    }

    /// Thumbnails by figure id, at most `maxSide` points. Off the main thread.
    static func make(_ sources: [Source], maxSide: CGFloat = 128) async -> [String: NSImage] {
        await Task.detached(priority: .utility) {
            var result: [String: NSImage] = [:]
            for source in sources {
                guard let preview = ThumbnailCache.shared.image(for: source.imageURL, version: source.imageVersion, maxPixel: 1400),
                      let image = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                let w = CGFloat(image.width), h = CGFloat(image.height)
                let crop = CGRect(x: source.rect.minX * w, y: source.rect.minY * h,
                                  width: source.rect.width * w, height: source.rect.height * h).integral
                guard let cropped = image.cropping(to: crop), cropped.width > 0, cropped.height > 0 else { continue }
                let scale = min(maxSide / CGFloat(cropped.width), maxSide / CGFloat(cropped.height), 1)
                result[source.id] = NSImage(cgImage: cropped, size: CGSize(width: CGFloat(cropped.width) * scale,
                                                                          height: CGFloat(cropped.height) * scale))
            }
            return result
        }.value
    }
}

/// The text editors' text view: TextKit 1, drawing each image placeholder line with a
/// thumbnail of its area, and "ghost" lines for suggested areas where their placeholder would
/// go, with a ✓ to keep them. The drawings are not part of the text, so find, spell checking
/// and saving see only the text. The room for them comes from paragraph styles (`restyle`).
final class EditorTextView: NSTextView {
    /// A suggestion shown where its placeholder would go: before line `beforeLine`.
    struct Ghost: Equatable {
        var id: String
        var beforeLine: Int
    }

    static let thumbnailSize = CGSize(width: 64, height: 48)
    static let placeholderIndent: CGFloat = 78
    static let placeholderLineHeight: CGFloat = 58
    static let ghostHeight: CGFloat = 56
    static let ghostGap: CGFloat = 6

    var thumbnails: [String: NSImage] = [:] { didSet { needsDisplay = true } }
    var ghosts: [Ghost] = []
    var onKeepGhost: (String) -> Void = { _ in }

    // MARK: Geometry

    private func lines() -> [NSRange] { DocumentEditor.lineRanges(in: string as NSString) }

    /// The line fragment (with any space before it) and the used rect of a line, in view coordinates.
    private func rects(of line: NSRange) -> (fragment: CGRect, used: CGRect)? {
        guard let layout = layoutManager, layout.numberOfGlyphs > 0 else { return nil }
        let paragraph = (string as NSString).paragraphRange(for: NSRange(location: line.location, length: 0))
        let glyphs = layout.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
        guard glyphs.location < layout.numberOfGlyphs else { return nil }
        let origin = textContainerOrigin
        let fragment = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let used = layout.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        return (fragment.offsetBy(dx: origin.x, dy: origin.y), used.offsetBy(dx: origin.x, dy: origin.y))
    }

    /// Where each ghost is drawn: in the room after the line before it (`restyle` makes it),
    /// or in the top inset for ghosts before the first line.
    func ghostRects() -> [(ghost: Ghost, rect: CGRect)] {
        let lines = lines()
        var stacked: [Int: Int] = [:]
        let step = Self.ghostHeight + Self.ghostGap
        let width = bounds.width - textContainerOrigin.x * 2 - 8
        return ghosts.compactMap { ghost in
            let k = stacked[ghost.beforeLine, default: 0]
            stacked[ghost.beforeLine] = k + 1
            let top: CGFloat
            if ghost.beforeLine == 0 || lines.isEmpty {
                top = textContainerInset.height - CGFloat(ghosts.filter { $0.beforeLine == 0 }.count) * step
            } else if let r = rects(of: lines[min(ghost.beforeLine, lines.count) - 1]) {
                top = r.used.maxY + Self.ghostGap
            } else {
                return nil
            }
            return (ghost, CGRect(x: textContainerOrigin.x + 4, y: top + CGFloat(k) * step, width: width, height: Self.ghostHeight))
        }
    }

    func keepButtonRect(in ghostRect: CGRect) -> CGRect {
        CGRect(x: ghostRect.maxX - 30, y: ghostRect.midY - 11, width: 22, height: 22)
    }

    // MARK: Drawing

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        let s = string as NSString
        for line in lines() {
            guard let id = Markdown.figureID(inLine: s.substring(with: line)), let r = rects(of: line) else { continue }
            let band = CGRect(x: r.fragment.minX + 2, y: r.used.minY + 1, width: r.fragment.width - 4, height: r.used.height - 2)
            guard band.intersects(rect) else { continue }
            NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: band, xRadius: 6, yRadius: 6).fill()
            drawThumbnail(thumbnails[id], in: CGRect(x: band.minX + 4, y: band.midY - Self.thumbnailSize.height / 2,
                                                     width: Self.thumbnailSize.width, height: Self.thumbnailSize.height))
        }
        for (ghost, r) in ghostRects() where r.intersects(rect) {
            let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            NSColor.systemOrange.withAlphaComponent(0.08).setFill()
            path.fill()
            path.setLineDash([4, 3], count: 2, phase: 0)
            path.lineWidth = 1
            NSColor.systemOrange.withAlphaComponent(0.8).setStroke()
            path.stroke()
            drawThumbnail(thumbnails[ghost.id], in: CGRect(x: r.minX + 4, y: r.midY - Self.thumbnailSize.height / 2,
                                                           width: Self.thumbnailSize.width, height: Self.thumbnailSize.height))
            let label = NSAttributedString(string: String(localized: "Suggested image area: keep it to put it in the text"), attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
            let size = label.size()
            label.draw(at: CGPoint(x: r.minX + Self.thumbnailSize.width + 14, y: r.midY - size.height / 2))
            let button = keepButtonRect(in: r)
            NSColor.systemGreen.setFill()
            NSBezierPath(ovalIn: button).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold).applying(.init(paletteColors: [.white]))
            NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?.withSymbolConfiguration(config)?
                .draw(in: button.insetBy(dx: 5, dy: 5), from: .zero, operation: .sourceOver, fraction: 1,
                      respectFlipped: true, hints: nil)
        }
    }

    private func drawThumbnail(_ image: NSImage?, in box: CGRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else {
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
            NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?
                .draw(in: box.insetBy(dx: box.width * 0.3, dy: box.height * 0.25), from: .zero, operation: .sourceOver,
                      fraction: 0.6, respectFlipped: true, hints: nil)
            return
        }
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let r = CGRect(x: box.minX + (box.width - size.width) / 2, y: box.minY + (box.height - size.height) / 2,
                       width: size.width, height: size.height)
        image.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: r).stroke()
    }

    // MARK: Keeping a suggestion

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let (ghost, _) = ghostRects().first(where: { keepButtonRect(in: $0.rect).insetBy(dx: -3, dy: -3).contains(p) }) {
            onKeepGhost(ghost.id)
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: Going to a placeholder

    /// Selects the placeholder line of figure `id` and scrolls it into view, without taking
    /// the keyboard. Returns false if the text has no such line.
    @discardableResult
    func reveal(figure id: String) -> Bool {
        let s = string as NSString
        guard let line = lines().first(where: { Markdown.figureID(inLine: s.substring(with: $0)) == id }) else { return false }
        setSelectedRange(line)
        scrollRangeToVisible(line)
        showFindIndicator(for: line)
        return true
    }

    /// The figure whose placeholder line the cursor is on.
    var figureAtCursor: String? {
        let s = string as NSString
        let location = min(selectedRange().location, s.length)
        guard s.length > 0 else { return nil }
        let line = s.lineRange(for: NSRange(location: min(location, s.length - 1), length: 0))
        let text = s.substring(with: line).trimmingCharacters(in: .newlines)
        return Markdown.figureID(inLine: text)
    }
}
