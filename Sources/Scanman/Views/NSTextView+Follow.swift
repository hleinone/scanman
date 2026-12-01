import AppKit

/// Where things are in the document text's views (the Markdown editor and the preview), for
/// the scan to follow them (`ScrollSync`).
extension NSTextView {
    /// Some text from character `index` on, to find it on the scan: up to the end of its
    /// paragraph, so that at the end of a page it doesn't run into the page marker and the
    /// next page's text.
    func snippet(at index: Int) -> String { ScrollSync.snippet(in: string as NSString, at: index) }

    /// What the scan follows for the line at `line` of the visible height (0 the top): the
    /// reading line when scrolled, or a clicked line (`visibleFraction(ofCharacter:)`), so a
    /// click places the scan just as scrolling to it would. Its page and how far into it, by
    /// the line's first character (`sourceOffset` maps it to `source`, the stored text; at
    /// the very top, page 1's start), and its page's map (`pageMap`), along `layout`'s blocks.
    func followPoint(atLine line: Double, layout: FollowLayout, source: NSString, atTop: Bool = false,
                     sourceOffset: (Int) -> Int = { $0 }) -> ScrollSync.FollowPoint {
        let offset = sourceOffset(visibleCharacter(at: line))
        let position = atTop ? ScrollSync.PagePosition(page: 1, fraction: 0) : layout.pages(source).position(at: offset)
        let point = ScrollSync.FollowPoint(position: position, line: line)
        return point.following(pageMap(atLine: line, layout: layout))
    }

    /// The character at the top of the visible text: the start of the top line, even when
    /// only part of it shows.
    var topVisibleCharacter: Int { visibleCharacter(at: 0) }

    /// How far the text is scrolled, and how far it can be.
    private var scrollExtent: (offset: Double, range: Double, visible: Double)? {
        guard let scroll = enclosingScrollView else { return nil }
        let clip = scroll.contentView
        let document = clip.documentRect
        let minY = document.minY - clip.contentInsets.top
        let maxY = document.maxY + clip.contentInsets.bottom - clip.bounds.height
        return (Double(clip.bounds.minY - minY), Double(max(maxY - minY, 0)), Double(clip.bounds.height))
    }

    /// Scrolled to the very top: its first line fully shows (the margin above it may not).
    var isScrolledToTop: Bool { (scrollExtent?.offset ?? 0) <= textContainerInset.height + 0.5 }

    /// The reading line's place in the visible text (`ScrollSync.readingLine`).
    var readingLine: Double {
        guard let extent = scrollExtent else { return ScrollSync.readingLineBase }
        return ScrollSync.readingLine(scrollOffset: extent.offset, contentHeight: extent.range + extent.visible,
                                      visibleHeight: extent.visible)
    }

    /// The reading line's page, block by block (`ScrollSync.pageMap`): the page's top edge at
    /// its marker (or the top of the text), each block's top, and its bottom edge at the next
    /// marker (or the end of the text).
    func pageMap(atLine line: Double, layout: FollowLayout) -> ScrollSync.PageMap? {
        guard let layoutManager, let textContainer, (string as NSString).length > 0 else { return nil }
        let visible = visibleRect
        let y = Double(visible.minY + visible.height * line - textContainerOrigin.y)
        return ScrollSync.pageMap(at: y, blocks: layout.blocks, tops: layout.tops(in: self),
                                  textTop: -Double(textContainerOrigin.y),
                                  textBottom: Double(layoutManager.usedRect(for: textContainer).maxY))
    }

    /// The character starting the line at `fraction` of the visible height (0 the top).
    func visibleCharacter(at fraction: Double) -> Int {
        guard let layoutManager, let textContainer, (string as NSString).length > 0 else { return 0 }
        let visible = visibleRect
        let y = fraction >= 1 ? visible.maxY - 2 : visible.minY + visible.height * fraction
        let point = CGPoint(x: textContainerOrigin.x + 1, y: max(y - textContainerOrigin.y, 0) + 1)
        let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        // The start of that line.
        var line = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        return min(character, layoutManager.characterIndexForGlyph(at: line.location))
    }

    /// Where the line with character `index` is in the visible text (0 the top, 1 the bottom).
    func visibleFraction(ofCharacter index: Int) -> Double {
        guard let layoutManager, textContainer != nil, (string as NSString).length > 0 else { return 0 }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(max(index, 0), (string as NSString).length - 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let visible = visibleRect
        guard visible.height > 0 else { return 0 }
        return min(max((line.minY + textContainerOrigin.y - visible.minY) / visible.height, 0), 1)
    }

    /// Scrolls so that the line with character `index` is at the top.
    func scrollToTop(character index: Int) { scroll(character: index, toFraction: 0) }

    /// Scrolls so that the line with character `index` is `fraction` of the way down the
    /// visible text (as near as the text's ends allow). The app's own scrolling.
    func scroll(character index: Int, toFraction fraction: Double) {
        guard let layoutManager, let textContainer, let scroll = enclosingScrollView else { return }
        let length = (string as NSString).length
        guard length > 0 else { return }
        layoutManager.ensureLayout(for: textContainer)
        let glyph = layoutManager.glyphIndexForCharacter(at: min(max(index, 0), length - 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin.y = line.minY + textContainerOrigin.y - bounds.height * fraction
        if line.minY <= 0 { bounds.origin.y = 0 }
        let apply = {
            clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
        }
        if let scroll = scroll as? SyncScrollView { scroll.scrollProgrammatically(apply) } else { apply() }
    }
}

/// A text view's blocks for the scan to follow (`ScrollSync.FollowBlock`) and their tops in
/// the view, kept between scroll events: the blocks are made once per text (`invalidate()`
/// when it changes), their tops once per text and width (the text wraps anew at another
/// width), so a scroll asks the layout for nothing but the reading line's place.
final class FollowLayout {
    private let make: () -> [ScrollSync.FollowBlock]
    private var made: [ScrollSync.FollowBlock]?
    private var pageIndex: ScrollSync.PageIndex?
    private var cachedTops: [Double]?
    private var topsWidth: CGFloat = -1

    /// `make` makes the blocks of the text as it is then.
    init(_ make: @escaping () -> [ScrollSync.FollowBlock]) { self.make = make }

    /// The text changed (or was rendered anew): everything is found again when next needed.
    func invalidate() {
        made = nil
        pageIndex = nil
        cachedTops = nil
    }

    var blocks: [ScrollSync.FollowBlock] {
        if let made { return made }
        let blocks = make()
        made = blocks
        return blocks
    }

    /// The pages of `source`, the stored text (`ScrollSync.PageIndex`).
    func pages(_ source: NSString) -> ScrollSync.PageIndex {
        if let pageIndex, pageIndex.length == source.length { return pageIndex }
        let index = ScrollSync.PageIndex(source)
        pageIndex = index
        return index
    }

    /// Each block's top in `view` (in its text container's points).
    func tops(in view: NSTextView) -> [Double] {
        let width = view.textContainer?.size.width ?? 0
        if let cachedTops, width == topsWidth, cachedTops.count == blocks.count { return cachedTops }
        guard let layoutManager = view.layoutManager else { return [] }
        let length = (view.string as NSString).length
        let tops = blocks.map { block -> Double in
            guard length > 0 else { return 0 }
            let glyph = layoutManager.glyphIndexForCharacter(at: min(block.span.preview.location, length - 1))
            return Double(layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY)
        }
        cachedTops = tops
        topsWidth = width
        return tops
    }
}
