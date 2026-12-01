import SwiftUI
import AppKit

/// The document text's scroll state shared by its views: the page the scan shows, where on
/// it, and the place at the top of the text (for switching between Markdown and Preview).
/// Held by `DocumentTextView` without observing it, so scrolling redraws only the scan.
@MainActor
final class TextScrollSync: ObservableObject {
    /// Where the scan scrolls to on page `page`: `fraction` of the way through its text.
    struct Target: Equatable {
        /// What's at the reading line: its page, the text and image there
        /// (`ScrollSync.scanY(following:figures:lines:)` finds it on the scan).
        var reading: ScrollSync.Reading
        var page: Int { reading.position.page }
        var fraction: Double { reading.position.fraction }
        /// The text at the reading line, to find on the scan.
        var snippet: String { reading.snippet }
        /// The reading line's place in the text view (0 top, 1 bottom): the text found on the
        /// scan goes to the same place in the scan's view.
        var line: Double { reading.line }
        /// Which way the text was scrolled to get here: forward (down), back (up), or not
        /// known (nil). The scan doesn't move against it (`ScanFollow`).
        var forward: Bool?
        var token: Int
    }

    /// The page the scan shows (1-based).
    @Published private(set) var page = 1
    @Published private(set) var target: Target?
    /// The selected image, shown alike on the scan and in the preview (`FigureSelection`).
    @Published private(set) var selection = FigureSelection()
    /// The Markdown at the top of the text, whichever way it's shown.
    var topSource: ScrollSync.SourcePoint?

    private var token = 0
    private var pending: Task<Void, Never>?
    /// When the reading line first left the shown page, while the scan hasn't followed yet.
    private var leftPageAt: ContinuousClock.Instant?
    /// How long scrolling must settle before the scan goes to another page, so pages don't
    /// flicker past.
    private static let pageChangeDelay: Duration = .milliseconds(120)
    /// The longest the scan waits to go to another page while the scrolling goes on.
    private static let pageChangeMaxDelay: Duration = .milliseconds(300)

    /// The user scrolled the text: the scan follows. Within a page right away; to another page
    /// once the scrolling settles a moment, so pages don't flicker past, but at the latest
    /// `pageChangeMaxDelay` after the reading line left the page, so that steady scrolling
    /// doesn't leave the scan behind.
    func textScrolled(to reading: ScrollSync.Reading) {
        pending?.cancel()
        if reading.position.page == page {
            leftPageAt = nil
            // Nothing new to follow: no update.
            if let target, target.reading == reading { return }
            show(reading)
            return
        }
        // Followed right to the page's edge and on to the next page: no flicker to avoid, so
        // at once, or the scan would lag behind on a page short in the text.
        if let last = target, last.page == page, Self.reachedEdge(of: last.reading.map, toward: reading.position.page - page) {
            leftPageAt = nil
            show(reading)
            return
        }
        let now = ContinuousClock.now
        let left = leftPageAt ?? now
        leftPageAt = left
        let delay = min(Self.pageChangeDelay, max(.zero, left + Self.pageChangeMaxDelay - now))
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.show(reading)
        }
    }

    /// How near its page's edge (in text view points) the reading line must have been for
    /// the scan to go on to the next page at once.
    static let edgeReach = 24.0

    /// Whether `map`'s reading line was at its page's bottom (`step` 1: on to the next page)
    /// or top (-1: back to the page before).
    static func reachedEdge(of map: ScrollSync.PageMap?, toward step: Int) -> Bool {
        guard let map, let first = map.knots.first, let last = map.knots.last else { return false }
        switch step {
        case 1: return map.y >= last.y - edgeReach
        case -1: return map.y <= first.y + edgeReach
        default: return false
        }
    }

    private func show(_ reading: ScrollSync.Reading) {
        leftPageAt = nil
        let forward = target.flatMap { last -> Bool? in
            let now = reading.position, before = (page: last.page, fraction: last.fraction)
            if now.page != before.page { return now.page > before.page }
            // Still at the same place in the stored text (say, a line not on the scan): the
            // same way as before.
            if now.fraction == before.fraction { return last.forward }
            return now.fraction > before.fraction
        }
        token += 1
        selection.scanFollowed(toPage: reading.position.page)
        page = reading.position.page
        target = Target(reading: reading, forward: forward, token: token)
    }

    /// Selects image `figure` on page `page` (nil clears): the scan shows that page.
    func select(_ figure: String?, page: Int?) {
        // An explicit selection wins over a follow still waiting to happen.
        pending?.cancel()
        leftPageAt = nil
        selection.select(figure, page: page)
        if let page = selection.page { cursorMoved(toPage: page) }
    }

    func modeSwitched() { selection.modeSwitched() }

    /// The page the scan shows: the selected image's, else the followed one.
    var shownPage: Int { selection.shownPage(following: page) }

    /// The user clicked the text (not an image): the scan goes to the clicked text's page,
    /// aligned as when following, and an image selection ends; until the text is scrolled.
    func textClicked(_ reading: ScrollSync.Reading) {
        pending?.cancel()
        selection.textClicked()
        show(reading)
    }

    /// The cursor moved to another page: the scan shows it, as before.
    func cursorMoved(toPage page: Int) {
        pending?.cancel()
        leftPageAt = nil
        target = nil
        self.page = page
    }
}

/// Reads a `TextScrollSync` for a part of a view that doesn't observe it itself.
struct ScrollSyncReader<Content: View>: View {
    @ObservedObject var sync: TextScrollSync
    @ViewBuilder let content: (TextScrollSync) -> Content

    var body: some View { content(sync) }
}

/// The text views' scroll view: tells when the user is scrolling it (rather than the
/// program, for example to show the cursor or a found word).
final class SyncScrollView: NSScrollView {
    private var lastScrollWheel = Date.distantPast

    override func scrollWheel(with event: NSEvent) {
        lastScrollWheel = Date()
        super.scrollWheel(with: event)
    }

    /// While set, scrolling is the app's own (showing a selected image, keeping the place).
    private var programmatic = 0

    /// Runs `scroll`, which scrolls the text for the app, not counting as the user's.
    func scrollProgrammatically(_ scroll: () -> Void) {
        programmatic += 1
        defer { programmatic -= 1 }
        scroll()
    }

    /// The scrolling now comes from the user: the scroll wheel or trackpad (with its
    /// momentum), dragging the scroll bar, dragging in the text past its edge, or the page
    /// keys. A click doesn't scroll by itself: what it makes the app scroll (bringing a
    /// selected image into view) is the app's.
    var isUserScrolling: Bool {
        guard programmatic == 0 else { return false }
        if Date().timeIntervalSince(lastScrollWheel) < 0.3 { return true }
        guard let event = NSApp.currentEvent, event.window === window else { return false }
        let point = convert(event.locationInWindow, from: nil)
        switch event.type {
        case .leftMouseDown, .leftMouseUp:
            // On the scroll bar's track.
            return verticalScroller.map { $0.frame.contains(point) } ?? false
        case .leftMouseDragged, .swipe:
            return bounds.contains(point)
        case .keyDown:
            // Home, Page Up, End, Page Down.
            guard [115, 116, 119, 121].contains(event.keyCode),
                  let responder = window?.firstResponder as? NSView else { return false }
            return responder.isDescendant(of: self)
        default:
            return false
        }
    }

    /// Calls `action` whenever the text scrolls. Returns the observer, to remove.
    func observeScrolling(_ action: @escaping () -> Void) -> NSObjectProtocol {
        contentView.postsBoundsChangedNotifications = true
        return NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                      object: contentView, queue: .main) { _ in action() }
    }
}

extension NSTextView {
    /// Some text from character `index` on, to find it on the scan: up to the end of its
    /// paragraph, so that at the end of a page it doesn't run into the page marker and the
    /// next page's text.
    func snippet(at index: Int) -> String { ScrollSync.snippet(in: string as NSString, at: index) }

    /// What the scan follows at the reading line `line`: the reading line's line, from its
    /// start, and how far into it the reading line is, by its characters, so the scan moves
    /// on smoothly as the text scrolls. `sourceOffset` maps a character to the stored text's.
    /// On an image (`figure` tells, for a line's first character), the reading line goes
    /// down through it.
    func reading(atLine line: Double, in source: NSString, atTop: Bool,
                 sourceOffset: (Int) -> Int = { $0 }, figure: (Int) -> String? = { _ in nil }) -> ScrollSync.Reading {
        let place = visibleLine(at: line)
        let advance = place.passed * Double(place.length)
        let offset = sourceOffset(place.start + Int(advance))
        return ScrollSync.Reading(position: ScrollSync.readingPosition(at: offset, in: source, atTop: atTop),
                                  snippet: snippet(at: place.start), line: line, advance: advance,
                                  figure: figure(place.start), figurePassed: place.passed)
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
        return (clip.bounds.minY - minY, max(maxY - minY, 0), clip.bounds.height)
    }

    /// Scrolled to the very top: its first line fully shows (the margin above it may not).
    var isScrolledToTop: Bool { (scrollExtent?.offset ?? 0) <= textContainerInset.height + 0.5 }

    /// The reading line's place in the visible text (`ScrollSync.readingLine`).
    var readingLine: Double {
        guard let extent = scrollExtent else { return ScrollSync.readingLineBase }
        return ScrollSync.readingLine(scrollOffset: extent.offset, contentHeight: extent.range + extent.visible,
                                      visibleHeight: extent.visible)
    }

    /// The line at `fraction` of the visible height (0 the top): its first character, its
    /// length, and how far down it the height is (0 its top, 1 its bottom). As the text
    /// scrolls, `passed` goes smoothly through each line.
    func visibleLine(at fraction: Double) -> (start: Int, length: Int, passed: Double) {
        guard let layoutManager, let textContainer, (string as NSString).length > 0 else { return (0, 0, 0) }
        let visible = visibleRect
        let y = fraction >= 1 ? visible.maxY - 2 : visible.minY + visible.height * fraction
        let point = CGPoint(x: textContainerOrigin.x + 1, y: max(y - textContainerOrigin.y, 0) + 1)
        let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
        var glyphs = NSRange()
        let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphs)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let passed = rect.height > 0 ? min(max((y - textContainerOrigin.y - rect.minY) / rect.height, 0), 1) : 0
        return (characters.location, characters.length, passed)
    }

    /// The reading line's page, block by block (`ScrollSync.PageMap`; `blocks` are ranges in
    /// this view's text and in `source`): the page's top edge at its marker (or the top of
    /// the text), each block's top, and its bottom edge at the next marker (or the end of the
    /// text). `figure` tells the image a block is, by its first character.
    func pageMap(atLine line: Double, blocks: [ScrollSync.Span], source: NSString,
                 figure: (Int) -> String?) -> ScrollSync.PageMap? {
        guard !blocks.isEmpty, let layoutManager, let textContainer, (string as NSString).length > 0 else { return nil }
        let length = (string as NSString).length
        func top(_ span: ScrollSync.Span) -> Double {
            Double(layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: min(span.preview.location, length - 1)),
                                                  effectiveRange: nil).minY)
        }
        func isMarker(_ span: ScrollSync.Span) -> Bool {
            span.source.location < source.length && source.character(at: span.source.location) == DocumentText.markerPrefixUnit
        }
        func anchor(_ span: ScrollSync.Span) -> ScrollSync.Anchor {
            ScrollSync.Anchor(snippet: snippet(at: span.preview.location),
                              fraction: ScrollSync.pagePosition(at: span.source.location, in: source).fraction,
                              figure: figure(span.preview.location))
        }
        let visible = visibleRect
        let y = Double(visible.minY + visible.height * line - textContainerOrigin.y)
        // The block whose top is last at or above the reading line, and its page's blocks.
        let index = blocks.lastIndex { top($0) <= y }
        // The page's marker: at or before the reading line's block (none: the first page).
        var marker: Int?
        if let index {
            var i = index
            while i >= 0, !isMarker(blocks[i]) { i -= 1 }
            marker = i >= 0 ? i : nil
        }
        let page = marker.map { ScrollSync.pagePosition(at: blocks[$0].source.location, in: source).page } ?? 1
        var knots = [ScrollSync.Knot(y: marker.map { top(blocks[$0]) } ?? -Double(textContainerOrigin.y), anchor: .pageTop)]
        var next = (marker ?? -1) + 1
        while next < blocks.count, !isMarker(blocks[next]) {
            knots.append(.init(y: top(blocks[next]), anchor: anchor(blocks[next])))
            next += 1
        }
        let bottom = next < blocks.count ? top(blocks[next]) : Double(layoutManager.usedRect(for: textContainer).maxY)
        knots.append(.init(y: max(bottom, knots.last?.y ?? bottom), anchor: .pageBottom))
        return ScrollSync.PageMap(knots: knots, y: y, page: page)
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

    /// The start of the line with character `index`.
    func lineStart(ofCharacter index: Int) -> Int {
        guard let layoutManager, (string as NSString).length > 0 else { return 0 }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(max(index, 0), (string as NSString).length - 1))
        var line = NSRange()
        layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        return layoutManager.characterIndexForGlyph(at: line.location)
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
