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
    pub const fn new(x: f64, y: f64, width: f64, height: f64) -> Self {
        Self { x, y, width, height }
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

    pub fn translated(&self, dx: f64, dy: f64) -> Quad {
        Quad::from_points(self.points().map(|p| Point::new(p.x + dx, p.y + dy)))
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

/// Area of a polygon (shoelace formula).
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
