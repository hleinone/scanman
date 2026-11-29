import CoreGraphics

/// Four corners of an image area, normalized (0...1), origin top-left, in order top-left,
/// top-right, bottom-right, bottom-left. A photo on a scan can be slanted or skewed, so the
/// corners move freely, as long as the shape stays convex. Pure, unit tested.
struct Quad: Codable, Hashable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    init(rect r: CGRect) {
        self.init(topLeft: CGPoint(x: r.minX, y: r.minY), topRight: CGPoint(x: r.maxX, y: r.minY),
                  bottomRight: CGPoint(x: r.maxX, y: r.maxY), bottomLeft: CGPoint(x: r.minX, y: r.maxY))
    }

    init?(points: [CGPoint]) {
        guard points.count == 4 else { return nil }
        self.init(topLeft: points[0], topRight: points[1], bottomRight: points[2], bottomLeft: points[3])
    }

    /// TL, TR, BR, BL.
    var points: [CGPoint] {
        get { [topLeft, topRight, bottomRight, bottomLeft] }
        set { if let q = Quad(points: newValue) { self = q } }
    }

    var boundingBox: CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    /// True for an axis-aligned rectangle (the area is cropped as is, without correction).
    var isRectangle: Bool {
        let e: CGFloat = 1e-6
        return abs(topLeft.y - topRight.y) < e && abs(bottomLeft.y - bottomRight.y) < e
            && abs(topLeft.x - bottomLeft.x) < e && abs(topRight.x - bottomRight.x) < e
    }

    /// Area (shoelace formula).
    var area: CGFloat { Self.area(points) }

    static func area(_ polygon: [CGPoint]) -> CGFloat {
        guard polygon.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for i in polygon.indices {
            let a = polygon[i], b = polygon[(i + 1) % polygon.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    /// Convex, not self-intersecting, and with its corners in order (clockwise on screen).
    var isConvex: Bool {
        let p = points
        var sign: CGFloat = 0
        for i in 0..<4 {
            let a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            if abs(cross) < 1e-9 { return false }
            if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
        }
        // In y-down coordinates TL → TR → BR → BL turns the same way as a rectangle does.
        return sign > 0
    }

    func contains(_ point: CGPoint) -> Bool {
        let p = points
        var inside = false
        var j = 3
        for i in 0..<4 {
            if (p[i].y > point.y) != (p[j].y > point.y),
               point.x < (p[j].x - p[i].x) * (point.y - p[i].y) / (p[j].y - p[i].y) + p[i].x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Area of the part of `rect` inside the quad (the rect clipped by the convex quad).
    func intersectionArea(with rect: CGRect) -> CGFloat {
        var polygon = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                       CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        let q = points
        // Sutherland–Hodgman: clip by each edge of the quad, keeping its inside.
        for i in 0..<4 {
            let a = q[i], b = q[(i + 1) % 4]
            func side(_ p: CGPoint) -> CGFloat { (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) }
            var clipped: [CGPoint] = []
            for k in polygon.indices {
                let p = polygon[k], n = polygon[(k + 1) % polygon.count]
                let sp = side(p), sn = side(n)
                if sp >= 0 { clipped.append(p) }
                if (sp >= 0) != (sn >= 0) {
                    let t = sp / (sp - sn)
                    clipped.append(CGPoint(x: p.x + (n.x - p.x) * t, y: p.y + (n.y - p.y) * t))
                }
            }
            polygon = clipped
            if polygon.isEmpty { return 0 }
        }
        return Self.area(polygon)
    }

    func translated(by d: CGVector) -> Quad {
        var q = self
        q.points = points.map { CGPoint(x: $0.x + d.dx, y: $0.y + d.dy) }
        return q
    }

    /// The same area after the page is turned a quarter turn; corners keep their roles.
    func rotated(clockwise: Bool) -> Quad {
        if clockwise {
            let r = { (p: CGPoint) in CGPoint(x: 1 - p.y, y: p.x) }
            return Quad(topLeft: r(bottomLeft), topRight: r(topLeft), bottomRight: r(topRight), bottomLeft: r(bottomRight))
        }
        let r = { (p: CGPoint) in CGPoint(x: p.y, y: 1 - p.x) }
        return Quad(topLeft: r(topRight), topRight: r(bottomRight), bottomRight: r(bottomLeft), bottomLeft: r(topLeft))
    }
}
