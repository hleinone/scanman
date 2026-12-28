//! Points, rectangles and four-corner areas on a page.
//!
//! One convention throughout: coordinates are normalized to the upright page image (0…1 on
//! both axes) with the origin at the **top-left** and y growing downwards. (The Swift version
//! mixed bottom-left text boxes with top-left image areas; PDF drawing flips at export now.)

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Default, Serialize, Deserialize)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

impl Point {
    pub const fn new(x: f64, y: f64) -> Self {
        Self { x, y }
    }
}

/// An axis-aligned rectangle: `x`, `y` is its top-left corner.
#[derive(Debug, Clone, Copy, PartialEq, Default, Serialize, Deserialize)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    /// The whole image.
    pub const FULL: Rect = Rect::new(0.0, 0.0, 1.0, 1.0);

    pub const fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self { x, y, width, height }
    }

    /// Moved and cut to lie inside the image (0…1), and at least `min` wide and high.
    pub fn clamped(&self, min: f64) -> Rect {
        let min = min.clamp(0.0, 1.0);
        let finite = |v: f64, or: f64| if v.is_finite() { v } else { or };
        let x0 = finite(self.min_x(), 0.0).clamp(0.0, 1.0 - min);
        let y0 = finite(self.min_y(), 0.0).clamp(0.0, 1.0 - min);
        let x1 = finite(self.max_x(), 1.0).clamp(x0 + min, 1.0);
        let y1 = finite(self.max_y(), 1.0).clamp(y0 + min, 1.0);
        Rect::new(x0, y0, x1 - x0, y1 - y0)
    }

    /// True when it covers the whole image (to a millionth).
    pub fn is_full(&self) -> bool {
        let e = 1e-6;
        self.x.abs() < e && self.y.abs() < e && (self.width - 1.0).abs() < e && (self.height - 1.0).abs() < e
    }

    /// The same area after the image is turned a quarter turn.
    pub fn rotated(&self, clockwise: bool) -> Rect {
        Quad::from_rect(*self).rotated(clockwise).bounding_box()
    }

    /// Its pixels in a `width` × `height` image: left, top, width, height, at least one pixel.
    pub fn to_pixels(&self, width: u32, height: u32) -> (u32, u32, u32, u32) {
        let r = self.clamped(0.0);
        let (w, h) = (f64::from(width), f64::from(height));
        let x0 = ((r.min_x() * w).round() as u32).min(width.saturating_sub(1));
        let y0 = ((r.min_y() * h).round() as u32).min(height.saturating_sub(1));
        let x1 = ((r.max_x() * w).round() as u32).clamp(x0 + 1, width.max(x0 + 1));
        let y1 = ((r.max_y() * h).round() as u32).clamp(y0 + 1, height.max(y0 + 1));
        (x0, y0, x1 - x0, y1 - y0)
    }

    pub fn min_x(&self) -> f64 {
        self.x
    }
    pub fn min_y(&self) -> f64 {
        self.y
    }
    pub fn max_x(&self) -> f64 {
        self.x + self.width
    }
    pub fn max_y(&self) -> f64 {
        self.y + self.height
    }
    pub fn mid_x(&self) -> f64 {
        self.x + self.width / 2.0
    }
    pub fn mid_y(&self) -> f64 {
        self.y + self.height / 2.0
    }
    pub fn area(&self) -> f64 {
        self.width * self.height
    }

    /// The overlapping part, or `None` when they don't overlap with a positive area.
    pub fn intersection(&self, other: &Rect) -> Option<Rect> {
        let x = self.min_x().max(other.min_x());
        let y = self.min_y().max(other.min_y());
        let max_x = self.max_x().min(other.max_x());
        let max_y = self.max_y().min(other.max_y());
        (max_x > x && max_y > y).then(|| Rect::new(x, y, max_x - x, max_y - y))
    }

    /// The smallest rectangle holding both.
    pub fn union(&self, other: &Rect) -> Rect {
        let x = self.min_x().min(other.min_x());
        let y = self.min_y().min(other.min_y());
        Rect::new(x, y, self.max_x().max(other.max_x()) - x, self.max_y().max(other.max_y()) - y)
    }

    /// Intersection over union, 0…1.
    pub fn overlap(&self, other: &Rect) -> f64 {
        match self.intersection(other) {
            Some(i) => i.area() / (self.area() + other.area() - i.area()),
            None => 0.0,
        }
    }
}

/// Four corners of an image area, in order top-left, top-right, bottom-right, bottom-left. A
/// photo on a scan can be slanted or skewed, so the corners move freely, as long as the shape
/// stays convex.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Quad {
    pub top_left: Point,
    pub top_right: Point,
    pub bottom_right: Point,
    pub bottom_left: Point,
}

impl Quad {
    pub fn from_rect(r: Rect) -> Self {
        Self {
            top_left: Point::new(r.min_x(), r.min_y()),
            top_right: Point::new(r.max_x(), r.min_y()),
            bottom_right: Point::new(r.max_x(), r.max_y()),
            bottom_left: Point::new(r.min_x(), r.max_y()),
        }
    }

    pub fn from_points(p: [Point; 4]) -> Self {
        Self { top_left: p[0], top_right: p[1], bottom_right: p[2], bottom_left: p[3] }
    }

    /// TL, TR, BR, BL.
    pub fn points(&self) -> [Point; 4] {
        [self.top_left, self.top_right, self.bottom_right, self.bottom_left]
    }

    pub fn bounding_box(&self) -> Rect {
        let p = self.points();
        let min_x = p.iter().map(|p| p.x).fold(f64::INFINITY, f64::min);
        let max_x = p.iter().map(|p| p.x).fold(f64::NEG_INFINITY, f64::max);
        let min_y = p.iter().map(|p| p.y).fold(f64::INFINITY, f64::min);
        let max_y = p.iter().map(|p| p.y).fold(f64::NEG_INFINITY, f64::max);
        Rect::new(min_x, min_y, max_x - min_x, max_y - min_y)
    }

    /// True for an axis-aligned rectangle (the area is cropped as is, without correction).
    pub fn is_rectangle(&self) -> bool {
        let e = 1e-6;
        (self.top_left.y - self.top_right.y).abs() < e
            && (self.bottom_left.y - self.bottom_right.y).abs() < e
            && (self.top_left.x - self.bottom_left.x).abs() < e
            && (self.top_right.x - self.bottom_right.x).abs() < e
    }

    pub fn area(&self) -> f64 {
        polygon_area(&self.points())
    }

    /// Convex, not self-intersecting, and with its corners in order (clockwise on screen).
    pub fn is_convex(&self) -> bool {
        let p = self.points();
        let mut sign = 0.0;
        for i in 0..4 {
            let (a, b, c) = (p[i], p[(i + 1) % 4], p[(i + 2) % 4]);
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
            if cross.abs() < 1e-9 {
                return false;
            }
            if sign == 0.0 {
                sign = cross;
            } else if (cross > 0.0) != (sign > 0.0) {
                return false;
            }
        }
        // In y-down coordinates TL → TR → BR → BL turns the same way as a rectangle does.
        sign > 0.0
    }

    pub fn contains(&self, point: Point) -> bool {
        let p = self.points();
        let mut inside = false;
        let mut j = 3;
        for i in 0..4 {
            if (p[i].y > point.y) != (p[j].y > point.y)
                && point.x < (p[j].x - p[i].x) * (point.y - p[i].y) / (p[j].y - p[i].y) + p[i].x
            {
                inside = !inside;
            }
            j = i;
        }
        inside
    }

    /// Area of the part of `rect` inside the quad (the rect clipped by the convex quad).
    pub fn intersection_area(&self, rect: &Rect) -> f64 {
        let mut polygon = vec![
            Point::new(rect.min_x(), rect.min_y()),
            Point::new(rect.max_x(), rect.min_y()),
            Point::new(rect.max_x(), rect.max_y()),
            Point::new(rect.min_x(), rect.max_y()),
        ];
        let q = self.points();
        // Sutherland–Hodgman: clip by each edge of the quad, keeping its inside.
        for i in 0..4 {
            let (a, b) = (q[i], q[(i + 1) % 4]);
            let side = |p: Point| (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
            let mut clipped = Vec::with_capacity(polygon.len() + 1);
            for k in 0..polygon.len() {
                let (p, n) = (polygon[k], polygon[(k + 1) % polygon.len()]);
                let (sp, sn) = (side(p), side(n));
                if sp >= 0.0 {
                    clipped.push(p);
                }
                if (sp >= 0.0) != (sn >= 0.0) {
                    let t = sp / (sp - sn);
                    clipped.push(Point::new(p.x + (n.x - p.x) * t, p.y + (n.y - p.y) * t));
                }
            }
            polygon = clipped;
            if polygon.is_empty() {
                return 0.0;
            }
        }
        polygon_area(&polygon)
    }

    /// Brought onto the page (0…1, on a page `w` × `h` pixels), as an image area being turned
    /// is in the editor (`keptOnPage`) and the page area on its scan (`PageRect::clamped`): a
    /// rectangle is first cut to the part on the page, along its own sides, then the sides that
    /// still stick out are pulled in, each by itself, so it keeps its angle and as much of
    /// itself as fits; any other shape is shrunk around its middle (or the middle of its part
    /// on the page). None when no part of it is on the page.
    pub fn kept_on_page(&self, w: f64, h: f64) -> Option<Quad> {
        let on = |p: &Point| (-1e-9..=1.0 + 1e-9).contains(&p.x) && (-1e-9..=1.0 + 1e-9).contains(&p.y);
        if self.points().iter().all(on) {
            return Some(*self);
        }
        let p = self.points().map(|p| Point::new(p.x * w, p.y * h));
        // What of it lies on the page; nothing (or a sliver) is nothing to keep.
        let inside = clipped_to(&p, w, h);
        if inside.len() < 3 || polygon_area(&inside) < 1.0 {
            return None;
        }
        let middle = |q: &[Point]| {
            let n = q.len() as f64;
            Point::new(q.iter().map(|p| p.x).sum::<f64>() / n, q.iter().map(|p| p.y).sum::<f64>() / n)
        };
        let mut c = middle(&p);
        if !(0.0..=w).contains(&c.x) || !(0.0..=h).contains(&c.y) {
            c = middle(&inside);
        }
        let share = |q: Point| Point::new((q.x / w).clamp(0.0, 1.0), (q.y / h).clamp(0.0, 1.0));
        let e0 = Point::new(p[1].x - p[0].x, p[1].y - p[0].y);
        let e1 = Point::new(p[2].x - p[1].x, p[2].y - p[1].y);
        let (sw, sh) = (e0.x.hypot(e0.y), e1.x.hypot(e1.y));
        let rectangle = sw > 1e-9
            && sh > 1e-9
            && (e0.x * e1.x + e0.y * e1.y).abs() < 1e-6 * sw * sh
            && (p[0].x + e1.x - p[3].x).hypot(p[0].y + e1.y - p[3].y) < 1e-6 * (sw + sh);
        if rectangle {
            let (u, v) = (Point::new(e0.x / sw, e0.y / sw), Point::new(e1.x / sh, e1.y / sh));
            // Distances from the middle to the left, right, top and bottom sides, first cut to
            // the part on the page (measured along the area's own sides).
            let along = |q: &Point, a: Point| (q.x - c.x) * a.x + (q.y - c.y) * a.y;
            let own = middle(&p);
            let span = |a: Point, half: f64| {
                let (lo, hi) = inside
                    .iter()
                    .map(|q| along(q, a))
                    .fold((f64::INFINITY, f64::NEG_INFINITY), |(lo, hi), t| (lo.min(t), hi.max(t)));
                (lo.max(along(&own, a) - half), hi.min(along(&own, a) + half))
            };
            let ((ul, uh), (vl, vh)) = (span(u, sw / 2.0), span(v, sh / 2.0));
            let c = Point::new(
                c.x + u.x * (ul + uh) / 2.0 + v.x * (vl + vh) / 2.0,
                c.y + u.y * (ul + uh) / 2.0 + v.y * (vl + vh) / 2.0,
            );
            let mut d = [(uh - ul) / 2.0, (uh - ul) / 2.0, (vh - vl) / 2.0, (vh - vl) / 2.0];
            let corners = [(0, 2), (1, 2), (1, 3), (0, 3)];
            let corner = |d: &[f64; 4], (a, b): (usize, usize)| {
                let (i, j) = (if a == 0 { -d[0] } else { d[1] }, if b == 2 { -d[2] } else { d[3] });
                Point::new(c.x + u.x * i + v.x * j, c.y + u.y * i + v.y * j)
            };
            for _ in 0..8 {
                let mut moved = false;
                for (a, b) in corners {
                    let k = corner(&d, (a, b));
                    for (out, along_u, along_v) in [((-k.x).max(k.x - w), u.x, v.x), ((-k.y).max(k.y - h), u.y, v.y)] {
                        if out <= 1e-9 {
                            continue;
                        }
                        // The side the corner moves most along goes in; what it can't take, the other.
                        let order = if along_u.abs() >= along_v.abs() {
                            [(a, along_u), (b, along_v)]
                        } else {
                            [(b, along_v), (a, along_u)]
                        };
                        let mut left = out;
                        for (side, along) in order {
                            if along.abs() < 1e-9 || left <= 1e-9 {
                                continue;
                            }
                            let by = (left / along.abs()).min((d[side] - 0.5).max(0.0));
                            d[side] -= by;
                            left -= by * along.abs();
                        }
                        moved = true;
                    }
                }
                if !moved {
                    break;
                }
            }
            return Some(Quad::from_points(corners.map(|k| share(corner(&d, k)))));
        }
        let room = |from: f64, by: f64, end: f64| {
            if by > 1e-9 {
                (end - from) / by
            } else if by < -1e-9 {
                -from / by
            } else {
                f64::INFINITY
            }
        };
        let k = p.iter().map(|q| room(c.x, q.x - c.x, w).min(room(c.y, q.y - c.y, h))).fold(1.0_f64, f64::min).max(0.0);
        Some(Quad::from_points(p.map(|q| share(Point::new(c.x + (q.x - c.x) * k, c.y + (q.y - c.y) * k)))))
    }

    /// The same area after the page is turned a quarter turn; corners keep their roles.
    pub fn rotated(&self, clockwise: bool) -> Quad {
        if clockwise {
            let r = |p: Point| Point::new(1.0 - p.y, p.x);
            Quad {
                top_left: r(self.bottom_left),
                top_right: r(self.top_left),
                bottom_right: r(self.top_right),
                bottom_left: r(self.bottom_right),
            }
        } else {
            let r = |p: Point| Point::new(p.y, 1.0 - p.x);
            Quad {
                top_left: r(self.top_right),
                top_right: r(self.bottom_right),
                bottom_right: r(self.bottom_left),
                bottom_left: r(self.top_left),
            }
        }
    }
}

/// A page's rectangle on a scan, which may be turned a little: a page seldom lies straight on
/// the glass. Reading, the page check, thumbnails and exports use the straightened inside of
/// it; the scan itself is kept whole.
///
/// Normalized like everything else, but a turned rectangle's sides don't run along the scan's,
/// so its size is in the scan's units: `width` is a share of the scan's width and `height` of
/// its height, measured along the rectangle's own sides. Turning needs the scan's size in
/// pixels, which the methods take.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PageRect {
    /// The centre.
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    /// Turned clockwise by this many degrees (negative: anticlockwise).
    #[serde(default)]
    pub angle: f64,
}

impl PageRect {
    /// The whole scan.
    pub const FULL: PageRect = PageRect { x: 0.5, y: 0.5, width: 1.0, height: 1.0, angle: 0.0 };
    /// The smallest side, as a share of the scan's shorter side.
    pub const MIN_SIDE: f64 = 0.05;

    pub fn from_rect(r: Rect) -> Self {
        Self { x: r.mid_x(), y: r.mid_y(), width: r.width, height: r.height, angle: 0.0 }
    }

    /// From pixels of a `w` × `h` scan: the centre, the size along its sides and the angle.
    pub fn from_pixels(center: Point, size: (f64, f64), angle: f64, w: f64, h: f64) -> Self {
        Self { x: center.x / w, y: center.y / h, width: size.0 / w, height: size.1 / h, angle }
    }

    /// True when it is the whole scan, unturned (to a millionth).
    pub fn is_full(&self) -> bool {
        let e = 1e-6;
        (self.x - 0.5).abs() < e
            && (self.y - 0.5).abs() < e
            && (self.width - 1.0).abs() < e
            && (self.height - 1.0).abs() < e
            && self.angle.abs() < e
    }

    /// True when it isn't turned (to a hundredth of a degree): cut out as is.
    pub fn is_straight(&self) -> bool {
        self.angle.abs() < 0.01
    }

    /// The unturned rectangle, when it is one.
    pub fn as_rect(&self) -> Option<Rect> {
        self.is_straight()
            .then(|| Rect::new(self.x - self.width / 2.0, self.y - self.height / 2.0, self.width, self.height))
    }

    /// Its size in pixels of a `w` × `h` scan.
    pub fn size_px(&self, w: f64, h: f64) -> (f64, f64) {
        (self.width * w, self.height * h)
    }

    /// The directions of its top side and of its left side downwards, in pixels.
    pub fn axes(&self) -> (Point, Point) {
        let (s, c) = self.angle.to_radians().sin_cos();
        (Point::new(c, s), Point::new(-s, c))
    }

    /// Its corners in pixels of a `w` × `h` scan: top-left, top-right, bottom-right,
    /// bottom-left of the page.
    pub fn corners(&self, w: f64, h: f64) -> [Point; 4] {
        let (u, v) = self.axes();
        let (cx, cy) = (self.x * w, self.y * h);
        let (hw, hh) = (self.width * w / 2.0, self.height * h / 2.0);
        [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh)]
            .map(|(a, b)| Point::new(cx + u.x * a + v.x * b, cy + u.y * a + v.y * b))
    }

    /// Its corners, normalized.
    pub fn quad(&self, w: f64, h: f64) -> Quad {
        Quad::from_points(self.corners(w, h).map(|p| Point::new(p.x / w, p.y / h)))
    }

    /// `quad` on the page (shares of the page) as it lies on the `w` × `h` scan (shares of the
    /// scan).
    pub fn to_scan(&self, quad: &Quad, w: f64, h: f64) -> Quad {
        let (u, v) = self.axes();
        let origin = self.corners(w, h)[0];
        let (pw, ph) = self.size_px(w, h);
        Quad::from_points(quad.points().map(|p| {
            let (a, b) = (p.x * pw, p.y * ph);
            Point::new((origin.x + u.x * a + v.x * b) / w, (origin.y + u.y * a + v.y * b) / h)
        }))
    }

    /// `quad` on the `w` × `h` scan (shares of the scan) as it lies on this page (shares of
    /// the page; outside it, beyond 0…1).
    pub fn to_page(&self, quad: &Quad, w: f64, h: f64) -> Quad {
        let (u, v) = self.axes();
        let origin = self.corners(w, h)[0];
        let (pw, ph) = self.size_px(w, h);
        Quad::from_points(quad.points().map(|p| {
            let d = Point::new(p.x * w - origin.x, p.y * h - origin.y);
            Point::new((d.x * u.x + d.y * u.y) / pw, (d.x * v.x + d.y * v.y) / ph)
        }))
    }

    /// Kept inside a `w` × `h` scan: any side whose corners stick out is pulled in, the others
    /// stay, and it stays at least `MIN_SIDE` of the shorter side (as `inside` in the window's
    /// `pageArea.ts`).
    pub fn clamped(&self, w: f64, h: f64) -> PageRect {
        let finite = |v: f64, or: f64| if v.is_finite() { v } else { or };
        let least = Self::MIN_SIDE * w.min(h) / 2.0;
        let angle = finite(self.angle, 0.0).clamp(-45.0, 45.0);
        let (u, v) = PageRect { angle, ..*self }.axes();
        let from = Point::new(finite(self.x, 0.5) * w, finite(self.y, 0.5) * h);
        // Room for the smallest area around the centre, turned like this.
        let margin = least * (u.x.abs() + u.y.abs());
        let c = Point::new(from.x.clamp(margin, w - margin), from.y.clamp(margin, h - margin));
        let (hw, hh) =
            ((finite(self.width, 1.0) * w / 2.0).max(least), (finite(self.height, 1.0) * h / 2.0).max(least));
        // Distances from the centre to the left, right, top and bottom sides, which stay where
        // they were when the centre moves.
        let (dx, dy) = (c.x - from.x, c.y - from.y);
        let (mu, mv) = (dx * u.x + dy * u.y, dx * v.x + dy * v.y);
        let mut d = [hw + mu, hw - mu, hh + mv, hh - mv];
        const CORNERS: [(usize, usize); 4] = [(0, 2), (1, 2), (1, 3), (0, 3)];
        let corner = |d: &[f64; 4], (a_side, b_side): (usize, usize)| {
            let a = if a_side == 0 { -d[0] } else { d[1] };
            let b = if b_side == 2 { -d[2] } else { d[3] };
            Point::new(c.x + u.x * a + v.x * b, c.y + u.y * a + v.y * b)
        };
        for _ in 0..8 {
            let mut moved = false;
            for sides in CORNERS {
                let p = corner(&d, sides);
                for (out, along_u, along_v) in [((-p.x).max(p.x - w), u.x, v.x), ((-p.y).max(p.y - h), u.y, v.y)] {
                    if out > 1e-9 {
                        // The side whose direction moves the corner most that way.
                        let (i, along) =
                            if along_u.abs() >= along_v.abs() { (sides.0, along_u) } else { (sides.1, along_v) };
                        // It can pass the centre, but not come nearer the opposite side than
                        // the smallest size.
                        d[i] = (d[i] - out / along.abs()).max(2.0 * least - d[i ^ 1]);
                        moved = true;
                    }
                }
            }
            if !moved {
                break;
            }
        }
        // What a side at its shortest couldn't take: all of them, towards the smallest area.
        let mut t = 1.0_f64;
        for sides in CORNERS {
            let (good, p) = (corner(&[least; 4], sides), corner(&d, sides));
            for (a, b, end) in [(good.x, p.x, w), (good.y, p.y, h)] {
                if b > end + 1e-9 {
                    t = t.min((end - a) / (b - a));
                } else if b < -1e-9 {
                    t = t.min(a / (a - b));
                }
            }
        }
        let t = t.max(0.0);
        let d = d.map(|x| least + (x - least) * t);
        let (a, b) = ((d[1] - d[0]) / 2.0, (d[3] - d[2]) / 2.0);
        let center = Point::new(c.x + u.x * a + v.x * b, c.y + u.y * a + v.y * b);
        PageRect::from_pixels(center, (d[0] + d[1], d[2] + d[3]), angle, w, h)
    }

    /// The same area after the `w` × `h` scan is turned a quarter turn. Its old left (or
    /// right) side is its top now, so its sides swap; the small angle stays.
    pub fn rotated(&self, clockwise: bool, w: f64, h: f64) -> PageRect {
        let (pw, ph) = self.size_px(w, h);
        let (x, y) = if clockwise { (1.0 - self.y, self.x) } else { (self.y, 1.0 - self.x) };
        // The new scan is h × w; the side that was ph long now runs along the top.
        PageRect { x, y, width: ph / h, height: pw / w, angle: self.angle }
    }
}

/// Area of a polygon (shoelace formula).
/// The polygon `p` (pixels) cut to the `w` × `h` image (Sutherland–Hodgman).
fn clipped_to(p: &[Point], w: f64, h: f64) -> Vec<Point> {
    let mut out = p.to_vec();
    let edges: [fn(&Point, f64, f64) -> f64; 4] = [|q, _, _| q.x, |q, w, _| w - q.x, |q, _, _| q.y, |q, _, h| h - q.y];
    for inside in edges {
        let input = std::mem::take(&mut out);
        if input.is_empty() {
            break;
        }
        for (i, a) in input.iter().enumerate() {
            let b = &input[(i + 1) % input.len()];
            let (da, db) = (inside(a, w, h), inside(b, w, h));
            if da >= 0.0 {
                out.push(*a);
            }
            if (da >= 0.0) != (db >= 0.0) {
                let t = da / (da - db);
                out.push(Point::new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
            }
        }
    }
    out
}

pub fn polygon_area(polygon: &[Point]) -> f64 {
    if polygon.len() < 3 {
        return 0.0;
    }
    let mut sum = 0.0;
    for i in 0..polygon.len() {
        let (a, b) = (polygon[i], polygon[(i + 1) % polygon.len()]);
        sum += a.x * b.y - b.x * a.y;
    }
    sum.abs() / 2.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_quad_goes_to_the_scan_and_back_on_a_turned_page() {
        let page = PageRect { x: 0.45, y: 0.55, width: 0.5, height: 0.6, angle: 7.0 };
        let quad = Quad::from_rect(Rect::new(0.1, 0.2, 0.3, 0.25));
        let back = page.to_page(&page.to_scan(&quad, 1000.0, 1400.0), 1000.0, 1400.0);
        for (a, b) in back.points().iter().zip(quad.points()) {
            assert!((a.x - b.x).abs() < 1e-9 && (a.y - b.y).abs() < 1e-9, "{back:?}");
        }
        let corners = PageRect::FULL.to_scan(&Quad::from_rect(Rect::FULL), 1000.0, 1400.0);
        assert_eq!(corners.bounding_box(), Rect::FULL);
    }

    #[test]
    fn an_area_is_kept_on_the_page_by_pulling_in_its_sides() {
        // Sticks out on the right of a 500 × 200 page: only the right side moves.
        let kept = Quad::from_rect(Rect::new(0.8, 0.2, 0.4, 0.5)).kept_on_page(500.0, 200.0).unwrap();
        let r = kept.bounding_box();
        assert!((r.x - 0.8).abs() < 1e-9 && (r.max_x() - 1.0).abs() < 1e-9 && (r.height - 0.5).abs() < 1e-9, "{r:?}");
        // Already on the page: unchanged.
        let inside = Quad::from_rect(Rect::new(0.1, 0.1, 0.2, 0.2));
        assert_eq!(inside.kept_on_page(500.0, 200.0), Some(inside));
        // Its middle is off the page: nothing to keep.
        assert!(Quad::from_rect(Rect::new(1.1, 0.2, 0.3, 0.3)).kept_on_page(500.0, 200.0).is_none());
    }

    #[test]
    fn a_rectangle_is_kept_inside_the_image() {
        let r = Rect::new(-0.1, 0.2, 0.5, 0.5).clamped(0.05);
        assert!(r.x == 0.0 && (r.width - 0.4).abs() < 1e-9 && (r.height - 0.5).abs() < 1e-9, "{r:?}");
        let r = Rect::new(0.9, 0.97, 0.3, 0.001).clamped(0.05);
        assert!((r.x - 0.9).abs() < 1e-9 && (r.max_x() - 1.0).abs() < 1e-9, "{r:?}");
        assert!((r.y - 0.95).abs() < 1e-9 && (r.height - 0.05).abs() < 1e-9, "{r:?}");
        assert!(Rect::new(f64::NAN, 0.0, 2.0, 2.0).clamped(0.05).is_full());
        assert!(Rect::FULL.is_full() && !Rect::new(0.0, 0.0, 1.0, 0.9).is_full());
    }

    #[test]
    fn a_rectangle_in_pixels_and_turned() {
        assert_eq!(Rect::new(0.1, 0.25, 0.5, 0.5).to_pixels(200, 100), (20, 25, 100, 50));
        assert_eq!(Rect::new(0.999, 0.999, 0.0, 0.0).to_pixels(10, 10), (9, 9, 1, 1));
        let r = Rect::new(0.1, 0.2, 0.3, 0.4).rotated(true);
        assert!((r.x - 0.4).abs() < 1e-9 && (r.y - 0.1).abs() < 1e-9, "{r:?}");
        assert!((r.width - 0.4).abs() < 1e-9 && (r.height - 0.3).abs() < 1e-9, "{r:?}");
        let back = r.rotated(false);
        assert!((back.x - 0.1).abs() < 1e-9 && (back.y - 0.2).abs() < 1e-9, "{back:?}");
    }

    fn near(a: Point, b: Point) -> bool {
        (a.x - b.x).abs() < 1e-6 && (a.y - b.y).abs() < 1e-6
    }

    #[test]
    fn a_turned_page_rectangle_has_its_corners_where_expected() {
        let r = PageRect { x: 0.5, y: 0.5, width: 0.5, height: 0.25, angle: 90.0 };
        let c = r.corners(200.0, 400.0);
        // 100 × 100 px, turned a quarter clockwise: its top-left is now at the top right.
        assert!(near(c[0], Point::new(150.0, 150.0)), "{c:?}");
        assert!(near(c[2], Point::new(50.0, 250.0)), "{c:?}");
        assert!(PageRect::FULL.is_full() && PageRect::FULL.as_rect() == Some(Rect::FULL));
        assert_eq!(
            PageRect::from_rect(Rect::new(0.1, 0.2, 0.4, 0.6)).as_rect().map(|r| (r.x * 10.0).round()),
            Some(1.0)
        );
    }

    #[test]
    fn a_page_rectangle_is_kept_inside_the_scan() {
        let (w, h) = (1000.0, 1400.0);
        let inside = |r: PageRect| {
            r.corners(w, h).iter().all(|p| p.x > -1e-6 && p.y > -1e-6 && p.x < w + 1e-6 && p.y < h + 1e-6)
        };
        // The whole scan turned 3°: it sticks out at every corner and is pulled in.
        let turned = PageRect { angle: 3.0, ..PageRect::FULL }.clamped(w, h);
        assert!(inside(turned), "{turned:?}");
        assert!(turned.width > 0.9 && turned.height > 0.9, "{turned:?}");
        assert!((turned.angle - 3.0).abs() < 1e-9);
        // Off the left edge: only the left side moves.
        let off = PageRect { x: 0.1, y: 0.5, width: 0.4, height: 0.5, angle: 0.0 }.clamped(w, h);
        assert!(inside(off));
        assert!((off.x - 0.15).abs() < 1e-6 && (off.width - 0.3).abs() < 1e-6, "{off:?}");
        // Its centre off the scan too: the right side still stays, and nothing sticks out.
        let far = PageRect { x: -0.05, y: 0.5, width: 0.5, height: 0.5, angle: 0.0 }.clamped(w, h);
        assert!(inside(far) && (far.x - 0.1).abs() < 1e-6 && (far.width - 0.2).abs() < 1e-6, "{far:?}");
        // Turned too: only what sticks out is cut off.
        let turned = PageRect { x: -0.02, y: 0.3, width: 0.3, height: 0.25, angle: 12.0 }.clamped(w, h);
        assert!(inside(turned) && turned.width > 0.09 && (turned.height - 0.25).abs() < 1e-6, "{turned:?}");
        // Anywhere, any size, any angle.
        for i in 0..20 * 20 * 13 {
            let (x, y, a) = (f64::from(i % 20), f64::from(i / 20 % 20), f64::from(i / 400));
            for (width, height) in [(0.01, 0.01), (0.3, 1.5), (1.2, 0.1), (3.0, 3.0)] {
                let r = PageRect { x: x / 5.0 - 1.5, y: y / 5.0 - 1.5, width, height, angle: a * 7.5 - 45.0 };
                assert!(inside(r.clamped(w, h)), "{r:?} → {:?}", r.clamped(w, h));
            }
        }
        // Too small, or nonsense.
        let tiny = PageRect { width: 0.0, height: 0.001, ..PageRect::FULL }.clamped(w, h);
        assert!((tiny.width * w - 50.0).abs() < 1e-6 && (tiny.height * h - 50.0).abs() < 1e-6, "{tiny:?}");
        assert!(inside(PageRect { x: f64::NAN, angle: f64::INFINITY, ..PageRect::FULL }.clamped(w, h)));
    }

    #[test]
    fn a_page_rectangle_turns_with_the_scan() {
        let (w, h) = (1000.0, 1400.0);
        let r = PageRect { x: 0.3, y: 0.4, width: 0.5, height: 0.25, angle: 2.0 };
        for clockwise in [true, false] {
            // The scan is now 1400 × 1000, and each point (x, y) went to (1400 − y, x)
            // (clockwise) or (y, 1000 − x).
            let turned = r.rotated(clockwise, w, h);
            let after = turned.corners(h, w);
            for p in r.corners(w, h) {
                let q = if clockwise { Point::new(h - p.y, p.x) } else { Point::new(p.y, w - p.x) };
                assert!(after.iter().any(|a| near(*a, q)), "{q:?} not in {after:?}");
            }
            let back = turned.rotated(!clockwise, h, w);
            assert!((back.x - r.x).abs() < 1e-9 && (back.width - r.width).abs() < 1e-9, "{back:?}");
        }
    }

    #[test]
    fn rectangle_quad() {
        let q = Quad::from_rect(Rect::new(0.125, 0.25, 0.25, 0.5));
        assert!(q.is_rectangle());
        assert!(q.is_convex());
        assert_eq!(q.area(), 0.125);
        assert_eq!(q.bounding_box(), Rect::new(0.125, 0.25, 0.25, 0.5));
        assert!(q.contains(Point::new(0.2, 0.3)));
        assert!(!q.contains(Point::new(0.5, 0.3)));
    }

    #[test]
    fn corners_out_of_order_are_not_convex() {
        let mut q = Quad::from_rect(Rect::new(0.1, 0.1, 0.5, 0.5));
        std::mem::swap(&mut q.top_right, &mut q.bottom_right);
        assert!(!q.is_convex());
    }

    #[test]
    fn four_quarter_turns_are_the_same_area() {
        let q = Quad::from_points([
            Point::new(0.1, 0.2),
            Point::new(0.6, 0.25),
            Point::new(0.55, 0.7),
            Point::new(0.15, 0.65),
        ]);
        let mut r = q;
        for _ in 0..4 {
            r = r.rotated(true);
            assert!(r.is_convex());
        }
        for (a, b) in r.points().iter().zip(q.points()) {
            assert!((a.x - b.x).abs() < 1e-12 && (a.y - b.y).abs() < 1e-12);
        }
        let back = q.rotated(true).rotated(false);
        assert!((back.top_left.x - q.top_left.x).abs() < 1e-12);
        // A clockwise turn moves the top-left area to the top-right.
        let corner = Quad::from_rect(Rect::new(0.0, 0.0, 0.2, 0.1)).rotated(true).bounding_box();
        assert!((corner.min_x() - 0.9).abs() < 1e-12 && corner.min_y().abs() < 1e-12);
    }

    #[test]
    fn clipping_a_rect_by_the_quad() {
        let q = Quad::from_rect(Rect::new(0.0, 0.0, 0.5, 0.5));
        assert!((q.intersection_area(&Rect::new(0.25, 0.25, 0.5, 0.5)) - 0.0625).abs() < 1e-12);
        assert_eq!(q.intersection_area(&Rect::new(0.6, 0.6, 0.1, 0.1)), 0.0);
    }

    #[test]
    fn overlap_of_rects() {
        let a = Rect::new(0.0, 0.0, 0.2, 0.2);
        assert_eq!(a.overlap(&a), 1.0);
        assert_eq!(a.overlap(&Rect::new(0.5, 0.5, 0.1, 0.1)), 0.0);
        assert!((a.overlap(&Rect::new(0.1, 0.0, 0.2, 0.2)) - 1.0 / 3.0).abs() < 1e-12);
    }
}
