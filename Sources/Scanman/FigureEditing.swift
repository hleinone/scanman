import CoreGraphics

/// Geometry for editing image areas: which part of an area a point grabs, and the area after
/// a drag. Everything normalized (0...1), origin top-left. Pure, unit tested.
enum FigureEditing {
    /// What a drag moves: the whole area, one corner (0 TL, 1 TR, 2 BR, 3 BL), or one edge
    /// (edge i joins corners i and i + 1: 0 top, 1 right, 2 bottom, 3 left).
    enum Part: Equatable {
        case body
        case corner(Int)
        case edge(Int)
    }

    /// Smallest area, as a share of the page's width and height.
    static let minSize: CGFloat = 0.02

    /// The part of `quad` at `point`: a corner or an edge within `grab` (the handle size,
    /// normalized for the current zoom), or the inside; nil outside it.
    static func part(at point: CGPoint, of quad: Quad, grab: CGSize) -> Part? {
        let p = quad.points
        func near(_ a: CGPoint) -> Bool { abs(point.x - a.x) <= grab.width && abs(point.y - a.y) <= grab.height }
        if let i = p.indices.first(where: { near(p[$0]) }) { return .corner(i) }
        // Distance to an edge, measured in handle sizes so it works for any page shape.
        func distance(to a: CGPoint, _ b: CGPoint) -> CGFloat {
            let sx = grab.width > 0 ? 1 / grab.width : 1, sy = grab.height > 0 ? 1 / grab.height : 1
            let ax = a.x * sx, ay = a.y * sy, bx = b.x * sx, by = b.y * sy, px = point.x * sx, py = point.y * sy
            let dx = bx - ax, dy = by - ay
            let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / max(dx * dx + dy * dy, 1e-12)))
            return hypot(px - (ax + t * dx), py - (ay + t * dy))
        }
        if let i = (0..<4).first(where: { distance(to: p[$0], p[($0 + 1) % 4]) <= 1 }) { return .edge(i) }
        return quad.contains(point) ? .body : nil
    }

    /// `quad` after dragging `part` by `delta`, kept on the page; nil if the result would not
    /// be a usable area (not convex, or smaller than `minSize`).
    static func dragged(_ quad: Quad, part: Part, by delta: CGVector) -> Quad? {
        var points = quad.points
        switch part {
        case .body:
            let box = quad.boundingBox
            let dx = min(max(delta.dx, -box.minX), 1 - box.maxX)
            let dy = min(max(delta.dy, -box.minY), 1 - box.maxY)
            return quad.translated(by: CGVector(dx: dx, dy: dy))
        case .corner(let i):
            points[i] = CGPoint(x: min(max(points[i].x + delta.dx, 0), 1), y: min(max(points[i].y + delta.dy, 0), 1))
        case .edge(let i):
            let j = (i + 1) % 4
            let xs = [points[i].x, points[j].x], ys = [points[i].y, points[j].y]
            let dx = min(max(delta.dx, -xs.min()!), 1 - xs.max()!)
            let dy = min(max(delta.dy, -ys.min()!), 1 - ys.max()!)
            for k in [i, j] { points[k] = CGPoint(x: points[k].x + dx, y: points[k].y + dy) }
        }
        guard let result = Quad(points: points), isUsable(result) else { return nil }
        return result
    }

    /// Convex and big enough.
    static func isUsable(_ quad: Quad) -> Bool {
        let box = quad.boundingBox
        return quad.isConvex && box.width >= minSize && box.height >= minSize && quad.area >= minSize * minSize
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
