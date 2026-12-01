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
/// pointer, double-click to zoom in or back out (to `focus`, when given), and commands to zoom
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

    /// Scroll so that `y` (normalized, 0 at the top of the page) is at `at` of the view's
    /// height (0 the top, 1 the bottom), as far as the page goes, at the same zoom; only when
    /// the page is taller than the view. A new `token` asks again.
    struct Follow: Equatable {
        var y: Double
        var at: Double
        /// Which way the text scrolled (`ScanFollow.offset`); nil: not known.
        var forward: Bool? = nil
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
    /// Image areas drawn over the page.
    var figures: [Figure] = []
    var onFigureChanged: (String, Quad) -> Void = { _, _ in }
    /// Sovita kulmat: fit the selected area's corners to the photo's edges.
    var onFigureSnap: (String) -> Void = { _ in }
    var onFigureRemoved: (String) -> Void = { _ in }
    /// The selected image (its tag has the text cursor, or it was clicked): its area is
    /// editable (corners, edges, remove) and scrolled into view. Selecting is what starts
    /// editing; there's no separate mode.
    var selectedFigure: String? = nil
    /// An image tag without an area: the scan is in crosshair mode, and a drag draws its area.
    var drawFigure: String? = nil
    var onFigureDrawn: (String, CGRect) -> Void = { _, _ in }
    /// Drawing `drawFigure`'s area given up (Escape, or a click without a drag).
    var onDrawCancelled: (String) -> Void = { _ in }
    /// An area clicked on the scan (selected), or nil (a click elsewhere let it go).
    var onFigureSelected: (String?) -> Void = { _ in }
    /// Where to scroll to, following the text.
    var follow: Follow? = nil
    /// Where the scan was on the page before: a new view starts there (`ScanPlacement`), and
    /// keeps it up to date.
    var placement: ScanPlacementMemory? = nil
    /// The time the easing goes by (the real clock; one moved by hand in tests).
    var clock: SyncClock = RealClock.shared
    /// The page's number in the document, for `placement`.
    var pageNumber = 0

    static let gapZoom: CGFloat = 2.75
    /// Most zoom, relative to fitting the whole page.
    static let maxZoom: CGFloat = 8

    final class Coordinator {
        var focusToken = -1
        var commandToken = 0
        var started = false
        var mode: FitMode = .page
        var resizeObserver: NSObjectProtocol?
        var followToken: Int?
        /// A follow not yet done (the view had no size yet).
        var pendingFollow: Follow?
        /// Where the page before was, for this one to start from.
        var entry: ScanPlacement?
        var placement: ScanPlacementMemory?
        var pageNumber = 0
        var scrollObserver: NSObjectProtocol?
        /// Where the last follow sent the scan (its scroll offset), while the user hasn't
        /// moved it since.
        var lastFollow: CGFloat?
        /// Eases the scan to where a follow sends it.
        var easer: FollowEaser?
        var clock: SyncClock?

        deinit {
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
            if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        }

        /// Keeps `placement` up to date with where the page shows.
        @MainActor
        func record(_ scroll: NSScrollView) {
            guard started, let placement, let page = scroll.documentView else { return }
            if let current = ScanPlacement.current(fit: mode, magnification: scroll.magnification,
                                                   visible: scroll.contentView.bounds, pageSize: page.bounds.size,
                                                   viewWidth: scroll.contentSize.width, page: pageNumber) {
                placement.last = current
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.mode = preferredFit == .none ? .page : preferredFit
        coordinator.placement = placement
        coordinator.pageNumber = pageNumber
        coordinator.clock = clock
        if let last = placement?.last {
            coordinator.entry = last
            coordinator.mode = last.fit
        }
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
        scroll.contentView.postsBoundsChangedNotifications = true
        coordinator.scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak scroll, weak coordinator] _ in
            guard let scroll, let coordinator else { return }
            MainActor.assumeIsolated { coordinator.record(scroll) }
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
        if page.figures != figures { page.figures = figures }
        page.onChange = onFigureChanged
        page.onSnap = onFigureSnap
        page.onRemove = onFigureRemoved
        page.onSelect = onFigureSelected
        page.onDrawn = onFigureDrawn
        page.onDrawCancelled = onDrawCancelled
        if page.drawID != drawFigure { page.drawID = drawFigure }
        if page.activeID != selectedFigure { page.activeID = selectedFigure }
        let coordinator = context.coordinator
        coordinator.placement = placement
        coordinator.pageNumber = pageNumber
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
        if let follow, follow.token != coordinator.followToken {
            coordinator.followToken = follow.token
            coordinator.pendingFollow = follow
        }
        // Sizes are known only after layout, so act on the next run loop turn.
        DispatchQueue.main.async {
            // Before the first layout the view has no size yet; the first resize starts it.
            guard Self.sizeChanged(scroll, coordinator) else { return }
            Self.applyFollow(scroll, coordinator)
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
        if first, let entry = coordinator.entry, let page = scroll.documentView {
            // Where the page before was: the same zoom and left edge, from the top or bottom.
            let place = entry.entering(page: coordinator.pageNumber, pageSize: page.bounds.size,
                                       viewSize: scroll.contentSize)
            scroll.magnification = min(max(place.magnification, scroll.minMagnification), scroll.maxMagnification)
            let clip = scroll.contentView
            clip.setBoundsOrigin(clip.constrainBoundsRect(CGRect(origin: place.origin, size: clip.bounds.size)).origin)
            scroll.reflectScrolledClipView(clip)
            // Following the text on this page goes on from here (top or bottom), eased.
            coordinator.lastFollow = clip.bounds.minY
        } else {
            apply(coordinator.mode, to: scroll, animated: false, fromFit: first)
        }
        coordinator.started = true
        if first {
            (scroll as? ZoomScrollView)?.isSized = true
            applyFollow(scroll, coordinator)
            (scroll.documentView as? PageView)?.revealPending()
        }
        return true
    }

    /// Scrolls to the pending follow: the page's `y` at its place in the view, never against
    /// the way the text scrolls, eased there (`ScanFollow`); the first one on a page at once.
    /// Not while the user is moving or zooming the page, and not when the whole height shows.
    private static func applyFollow(_ scroll: NSScrollView, _ coordinator: Coordinator) {
        guard let follow = coordinator.pendingFollow, let page = scroll.documentView, page.bounds.height > 0 else { return }
        coordinator.pendingFollow = nil
        if (scroll as? ZoomScrollView)?.isInteracting == true {
            coordinator.easer?.stop()
            coordinator.lastFollow = nil
            return
        }
        let clip = scroll.contentView
        guard page.bounds.height * scroll.magnification > clip.frame.height + 1 else { return }
        var bounds = clip.bounds
        bounds.origin.y = follow.y * page.bounds.height - bounds.height * min(max(follow.at, 0), 1)
        let target = clip.constrainBoundsRect(bounds).origin.y
        // Moved since by the user (or resized): start from where it is.
        if let last = coordinator.lastFollow, coordinator.easer?.isRunning != true, abs(clip.bounds.minY - last) > 1 {
            coordinator.lastFollow = nil
        }
        let y = ScanFollow.offset(target: target, last: coordinator.lastFollow, forward: follow.forward)
        if coordinator.lastFollow == nil {
            bounds.origin.y = y
            clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
        } else if y != coordinator.lastFollow {
            let easer = coordinator.easer ?? FollowEaser(clock: coordinator.clock ?? RealClock.shared)
            coordinator.easer = easer
            easer.move(scroll, to: y)
        }
        coordinator.lastFollow = y
    }

    /// Moves the scan smoothly to a scroll offset, a step every frame (`ScanFollow.eased`).
    @MainActor
    final class FollowEaser {
        private weak var scroll: NSScrollView?
        private var target: CGFloat = 0
        /// Where the ease has got to (the view rounds its offset to whole pixels).
        private var current: CGFloat?
        /// Stops the frames, while they come.
        private var timer: (() -> Void)?
        private let clock: SyncClock
        private var last: Duration = .zero

        init(clock: SyncClock) { self.clock = clock }

        func move(_ scroll: NSScrollView, to y: CGFloat) {
            if self.scroll !== scroll || timer == nil { current = scroll.contentView.bounds.minY }
            self.scroll = scroll
            target = y
            guard timer == nil else { return }
            last = clock.now
            timer = clock.everyFrame { [weak self] in self?.step() }
        }

        var isRunning: Bool { timer != nil }

        func stop() {
            timer?()
            timer = nil
        }

        private func step() {
            guard let scroll, (scroll as? ZoomScrollView)?.isInteracting != true else { return stop() }
            let now = clock.now
            let clip = scroll.contentView
            var bounds = clip.bounds
            let y = ScanFollow.eased(from: current ?? bounds.minY, to: target, dt: (now - last).seconds)
            current = y
            bounds.origin.y = y
            last = now
            clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
            if y == target { stop() }
        }

        deinit { MainActor.assumeIsolated { timer?() } }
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
        /// The mouse is down on the page (moving it, or an image area).
        var dragging = false
        /// The page has been sized to its fit mode the first time.
        var isSized = false
        private var gestureUntil = Date.distantPast
        /// The user is moving or zooming the page right now.
        var isInteracting: Bool { dragging || Date() < gestureUntil }

        // Marks keep their on-screen size, so redraw them after zooming.
        override var magnification: CGFloat {
            didSet { documentView?.needsDisplay = true }
        }

        override func setMagnification(_ magnification: CGFloat, centeredAt point: NSPoint) {
            super.setMagnification(magnification, centeredAt: point)
            documentView?.needsDisplay = true
        }

        override func magnify(with event: NSEvent) {
            gestureUntil = Date().addingTimeInterval(0.4)
            onManualZoom()
            super.magnify(with: event)
            if event.phase == .ended || event.phase == .cancelled { documentView?.needsDisplay = true }
        }

        override func scrollWheel(with event: NSEvent) {
            // While drawing an area (a drag draws), the trackpad's two-finger scroll moves the
            // page; the mouse wheel and pinching still zoom.
            if (documentView as? PageView)?.drawID != nil, event.hasPreciseScrollingDeltas {
                return super.scrollWheel(with: event)
            }
            var dy = event.scrollingDeltaY
            if event.isDirectionInvertedFromDevice { dy = -dy }
            guard dy != 0 else { return }
            gestureUntil = Date().addingTimeInterval(0.4)
            // Trackpads send many small pixel deltas, mouse wheels a few line steps.
            let rate: CGFloat = event.hasPreciseScrollingDeltas ? 0.01 : 0.12
            let m = min(max(magnification * exp(dy * rate), minMagnification), maxMagnification)
            guard m != magnification else { return }
            onManualZoom()
            setMagnification(m, centeredAt: contentView.convert(event.locationInWindow, from: nil))
        }
    }

    /// Draws the page, top-left origin, with its marks and image areas. Dragging moves the
    /// page; on the selected area's corners and edges it reshapes the area; while an area is
    /// being drawn (`drawID`) it draws it.
    final class PageView: NSView {
        let image: CGImage
        /// Double-click at a point (document coordinates).
        var onDoubleClick: (CGPoint) -> Void = { _ in }
        var marks: PageMarks?

        var figures: [Figure] = [] {
            didSet {
                if let pending = pendingSelection,
                   let added = figures.first(where: { Figure.overlap($0.rect, pending) > 0.98 }) {
                    selectedID = added.id
                    pendingSelection = nil
                }
                if let id = selectedID, !figures.contains(where: { $0.id == id }) { selectedID = nil }
                // The active area just got drawn (or came back with Undo).
                if selectedID == nil, let id = activeID, drag == nil, figures.contains(where: { $0.id == id }) {
                    quietly { selectedID = id }
                }
                needsDisplay = true
            }
        }
        var onChange: (String, Quad) -> Void = { _, _ in }
        var onSnap: (String) -> Void = { _ in }
        var onRemove: (String) -> Void = { _ in }
        var onSelect: (String?) -> Void = { _ in }
        var onDrawn: (String, CGRect) -> Void = { _, _ in }
        /// Drawing `drawID`'s area was given up (Escape, or a click without a drag).
        var onDrawCancelled: (String) -> Void = { _ in }

        /// The area whose tag has the text cursor. It becomes the selected one (without
        /// telling `onSelect`, the text already knows) and is scrolled into view.
        var activeID: String? {
            didSet {
                guard activeID != oldValue else { return }
                // Leaving the tag mid-drag keeps the area being dragged.
                if drag == nil { quietly { selectedID = activeID.flatMap { id in figures.contains { $0.id == id } ? id : nil } } }
                if let id = activeID, let figure = figures.first(where: { $0.id == id }) { reveal(figure.rect) }
                needsDisplay = true
            }
        }

        /// While set, a drag draws the area of this (area-less) figure.
        var drawID: String? {
            didSet {
                if drawID == nil, case .draw = drag { drag = nil; live = nil }
                needsDisplay = true
                window?.invalidateCursorRects(for: self)
            }
        }

        private var notifiesSelection = true
        private func quietly(_ change: () -> Void) {
            notifiesSelection = false
            change()
            notifiesSelection = true
        }

        private(set) var selectedID: String? {
            didSet {
                needsDisplay = true
                if selectedID != oldValue, notifiesSelection { onSelect(selectedID) }
            }
        }

        /// An area to bring into view once the view has its size.
        private var pendingReveal: CGRect?

        /// Moves the page (never zooming, so the fit mode stays) so that `rect` (normalized)
        /// is in view, as far as it fits. Before the view has its size (a new page), it waits
        /// for `revealPending`.
        private func reveal(_ rect: CGRect) {
            guard let scroll = enclosingScrollView, bounds.width > 0, scroll.contentView.bounds.width > 0,
                  (scroll as? ZoomScrollView)?.isSized ?? true else {
                pendingReveal = rect
                return
            }
            pendingReveal = nil
            let clip = scroll.contentView
            guard let origin = ZoomableImageView.panRevealing(viewRect(rect), visible: clip.bounds, margin: 12 / magnification) else { return }
            clip.setBoundsOrigin(clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
            scroll.reflectScrolledClipView(clip)
        }

        /// The view got its size: bring the active area into view if it was waiting.
        func revealPending() {
            if let rect = pendingReveal { reveal(rect) }
        }
        private enum Drag {
            /// Mouse down, not moved yet: a click, or the start of panning.
            case press(at: CGPoint)
            case pan
            case draw(start: CGPoint)
            case grab(id: String, part: FigureEditing.Part, start: CGPoint, original: Quad)
        }
        private var drag: Drag?
        /// The area being drawn or changed, while the mouse is down (id nil for a new one).
        private var live: (id: String?, quad: Quad)?
        /// A just-drawn area, selected once it arrives in `figures`.
        private var pendingSelection: CGRect?

        init(image: CGImage) {
            self.image = image
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }
        /// With an area selected (Delete, Escape) or one being drawn (Escape).
        override var acceptsFirstResponder: Bool { selectedID != nil || drawID != nil }

        private var magnification: CGFloat { max(enclosingScrollView?.magnification ?? 1, 0.0001) }

        /// A point in the view as a normalized page point (origin top-left).
        private func normalized(_ event: NSEvent) -> CGPoint {
            let p = convert(event.locationInWindow, from: nil)
            return CGPoint(x: p.x / max(bounds.width, 1), y: p.y / max(bounds.height, 1))
        }

        /// A size in screen points as a normalized size at the current zoom.
        private func normalizedSize(_ points: CGFloat) -> CGSize {
            CGSize(width: points / magnification / max(bounds.width, 1),
                   height: points / magnification / max(bounds.height, 1))
        }

        private func viewPoints(_ q: Quad) -> [CGPoint] {
            q.points.map { CGPoint(x: $0.x * bounds.width, y: $0.y * bounds.height) }
        }

        private func viewRect(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * bounds.width, y: r.minY * bounds.height,
                   width: r.width * bounds.width, height: r.height * bounds.height)
        }

        // MARK: Buttons on the selected area

        private static let buttonSize: CGFloat = 20

        private enum Button { case remove, snap }

        /// Centres (view coordinates) of the selected area's buttons, right to left: remove,
        /// and fit corners.
        private func buttonCenters(for figure: Figure) -> [(Button, CGPoint)] {
            let r = viewRect(figure.rect)
            let s = Self.buttonSize / magnification
            // Above the top-right corner, or just inside it at the top of the page.
            let y = r.minY - s * 0.8 >= 0 ? r.minY - s * 0.8 : r.minY + s * 0.8
            let kinds: [Button] = [.remove, .snap]
            return kinds.enumerated().map { i, kind in (kind, CGPoint(x: r.maxX - s * 0.5 - CGFloat(i) * s * 1.25, y: y)) }
        }

        private func button(at event: NSEvent) -> (Button, String)? {
            guard drawID == nil, let id = selectedID, let figure = figures.first(where: { $0.id == id }) else { return nil }
            let p = convert(event.locationInWindow, from: nil)
            let radius = Self.buttonSize / magnification * 0.6
            return buttonCenters(for: figure).first { hypot(p.x - $0.1.x, p.y - $0.1.y) <= radius }.map { ($0.0, id) }
        }

        /// The selected area's handle under the pointer: a corner or an edge. Its inside isn't
        /// one: dragging there moves the page, as anywhere else.
        private func figurePart(at point: CGPoint) -> (Figure, FigureEditing.Part)? {
            guard let id = selectedID, let figure = figures.first(where: { $0.id == id }),
                  let part = FigureEditing.part(at: point, of: figure.quad, grab: normalizedSize(5)), part != .body else { return nil }
            return (figure, part)
        }

        /// The topmost area at `point`, to select with a click.
        private func figure(at point: CGPoint) -> Figure? {
            figures.reversed().first { FigureEditing.part(at: point, of: $0.quad, grab: normalizedSize(2)) != nil }
        }

        // MARK: Cursor

        // Crosshair while drawing, resize arrows over the selected area's handles, a pointing
        // hand over an area to select, the open hand elsewhere (closed while dragging).
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.cursorUpdate, .mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
                owner: self))
        }

        override func cursorUpdate(with event: NSEvent) { cursor(for: event).set() }
        override func mouseEntered(with event: NSEvent) { cursor(for: event).set() }
        override func mouseMoved(with event: NSEvent) { if drag == nil { cursor(for: event).set() } }
        override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

        private func cursor(for event: NSEvent) -> NSCursor {
            if drawID != nil { return .crosshair }
            if button(at: event) != nil { return .arrow }
            let point = normalized(event)
            let part = figurePart(at: point)?.1
            if case .corner(let i)? = part {
                if #available(macOS 15, *) {
                    let positions: [NSCursor.FrameResizePosition] = [.topLeft, .topRight, .bottomRight, .bottomLeft]
                    return .frameResize(position: positions[i], directions: .all)
                }
                return .crosshair
            }
            if case .edge(let i)? = part { return i % 2 == 0 ? .resizeUpDown : .resizeLeftRight }
            if let figure = figure(at: point), figure.id != selectedID { return .pointingHand }
            return .openHand
        }

        // MARK: Mouse and keys

        override func mouseDown(with event: NSEvent) {
            let point = normalized(event)
            // Drawing an area (Lisää kuva, or a tag without one): any drag draws it.
            if drawID != nil {
                window?.makeFirstResponder(self)
                drag = .draw(start: point)
                return
            }
            if let (kind, id) = button(at: event) {
                switch kind {
                case .remove: selectedID = nil; onRemove(id)
                case .snap: onSnap(id)
                }
                drag = nil
                return
            }
            if let (figure, part) = figurePart(at: point) {
                window?.makeFirstResponder(self)
                drag = .grab(id: figure.id, part: part, start: point, original: figure.quad)
                return
            }
            if event.clickCount == 2 && figure(at: point) == nil {
                onDoubleClick(convert(event.locationInWindow, from: nil))
                drag = nil
                return
            }
            drag = .press(at: convert(event.locationInWindow, from: nil))
        }

        override func mouseDragged(with event: NSEvent) {
            if case .press(let start) = drag {
                let p = convert(event.locationInWindow, from: nil)
                // A few points of movement make a press a drag: the page moves.
                guard hypot(p.x - start.x, p.y - start.y) * magnification > 3 else { return }
                drag = .pan
            }
            switch drag {
            case .pan:
                guard let scroll = enclosingScrollView else { return }
                let clip = scroll.contentView
                // The page follows the pointer. This view is flipped, so down is +y.
                var bounds = clip.bounds
                bounds.origin.x -= event.deltaX / magnification
                bounds.origin.y -= event.deltaY / magnification
                clip.setBoundsOrigin(clip.constrainBoundsRect(bounds).origin)
                scroll.reflectScrolledClipView(clip)
                NSCursor.closedHand.set()
            case .draw(let start):
                live = (nil, Quad(rect: FigureEditing.rect(from: start, to: normalized(event))))
                needsDisplay = true
            case .grab(let id, let part, let start, let original):
                let p = normalized(event)
                // A shape that wouldn't be convex is refused: the area stays as it last was.
                if let quad = FigureEditing.dragged(original, part: part, by: CGVector(dx: p.x - start.x, dy: p.y - start.y)) {
                    live = (id, quad)
                } else if live == nil {
                    live = (id, original)
                }
                needsDisplay = true
            case .press, nil:
                break
            }
        }

        override func mouseUp(with event: NSEvent) {
            defer {
                drag = nil
                live = nil
                needsDisplay = true
                cursor(for: event).set()
            }
            switch drag {
            case .draw:
                guard let id = drawID else { break }
                if let rect = live?.quad.boundingBox, FigureEditing.isBigEnough(rect) {
                    pendingSelection = rect
                    onDrawn(id, rect)
                } else {
                    // A click, not a drag: drawing is given up.
                    onDrawCancelled(id)
                }
            case .grab(let id, _, _, let original):
                if let quad = live?.quad, quad != original { onChange(id, quad) }
            case .press:
                // A click: on an area selects it, elsewhere lets the selected one go.
                if let figure = figure(at: normalized(event)) {
                    if figure.id != selectedID {
                        selectedID = figure.id
                        window?.makeFirstResponder(self)
                    }
                } else if selectedID != nil {
                    selectedID = nil
                }
            default:
                break
            }
        }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 53: // Esc
                if let id = drawID { onDrawCancelled(id) } else if selectedID != nil { selectedID = nil } else { super.keyDown(with: event) }
            case 51, 117: // Delete, Forward Delete
                if let id = selectedID { selectedID = nil; onRemove(id) } else { super.keyDown(with: event) }
            default:
                super.keyDown(with: event)
            }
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
            drawFigures()
        }

        /// Image areas: faint outlines, to click; the selected one filled, with handles and buttons.
        /// All areas look alike, wherever they came from. Line widths stay the same on screen at any zoom.
        private func drawFigures() {
            let m = magnification
            for figure in figures {
                let points = viewPoints(live?.id == figure.id ? live!.quad : figure.quad)
                let shape = NSBezierPath()
                shape.move(to: points[0])
                for p in points.dropFirst() { shape.line(to: p) }
                shape.close()
                let selected = figure.id == selectedID
                let color = NSColor.controlAccentColor
                if selected {
                    color.withAlphaComponent(0.18).setFill()
                    shape.fill()
                }
                let path = shape
                path.lineWidth = (selected ? 2.5 : 1) / m
                color.withAlphaComponent(selected ? 0.9 : 0.45).setStroke()
                path.stroke()
                if selected { drawHandles(points, color: color, figure: figure) }
            }
            if let live, live.id == nil {
                let path = NSBezierPath(rect: viewRect(live.quad.boundingBox))
                path.lineWidth = 1.5 / m
                path.setLineDash([5 / m, 3 / m], count: 2, phase: 0)
                NSColor.controlAccentColor.setStroke()
                path.stroke()
            }
        }

        /// Square handles on the corners (each moves on its own) and round ones on the edges'
        /// midpoints (each moves its edge).
        private func drawHandles(_ points: [CGPoint], color: NSColor, figure: Figure) {
            let m = magnification
            let size = 7 / m
            func handle(_ p: CGPoint, round: Bool) {
                let box = CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
                let path = round ? NSBezierPath(ovalIn: box) : NSBezierPath(rect: box)
                NSColor.white.setFill()
                path.fill()
                color.setStroke()
                path.lineWidth = 1 / m
                path.stroke()
            }
            for i in 0..<4 {
                let a = points[i], b = points[(i + 1) % 4]
                handle(CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), round: true)
            }
            for p in points { handle(p, round: false) }
            guard live == nil else { return }
            for (kind, center) in buttonCenters(for: figure) {
                switch kind {
                case .remove: drawButton(at: center, symbol: "xmark", color: .systemRed)
                case .snap: drawButton(at: center, symbol: "perspective", color: .systemBlue)
                }
            }
        }

        private func drawButton(at center: CGPoint, symbol: String, color: NSColor) {
            let s = Self.buttonSize / magnification
            let circle = CGRect(x: center.x - s / 2, y: center.y - s / 2, width: s, height: s)
            color.setFill()
            NSBezierPath(ovalIn: circle).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
                .applying(.init(paletteColors: [.white]))
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let inset = s * 0.25
                image.draw(in: circle.insetBy(dx: inset, dy: inset), from: .zero, operation: .sourceOver,
                           fraction: 1, respectFlipped: true, hints: nil)
            }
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

extension ZoomableImageView {
    /// The clip origin that brings `target` into view by moving the page only (never zooming):
    /// as little as needed, centring an axis the area fits in and showing its start on one it
    /// doesn't. Nil when it already shows whole.
    static func panRevealing(_ target: CGRect, visible: CGRect, margin: CGFloat = 12) -> CGPoint? {
        if visible.contains(target) { return nil }
        func axis(_ minT: CGFloat, _ maxT: CGFloat, _ minV: CGFloat, _ size: CGFloat) -> CGFloat {
            if maxT - minT + 2 * margin > size { return minT - margin }
            if minT - margin < minV { return minT - margin }
            if maxT + margin > minV + size { return maxT + margin - size }
            return minV
        }
        return CGPoint(x: axis(target.minX, target.maxX, visible.minX, visible.width),
                       y: axis(target.minY, target.maxY, visible.minY, visible.height))
    }
}
