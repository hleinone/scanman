import SwiftUI
import AppKit

/// The document text's scroll state shared by its views: the page the scan shows, where on
/// it, and the place at the top of the text (for switching between Markdown and Preview).
/// Held by `DocumentTextView` without observing it, so scrolling redraws only the scan.
@MainActor
final class TextScrollSync: ObservableObject {
    /// Where the scan scrolls to on page `page`: `fraction` of the way through its text.
    struct Target: Equatable {
        var page: Int
        var fraction: Double
        /// The text at the top, to find on the scan.
        var snippet: String
        var token: Int
    }

    /// The page the scan shows (1-based).
    @Published private(set) var page = 1
    @Published private(set) var target: Target?
    /// The Markdown at the top of the text, whichever way it's shown.
    var topSource: ScrollSync.SourcePoint?

    private var token = 0
    private var pending: Task<Void, Never>?

    /// The user scrolled the text: the scan follows. Within a page right away; to another page
    /// once the scrolling settles a moment, so pages don't flicker past.
    func textScrolled(to position: ScrollSync.PagePosition, snippet: String) {
        pending?.cancel()
        if position.page == page {
            show(position, snippet)
            return
        }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            self?.show(position, snippet)
        }
    }

    private func show(_ position: ScrollSync.PagePosition, _ snippet: String) {
        token += 1
        page = position.page
        target = Target(page: position.page, fraction: position.fraction, snippet: snippet, token: token)
    }

    /// The cursor moved to another page: the scan shows it, as before.
    func cursorMoved(toPage page: Int) {
        pending?.cancel()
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

    /// The scrolling now comes from the user: the scroll wheel or trackpad (with its
    /// momentum), the scroll bar, a drag in the text, or the page keys.
    var isUserScrolling: Bool {
        if Date().timeIntervalSince(lastScrollWheel) < 0.3 { return true }
        guard let event = NSApp.currentEvent, event.window === window else { return false }
        switch event.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp, .swipe, .magnify:
            return bounds.contains(convert(event.locationInWindow, from: nil))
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
    /// Some text from the top of the visible text on, to find it on the scan.
    var topVisibleSnippet: String {
        let string = self.string as NSString
        let top = topVisibleCharacter
        return string.substring(with: NSRange(location: top, length: min(80, string.length - top)))
    }

    /// The character at the top of the visible text: the start of the top line, even when
    /// only part of it shows.
    var topVisibleCharacter: Int {
        guard let layoutManager, let textContainer, (string as NSString).length > 0 else { return 0 }
        let visible = visibleRect
        let point = CGPoint(x: textContainerOrigin.x + 1, y: max(visible.minY - textContainerOrigin.y, 0) + 1)
        let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
        return layoutManager.characterIndexForGlyph(at: glyph)
    }

    /// Scrolls so that the line with character `index` is at the top.
    func scrollToTop(character index: Int) {
        guard let layoutManager, let textContainer, let scroll = enclosingScrollView else { return }
        let length = (string as NSString).length
        guard length > 0 else { return }
        layoutManager.ensureLayout(for: textContainer)
        let glyph = layoutManager.glyphIndexForCharacter(at: min(max(index, 0), length - 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin.y = line.minY + textContainerOrigin.y
        if line.minY <= 0 { bounds.origin.y = 0 }
        clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }
}
