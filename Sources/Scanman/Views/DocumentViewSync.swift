import SwiftUI
import AppKit

/// The document text's views kept in step: the page the scan shows and where on it, the
/// selected image (shown alike on the scan and in the preview), and the place at the top of
/// the text (for switching between Markdown and Preview). Held by `DocumentTextView` without
/// observing it, so scrolling redraws only the scan.
@MainActor
final class DocumentViewSync: ObservableObject {
    /// Where the scan goes: the follow point (its page, how far into it, and its page map,
    /// which `ScrollSync.scanY(following:figures:lines:)` follows on the scan).
    struct Target: Equatable {
        var point: ScrollSync.FollowPoint
        var page: Int { point.position.page }
        /// The reading line's place in the text view (0 top, 1 bottom): the place found on
        /// the scan goes to the same place in the scan's view.
        var line: Double { point.line }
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
    var topSource: TextPlaces.SourcePoint?

    private var token = 0
    private var pending: Task<Void, Never>?
    /// When the reading line first left the shown page, while the scan hasn't followed yet.
    private var leftPageAt: Duration?
    /// The time the page changes go by (the real clock; one moved by hand in tests).
    private let clock: SyncClock

    init(clock: SyncClock? = nil) {
        self.clock = clock ?? RealClock.shared
    }
    /// How long scrolling must settle before the scan goes to another page, so pages don't
    /// flicker past.
    private static let pageChangeDelay: Duration = .milliseconds(120)
    /// The longest the scan waits to go to another page while the scrolling goes on.
    private static let pageChangeMaxDelay: Duration = .milliseconds(300)

    /// The user scrolled the text: the scan follows. Within a page right away; to another page
    /// once the scrolling settles a moment, so pages don't flicker past, but at the latest
    /// `pageChangeMaxDelay` after the reading line left the page, so that steady scrolling
    /// doesn't leave the scan behind.
    func textScrolled(to point: ScrollSync.FollowPoint) {
        pending?.cancel()
        if point.position.page == page {
            leftPageAt = nil
            // Nothing new to follow: no update.
            if let target, target.point == point { return }
            show(point)
            return
        }
        // Followed right to the page's edge and on to the next page: no flicker to avoid, so
        // at once, or the scan would lag behind on a page short in the text.
        if let last = target, last.page == page, Self.reachedEdge(of: last.point.map, toward: point.position.page - page) {
            leftPageAt = nil
            show(point)
            return
        }
        let now = clock.now
        let left = leftPageAt ?? now
        leftPageAt = left
        let delay = min(Self.pageChangeDelay, max(.zero, left + Self.pageChangeMaxDelay - now))
        let clock = clock
        pending = Task { [weak self] in
            try? await clock.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.show(point)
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

    private func show(_ point: ScrollSync.FollowPoint) {
        leftPageAt = nil
        let forward = target.flatMap { last in Self.direction(from: last, to: point) }
        token += 1
        selection.scanFollowed(toPage: point.position.page)
        page = point.position.page
        target = Target(point: point, forward: forward, token: token)
    }

    /// Which way the text went from `last` to `point`: by page, then by how far into the page,
    /// then by the reading line's place on its page's map (within one line of the text); at the
    /// very same place, the same way as before.
    static func direction(from last: Target, to point: ScrollSync.FollowPoint) -> Bool? {
        let now = point.position, before = last.point.position
        if now.page != before.page { return now.page > before.page }
        if now.fraction != before.fraction { return now.fraction > before.fraction }
        if let y = point.map?.y, let lastY = last.point.map?.y, y != lastY { return y > lastY }
        return last.forward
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

    /// The user clicked the text (not an image): the scan goes to the clicked line, placed as
    /// when following it there (`NSTextView.followPoint`), and an image selection ends; until
    /// the text is scrolled.
    func textClicked(_ point: ScrollSync.FollowPoint) {
        pending?.cancel()
        selection.textClicked()
        show(point)
    }

    /// The cursor moved to another page: the scan shows it, as before.
    func cursorMoved(toPage page: Int) {
        pending?.cancel()
        leftPageAt = nil
        target = nil
        self.page = page
    }
}

/// Reads a `DocumentViewSync` for a part of a view that doesn't observe it itself.
struct DocumentViewSyncReader<Content: View>: View {
    @ObservedObject var sync: DocumentViewSync
    @ViewBuilder let content: (DocumentViewSync) -> Content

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
