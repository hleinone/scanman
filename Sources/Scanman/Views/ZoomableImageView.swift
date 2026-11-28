import SwiftUI
import AppKit

/// What a page check marks on the page: the detected paper outline (normalized, origin
/// bottom-left, as in `PageCheck`) and the edges flagged as cut off.
struct PageMarks: Equatable {
    var paperOutline: [CGPoint] = []
    var flaggedEdges: Set<PageCheck.Edge> = []
    /// Red rather than orange edges.
    var severe = false

    init(check: PageCheck?) {
        paperOutline = check?.paperOutline ?? []
        flaggedEdges = check?.flaggedEdges ?? []
        severe = check?.worst == .error
    }
}

/// The whole page in a native scroll view: drag to move, scroll or pinch to zoom around the
/// pointer, double-click to switch between the whole page and the gap, and commands to zoom
/// and to centre on a point.
struct ZoomableImageView: NSViewRepresentable {
    /// How the page is sized in the view. While it's `.page` or `.width` the view keeps to it
    /// as it resizes; zooming by hand switches to `.none` until a Fit button is used again.
    enum FitMode: String {
        case page, width, none
    }

    struct Command: Equatable {
        enum Kind { case none, zoomIn, zoomOut, fit, fitWidth }
        var kind: Kind
        var token: Int
    }

    let image: CGImage
    /// Normalized, origin bottom-left.
    let focus: CGPoint?
    let focusToken: Int
    let command: Command
    /// Marks drawn over the page, kept aligned at every zoom.
    var marks: PageMarks? = nil
    /// Zoom (relative to fitting the page) a double-click goes to.
    var doubleClickZoom: CGFloat = gapZoom
    /// The last fit chosen with the Fit buttons (`.page` or `.width`); a new view starts with
    /// it. Set when a Fit button is used.
    @Binding var preferredFit: FitMode

    static let gapZoom: CGFloat = 2.75
    /// Most zoom, relative to fitting the whole page.
    static let maxZoom: CGFloat = 8

    final class Coordinator {
        var focusToken = -1
        var commandToken = 0
        var started = false
        var mode: FitMode = .page
        var resizeObserver: NSObjectProtocol?

        deinit {
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        }
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.mode = preferredFit == .none ? .page : preferredFit
        return coordinator
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = ZoomScrollView()
        scroll.contentView = CenteringClipView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.allowsMagnification = true
        scroll.drawsBackground = false
        let page = PageView(image: image)
        page.frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        scroll.documentView = page

        let coordinator = context.coordinator
        scroll.onManualZoom = { [weak coordinator] in coordinator?.mode = .none }
        // Keep to the fit mode whenever the visible area's size changes: the view resizing,
        // or scroll bars appearing (with a mouse) and taking some of it.
        scroll.contentView.postsFrameChangedNotifications = true
        coordinator.resizeObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak scroll, weak coordinator] _ in
            guard let scroll, let coordinator else { return }
            Self.sizeChanged(scroll, coordinator)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let page = scroll.documentView as? PageView else { return }
        let focus = focus, zoomTo = doubleClickZoom
        if page.marks != marks {
            page.marks = marks
            page.needsDisplay = true
        }
        let coordinator = context.coordinator
        page.onDoubleClick = { [weak scroll, weak coordinator] point in
            guard let scroll, let page = scroll.documentView else { return }
            coordinator?.mode = .none
            let fit = Self.fitMagnification(scroll)
            guard fit > 0 else { return }
            if scroll.magnification > fit * 1.05 {
                Self.animate(scroll, to: fit, center: CGPoint(x: page.bounds.midX, y: page.bounds.midY))
            } else {
                let target = focus.map { CGPoint(x: $0.x * page.bounds.width, y: (1 - $0.y) * page.bounds.height) } ?? point
                Self.animate(scroll, to: fit * zoomTo, center: target)
            }
        }
        let command = command, focusToken = focusToken, preferredFit = $preferredFit
        // Sizes are known only after layout, so act on the next run loop turn.
        DispatchQueue.main.async {
            // Before the first layout the view has no size yet; the first resize starts it.
            guard Self.sizeChanged(scroll, coordinator) else { return }
            let fit = Self.fitMagnification(scroll)
            if command.token != coordinator.commandToken {
                coordinator.commandToken = command.token
                switch command.kind {
                case .zoomIn:
                    coordinator.mode = .none
                    Self.animate(scroll, to: scroll.magnification * 1.5, center: nil)
                case .zoomOut:
                    coordinator.mode = .none
                    Self.animate(scroll, to: max(scroll.magnification / 1.5, fit), center: nil)
                case .fit, .fitWidth:
                    let mode: FitMode = command.kind == .fit ? .page : .width
                    let fromFit = coordinator.mode == .page
                    coordinator.mode = mode
                    preferredFit.wrappedValue = mode
                    Self.apply(mode, to: scroll, animated: true, fromFit: fromFit)
                case .none: break
                }
            }
            if focusToken != coordinator.focusToken, let focus {
                coordinator.focusToken = focusToken
                coordinator.mode = .none
                let point = CGPoint(x: focus.x * page.bounds.width, y: (1 - focus.y) * page.bounds.height)
                Self.animate(scroll, to: max(fit * Self.gapZoom, scroll.magnification), center: point)
            }
        }
    }

    /// Keeps to the fit mode after the visible area got (or changed) its size. The first time
    /// the area has a size, the page starts in the fit mode. Returns false while there's no
    /// size yet.
    @discardableResult
    private static func sizeChanged(_ scroll: NSScrollView, _ coordinator: Coordinator) -> Bool {
        guard fitMagnification(scroll) > 0 else { return false }
        updateLimits(scroll)
        let first = !coordinator.started
        coordinator.started = true
        apply(coordinator.mode, to: scroll, animated: false, fromFit: first)
        return true
    }

    /// Zoom limits: from the whole page to `maxZoom` times that.
    private static func updateLimits(_ scroll: NSScrollView) {
        let fit = fitMagnification(scroll)
        guard fit > 0 else { return }
        scroll.minMagnification = fit
        scroll.maxMagnification = fit * maxZoom
    }

    /// Sizes the page for `mode`. Fit width keeps the current height on the page, or starts
    /// at the top when coming from the whole page (`fromFit`).
    private static func apply(_ mode: FitMode, to scroll: NSScrollView, animated: Bool, fromFit: Bool) {
        guard let page = scroll.documentView, page.bounds.width > 0 else { return }
        let target: (CGFloat, CGPoint)
        switch mode {
        case .none:
            return
        case .page:
            target = (fitMagnification(scroll), CGPoint(x: page.bounds.midX, y: page.bounds.midY))
        case .width:
            let m = scroll.contentSize.width / page.bounds.width
            let y = fromFit ? scroll.contentSize.height / m / 2 : scroll.contentView.bounds.midY
            target = (m, CGPoint(x: page.bounds.midX, y: y))
        }
        if animated {
            animate(scroll, to: target.0, center: target.1)
        } else {
            place(scroll, magnification: target.0, center: target.1)
        }
    }

    private static func fitMagnification(_ scroll: NSScrollView) -> CGFloat {
        guard let doc = scroll.documentView, doc.bounds.width > 0, doc.bounds.height > 0 else { return 0 }
        let visible = scroll.contentSize
        return min(visible.width / doc.bounds.width, visible.height / doc.bounds.height)
    }

    /// Zooms to `magnification`, keeping `center` (document coordinates) in the middle.
    private static func place(_ scroll: NSScrollView, magnification: CGFloat, center: CGPoint) {
        let m = min(max(magnification, scroll.minMagnification), scroll.maxMagnification)
        scroll.magnification = m
        let clip = scroll.contentView
        let size = CGSize(width: clip.frame.width / m, height: clip.frame.height / m)
        var origin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        if let doc = scroll.documentView?.bounds {
            origin.x = min(max(origin.x, 0), max(doc.width - size.width, 0))
            origin.y = min(max(origin.y, 0), max(doc.height - size.height, 0))
        }
        clip.setBoundsOrigin(clip.constrainBoundsRect(CGRect(origin: origin, size: size)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    private static func animate(_ scroll: NSScrollView, to magnification: CGFloat, center: CGPoint?) {
        let m = min(max(magnification, scroll.minMagnification), scroll.maxMagnification)
        let clip = scroll.contentView
        let target = center ?? CGPoint(x: clip.bounds.midX, y: clip.bounds.midY)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            ctx.allowsImplicitAnimation = true
            scroll.animator().magnification = m
            let size = CGSize(width: clip.frame.width / m, height: clip.frame.height / m)
            var origin = CGPoint(x: target.x - size.width / 2, y: target.y - size.height / 2)
            if let doc = scroll.documentView?.bounds {
                origin.x = min(max(origin.x, 0), max(doc.width - size.width, 0))
                origin.y = min(max(origin.y, 0), max(doc.height - size.height, 0))
            }
            clip.animator().setBoundsOrigin(origin)
        }
        scroll.reflectScrolledClipView(clip)
    }

    /// Scroll wheel and two-finger scroll zoom around the pointer instead of scrolling.
    /// (Pinch already does, through `allowsMagnification`.)
    final class ZoomScrollView: NSScrollView {
        /// Called when the user zooms with the scroll wheel or a pinch.
        var onManualZoom: () -> Void = {}

        // Marks keep their on-screen size, so redraw them after zooming.
        override var magnification: CGFloat {
            didSet { documentView?.needsDisplay = true }
        }

        override func setMagnification(_ magnification: CGFloat, centeredAt point: NSPoint) {
            super.setMagnification(magnification, centeredAt: point)
            documentView?.needsDisplay = true
        }

        override func magnify(with event: NSEvent) {
            onManualZoom()
            super.magnify(with: event)
            if event.phase == .ended || event.phase == .cancelled { documentView?.needsDisplay = true }
        }

        override func scrollWheel(with event: NSEvent) {
            var dy = event.scrollingDeltaY
            if event.isDirectionInvertedFromDevice { dy = -dy }
            guard dy != 0 else { return }
            // Trackpads send many small pixel deltas, mouse wheels a few line steps.
            let rate: CGFloat = event.hasPreciseScrollingDeltas ? 0.01 : 0.12
            let m = min(max(magnification * exp(dy * rate), minMagnification), maxMagnification)
            guard m != magnification else { return }
            onManualZoom()
            setMagnification(m, centeredAt: contentView.convert(event.locationInWindow, from: nil))
        }
    }

    /// Draws the page, top-left origin. Dragging moves the page.
    final class PageView: NSView {
        let image: CGImage
        /// Double-click at a point (document coordinates).
        var onDoubleClick: (CGPoint) -> Void = { _ in }
        var marks: PageMarks?

        init(image: CGImage) {
            self.image = image
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }

        // Open hand over the page, closed while dragging, arrow outside it.
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero, options: [.cursorUpdate, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.openHand.set()
        }

        override func mouseEntered(with event: NSEvent) {
            NSCursor.openHand.set()
        }

        override func mouseExited(with event: NSEvent) {
            NSCursor.arrow.set()
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onDoubleClick(convert(event.locationInWindow, from: nil))
                return
            }
            NSCursor.closedHand.set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let scroll = enclosingScrollView else { return }
            let clip = scroll.contentView
            let m = max(scroll.magnification, 0.0001)
            // The page follows the pointer. This view is flipped, so down is +y.
            var bounds = clip.bounds
            bounds.origin.x -= event.deltaX / m
            bounds.origin.y -= event.deltaY / m
            clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
            NSCursor.closedHand.set()
        }

        override func mouseUp(with event: NSEvent) {
            NSCursor.openHand.set()
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.saveGState()
            // CGContext draws images bottom-up; flip back for this flipped view.
            ctx.translateBy(x: 0, y: bounds.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(image, in: bounds)
            ctx.restoreGState()
            if let marks { draw(marks) }
        }

        /// The marks, in screen points whatever the zoom. This view is flipped (y down).
        private func draw(_ marks: PageMarks) {
            let m = max(enclosingScrollView?.magnification ?? 1, 0.0001)
            let w = bounds.width, h = bounds.height
            if marks.paperOutline.count == 4 {
                let path = NSBezierPath()
                for (i, p) in marks.paperOutline.enumerated() {
                    let point = CGPoint(x: p.x * w, y: (1 - p.y) * h)
                    if i == 0 { path.move(to: point) } else { path.line(to: point) }
                }
                path.close()
                path.lineWidth = 1.5 / m
                path.setLineDash([6 / m, 4 / m], count: 2, phase: 0)
                NSColor.systemGreen.withAlphaComponent(0.6).setStroke()
                path.stroke()
            }
            let t = 6 / m
            (marks.severe ? NSColor.systemRed : NSColor.systemOrange).withAlphaComponent(0.75).setFill()
            for edge in marks.flaggedEdges {
                switch edge {
                case .top: CGRect(x: 0, y: 0, width: w, height: t).fill()
                case .bottom: CGRect(x: 0, y: h - t, width: w, height: t).fill()
                case .left: CGRect(x: 0, y: 0, width: t, height: h).fill()
                case .right: CGRect(x: w - t, y: 0, width: t, height: h).fill()
                }
            }
        }
    }

    /// Keeps the page centred when it's smaller than the view.
    final class CenteringClipView: NSClipView {
        override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
            var rect = super.constrainBoundsRect(proposed)
            guard let doc = documentView else { return rect }
            if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
            if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
            return rect
        }
    }
}

/// Fit Page and Fit Width, as a small overlay in a corner of a zoomable page. The pointer is
/// an arrow over them, and the open hand again when it moves back onto the page.
struct ZoomFitButtons: View {
    @Binding var command: ZoomableImageView.Command

    var body: some View {
        HStack(spacing: 2) {
            button("Fit Page", systemImage: "arrow.down.right.and.arrow.up.left", .fit,
                   help: "Show the whole page")
            button("Fit Width", systemImage: "arrow.left.and.right", .fitWidth,
                   help: "Fill the width with the page")
        }
        .padding(3)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(8)
        .onHover { inside in (inside ? NSCursor.arrow : NSCursor.openHand).set() }
    }

    private func button(_ title: LocalizedStringKey, systemImage: String,
                        _ kind: ZoomableImageView.Command.Kind, help: LocalizedStringKey) -> some View {
        Button {
            command = .init(kind: kind, token: command.token + 1)
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .focusable(false)
        .help(help)
    }
}
