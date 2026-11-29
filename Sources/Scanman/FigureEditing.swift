import CoreGraphics

/// Geometry for editing image areas: which part of an area a point grabs, and the area after
/// a drag. Everything normalized (0...1), origin top-left. Pure, unit tested.
enum FigureEditing {
    /// The edges a drag moves: none means the whole area moves.
    struct Edges: OptionSet, Hashable {
        let rawValue: Int
        static let left = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let top = Edges(rawValue: 4)
        static let bottom = Edges(rawValue: 8)
        static let body: Edges = []
    }

    /// Smallest area, as a share of the page's width and height.
    static let minSize: CGFloat = 0.02

    /// The part of `rect` at `point`: its edges or corners within `grab` (the handle size,
    /// normalized for the current zoom), or its body; nil outside it.
    static func part(at point: CGPoint, of rect: CGRect, grab: CGSize) -> Edges? {
        let outer = rect.insetBy(dx: -grab.width, dy: -grab.height)
        guard outer.contains(point) else { return nil }
        var edges: Edges = []
        if abs(point.x - rect.minX) <= grab.width { edges.insert(.left) }
        else if abs(point.x - rect.maxX) <= grab.width { edges.insert(.right) }
        if abs(point.y - rect.minY) <= grab.height { edges.insert(.top) }
        else if abs(point.y - rect.maxY) <= grab.height { edges.insert(.bottom) }
        if edges.isEmpty && !rect.contains(point) { return nil }
        return edges
    }

    /// `rect` after dragging `edges` (or the whole area) by `delta`, kept on the page and at
    /// least `minSize` big.
    static func dragged(_ rect: CGRect, edges: Edges, by delta: CGVector) -> CGRect {
        if edges.isEmpty {
            let x = min(max(rect.minX + delta.dx, 0), 1 - rect.width)
            let y = min(max(rect.minY + delta.dy, 0), 1 - rect.height)
            return CGRect(x: x, y: y, width: rect.width, height: rect.height)
        }
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        if edges.contains(.left) { minX = min(max(minX + delta.dx, 0), maxX - minSize) }
        if edges.contains(.right) { maxX = max(min(maxX + delta.dx, 1), minX + minSize) }
        if edges.contains(.top) { minY = min(max(minY + delta.dy, 0), maxY - minSize) }
        if edges.contains(.bottom) { maxY = max(min(maxY + delta.dy, 1), minY + minSize) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The area between two points of a drag, clamped to the page.
    static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        func clamp(_ p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1)) }
        let p = clamp(a), q = clamp(b)
        return CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
    }

    /// Whether a drawn area is big enough to keep (otherwise the drag was a click).
    static func isBigEnough(_ rect: CGRect) -> Bool {
        rect.width >= minSize && rect.height >= minSize
    }
}
