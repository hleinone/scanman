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
    /// Image areas drawn over the page.
    var figures: [Figure] = []
    /// When true, areas can be drawn, selected, moved, resized and removed; the page then
    /// moves with Option-drag.
    var editingFigures = false
    var onFigureAdded: (CGRect) -> Void = { _ in }
    var onFigureChanged: (String, CGRect) -> Void = { _, _ in }
    var onFigureRemoved: (String) -> Void = { _ in }
    var onFigureKept: (String) -> Void = { _ in }
    /// An area to highlight (its placeholder line has the text cursor).
    var highlightedFigure: String? = nil
    /// The area selected while editing, or nil.
    var onFigureSelected: (String?) -> Void = { _ in }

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
        if page.figures != figures { page.figures = figures }
        if page.editing != editingFigures { page.editing = editingFigures }
        page.onAdd = onFigureAdded
        page.onChange = onFigureChanged
        page.onRemove = onFigureRemoved
        page.onKeep = onFigureKept
        page.onSelect = onFigureSelected
        if page.highlightedID != highlightedFigure { page.highlightedID = highlightedFigure }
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

    /// Draws the page, top-left origin, with its marks and image areas. Dragging moves the
    /// page, or, while editing image areas, draws, moves and resizes them.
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
                needsDisplay = true
            }
        }
        var editing = false {
            didSet {
                if !editing { selectedID = nil; drag = nil; live = nil }
                needsDisplay = true
                window?.invalidateCursorRects(for: self)
            }
        }
        var onAdd: (CGRect) -> Void = { _ in }
        var onChange: (String, CGRect) -> Void = { _, _ in }
        var onRemove: (String) -> Void = { _ in }
        var onKeep: (String) -> Void = { _ in }
        var onSelect: (String?) -> Void = { _ in }
        var highlightedID: String? { didSet { needsDisplay = true } }

        private(set) var selectedID: String? {
            didSet {
                needsDisplay = true
                if selectedID != oldValue { onSelect(selectedID) }
            }
        }
        private enum Drag {
            case pan
            case draw(start: CGPoint)
            case grab(id: String, edges: FigureEditing.Edges, start: CGPoint, original: CGRect)
        }
        private var drag: Drag?
        /// The area being drawn or changed, while the mouse is down (id nil for a new one).
        private var live: (id: String?, rect: CGRect)?
        /// A just-drawn area, selected once it arrives in `figures`.
        private var pendingSelection: CGRect?

        init(image: CGImage) {
            self.image = image
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { editing }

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

        private func viewRect(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * bounds.width, y: r.minY * bounds.height,
                   width: r.width * bounds.width, height: r.height * bounds.height)
        }

        // MARK: Buttons on the selected area

        private static let buttonSize: CGFloat = 20

        /// Centres (view coordinates) of the selected area's remove and keep buttons.
        private func buttonCenters(for figure: Figure) -> (remove: CGPoint, keep: CGPoint?) {
            let r = viewRect(figure.rect)
            let s = Self.buttonSize / magnification
            // Above the top-right corner, or just inside it at the top of the page.
            let y = r.minY - s * 0.8 >= 0 ? r.minY - s * 0.8 : r.minY + s * 0.8
            let remove = CGPoint(x: r.maxX - s * 0.5, y: y)
            let keep = figure.source == .vision ? CGPoint(x: remove.x - s * 1.25, y: y) : nil
            return (remove, keep)
        }

        private enum Button { case remove, keep }

        private func button(at event: NSEvent) -> (Button, String)? {
            guard editing, let id = selectedID, let figure = figures.first(where: { $0.id == id }) else { return nil }
            let p = convert(event.locationInWindow, from: nil)
            let radius = Self.buttonSize / magnification * 0.6
            let centers = buttonCenters(for: figure)
            if hypot(p.x - centers.remove.x, p.y - centers.remove.y) <= radius { return (.remove, id) }
            if let keep = centers.keep, hypot(p.x - keep.x, p.y - keep.y) <= radius { return (.keep, id) }
            return nil
        }

        /// The area and its part under the pointer: the selected one first, then the topmost.
        private func figurePart(at point: CGPoint) -> (Figure, FigureEditing.Edges)? {
            let grab = normalizedSize(5)
            let ordered = figures.filter { $0.id == selectedID } + figures.reversed().filter { $0.id != selectedID }
            for figure in ordered {
                if let part = FigureEditing.part(at: point, of: figure.rect, grab: grab) { return (figure, part) }
            }
            return nil
        }

        // MARK: Cursor

        // Open hand over the page (crosshair while editing), closed while dragging, arrow outside.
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
            guard editing, !event.modifierFlags.contains(.option) else { return .openHand }
            if button(at: event) != nil { return .arrow }
            guard let (_, edges) = figurePart(at: normalized(event)) else { return .crosshair }
            if edges.isEmpty { return .openHand }
            let horizontal = edges.contains(.left) || edges.contains(.right)
            let vertical = edges.contains(.top) || edges.contains(.bottom)
            if horizontal && vertical {
                if #available(macOS 15, *) {
                    let position: NSCursor.FrameResizePosition = edges.contains(.top)
                        ? (edges.contains(.left) ? .topLeft : .topRight)
                        : (edges.contains(.left) ? .bottomLeft : .bottomRight)
                    return .frameResize(position: position, directions: .all)
                }
                return .crosshair
            }
            return horizontal ? .resizeLeftRight : .resizeUpDown
        }

        // MARK: Mouse and keys

        override func mouseDown(with event: NSEvent) {
            let point = normalized(event)
            let onFigure = editing ? figurePart(at: point) : nil
            if event.clickCount == 2 && onFigure == nil {
                onDoubleClick(convert(event.locationInWindow, from: nil))
                return
            }
            guard editing, !event.modifierFlags.contains(.option) else {
                drag = .pan
                NSCursor.closedHand.set()
                return
            }
            window?.makeFirstResponder(self)
            if let (kind, id) = button(at: event) {
                switch kind {
                case .remove: selectedID = nil; onRemove(id)
                case .keep: onKeep(id)
                }
                drag = nil
                return
            }
            if let (figure, edges) = onFigure {
                selectedID = figure.id
                drag = .grab(id: figure.id, edges: edges, start: point, original: figure.rect)
            } else {
                selectedID = nil
                drag = .draw(start: point)
            }
        }

        override func mouseDragged(with event: NSEvent) {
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
                live = (nil, FigureEditing.rect(from: start, to: normalized(event)))
                needsDisplay = true
            case .grab(let id, let edges, let start, let original):
                let p = normalized(event)
                live = (id, FigureEditing.dragged(original, edges: edges, by: CGVector(dx: p.x - start.x, dy: p.y - start.y)))
                if edges.isEmpty { NSCursor.closedHand.set() }
                needsDisplay = true
            case nil:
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
                if let rect = live?.rect, FigureEditing.isBigEnough(rect) {
                    pendingSelection = rect
                    onAdd(rect)
                }
            case .grab(let id, _, _, let original):
                if let rect = live?.rect, rect != original { onChange(id, rect) }
            default:
                break
            }
        }

        override func keyDown(with event: NSEvent) {
            guard editing else { return super.keyDown(with: event) }
            switch event.keyCode {
            case 51, 117: // Delete, Forward Delete
                if let id = selectedID { selectedID = nil; onRemove(id) } else { NSSound.beep() }
            case 53: // Esc
                selectedID = nil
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

        /// Image areas: faint outlines normally; filled, with handles and buttons while editing.
        /// Suggestions are orange and dashed. Line widths stay the same on screen at any zoom.
        private func drawFigures() {
            let m = magnification
            for figure in figures {
                let rect = viewRect(live?.id == figure.id ? live!.rect : figure.rect)
                let selected = editing && figure.id == selectedID
                let highlighted = figure.id == highlightedID
                let suggestion = figure.source == .vision
                let color: NSColor = suggestion ? .systemOrange : .controlAccentColor
                if editing || highlighted {
                    color.withAlphaComponent(selected || highlighted ? 0.18 : 0.1).setFill()
                    rect.fill(using: .sourceOver)
                }
                let path = NSBezierPath(rect: rect)
                path.lineWidth = (highlighted ? 3 : editing ? (selected ? 2.5 : 1.5) : 1) / m
                if suggestion { path.setLineDash([5 / m, 3 / m], count: 2, phase: 0) }
                color.withAlphaComponent(editing || highlighted ? 0.9 : 0.45).setStroke()
                path.stroke()
                if selected { drawHandles(rect, color: color, figure: figure) }
            }
            if let live, live.id == nil {
                let path = NSBezierPath(rect: viewRect(live.rect))
                path.lineWidth = 1.5 / m
                path.setLineDash([5 / m, 3 / m], count: 2, phase: 0)
                NSColor.controlAccentColor.setStroke()
                path.stroke()
            }
        }

        private func drawHandles(_ rect: CGRect, color: NSColor, figure: Figure) {
            let m = magnification
            let size = 7 / m
            for x in [rect.minX, rect.midX, rect.maxX] {
                for y in [rect.minY, rect.midY, rect.maxY] where !(x == rect.midX && y == rect.midY) {
                    let handle = CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
                    NSColor.white.setFill()
                    handle.fill()
                    color.setStroke()
                    let border = NSBezierPath(rect: handle)
                    border.lineWidth = 1 / m
                    border.stroke()
                }
            }
            guard live == nil else { return }
            let centers = buttonCenters(for: figure)
            drawButton(at: centers.remove, symbol: "xmark", color: .systemRed)
            if let keep = centers.keep { drawButton(at: keep, symbol: "checkmark", color: .systemGreen) }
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
    /// Image Areas: shown only where image areas can be edited.
    var editingFigures: Binding<Bool>? = nil

    var body: some View {
        HStack(spacing: 2) {
            if let editingFigures {
                Button {
                    editingFigures.wrappedValue.toggle()
                } label: {
                    Label("Image Areas", systemImage: editingFigures.wrappedValue
                          ? "photo.on.rectangle.angled.fill" : "photo.on.rectangle.angled")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(editingFigures.wrappedValue ? Color.accentColor : Color.primary)
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .focusable(false)
                .help("Image Areas: drag on the page to add one, drag one to move it or its edges to resize it, and press Delete to remove the selected one. Option-drag moves the page.")
                Divider().frame(height: 14)
            }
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
