//! An image area's picture: the inside of its four corners on the straightened page, with the
//! perspective taken out (a photo on a scan can be slanted or skewed), as the Swift version's
//! `QuadImage` does with Core Image's perspective correction.

use image::{DynamicImage, ImageBuffer, Luma, Pixel, Rgb};
use scanman_core::geometry::{Point, Quad};

/// The projective map from the unit square onto a quad (Heckbert's closed form): (0, 0) to
/// the top-left corner, (1, 0) top-right, (1, 1) bottom-right, (0, 1) bottom-left.
struct SquareToQuad {
    a: f64,
    b: f64,
    c: f64,
    d: f64,
    e: f64,
    f: f64,
    g: f64,
    h: f64,
}

impl SquareToQuad {
    fn new([p0, p1, p2, p3]: [Point; 4]) -> Self {
        let (sx, sy) = (p0.x - p1.x + p2.x - p3.x, p0.y - p1.y + p2.y - p3.y);
        let (mut g, mut h) = (0.0, 0.0);
        if sx.abs() > 1e-12 || sy.abs() > 1e-12 {
            let (dx1, dx2, dy1, dy2) = (p1.x - p2.x, p3.x - p2.x, p1.y - p2.y, p3.y - p2.y);
            let den = dx1 * dy2 - dx2 * dy1;
            if den.abs() > 1e-12 {
                g = (sx * dy2 - dx2 * sy) / den;
                h = (dx1 * sy - sx * dy1) / den;
            }
        }
        Self {
            a: p1.x - p0.x + g * p1.x,
            b: p3.x - p0.x + h * p3.x,
            c: p0.x,
            d: p1.y - p0.y + g * p1.y,
            e: p3.y - p0.y + h * p3.y,
            f: p0.y,
            g,
            h,
        }
    }

    fn map(&self, u: f64, v: f64) -> (f64, f64) {
        let w = self.g * u + self.h * v + 1.0;
        ((self.a * u + self.b * v + self.c) / w, (self.d * u + self.e * v + self.f) / w)
    }
}

/// The area `quad` (shares of `page`'s width and height, origin top-left) of the straightened
/// page, as an upright picture as wide and tall as its sides are on average.
pub fn figure_image(page: &DynamicImage, quad: &Quad) -> DynamicImage {
    let (w, h) = (f64::from(page.width()), f64::from(page.height()));
    let px = quad.points().map(|p| Point::new(p.x * w, p.y * h));
    if quad.is_rectangle() {
        let r = quad.bounding_box();
        let x = (r.min_x() * w).round().clamp(0.0, w - 1.0) as u32;
        let y = (r.min_y() * h).round().clamp(0.0, h - 1.0) as u32;
        let cw = ((r.width * w).round() as u32).clamp(1, page.width() - x);
        let ch = ((r.height * h).round() as u32).clamp(1, page.height() - y);
        return page.crop_imm(x, y, cw, ch);
    }
    let length = |a: Point, b: Point| ((a.x - b.x).powi(2) + (a.y - b.y).powi(2)).sqrt();
    let ow = ((length(px[0], px[1]) + length(px[3], px[2])) / 2.0).round().max(1.0) as u32;
    let oh = ((length(px[0], px[3]) + length(px[1], px[2])) / 2.0).round().max(1.0) as u32;
    let map = SquareToQuad::new(px);
    if page.color().has_color() {
        DynamicImage::ImageRgb8(sample(&page.to_rgb8(), &map, ow, oh, Rgb([255, 255, 255])))
    } else {
        DynamicImage::ImageLuma8(sample(&page.to_luma8(), &map, ow, oh, Luma([255])))
    }
}

fn sample<P: Pixel<Subpixel = u8>>(
    source: &ImageBuffer<P, Vec<u8>>,
    map: &SquareToQuad,
    ow: u32,
    oh: u32,
    outside: P,
) -> ImageBuffer<P, Vec<u8>> {
    let channels = usize::from(P::CHANNEL_COUNT);
    let (sw, sh) = (i64::from(source.width()), i64::from(source.height()));
    let raw = source.as_raw();
    let at = |x: i64, y: i64, ch: usize| -> Option<f64> {
        (x >= 0 && y >= 0 && x < sw && y < sh).then(|| f64::from(raw[((y * sw + x) as usize) * channels + ch]))
    };
    ImageBuffer::from_fn(ow, oh, |i, j| {
        let (u, v) = ((f64::from(i) + 0.5) / f64::from(ow), (f64::from(j) + 0.5) / f64::from(oh));
        let (x, y) = map.map(u, v);
        let (x, y) = (x - 0.5, y - 0.5);
        let (x0, y0) = (x.floor() as i64, y.floor() as i64);
        let (fx, fy) = (x - x0 as f64, y - y0 as f64);
        let mut pixel = outside;
        for (ch, out) in pixel.channels_mut().iter_mut().enumerate() {
            let fallback = f64::from(outside.channels()[ch]);
            let get = |dx: i64, dy: i64| at(x0 + dx, y0 + dy, ch).unwrap_or(fallback);
            let top = get(0, 0) * (1.0 - fx) + get(1, 0) * fx;
            let bottom = get(0, 1) * (1.0 - fx) + get(1, 1) * fx;
            *out = (top * (1.0 - fy) + bottom * fy).round().clamp(0.0, 255.0) as u8;
        }
        pixel
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::GrayImage;
    use scanman_core::geometry::Rect;

    /// A white page with a dark square from (100, 100) to (300, 300).
    fn page() -> DynamicImage {
        DynamicImage::ImageLuma8(GrayImage::from_fn(400, 400, |x, y| {
            Luma([if (100..300).contains(&x) && (100..300).contains(&y) { 20 } else { 250 }])
        }))
    }

    #[test]
    fn a_rectangle_is_cut_out_as_is() {
        let out = figure_image(&page(), &Quad::from_rect(Rect::new(0.25, 0.25, 0.5, 0.5)));
        assert_eq!((out.width(), out.height()), (200, 200));
        assert!(out.to_luma8().pixels().all(|p| p.0[0] == 20));
    }

    #[test]
    fn a_slanted_quad_comes_out_upright() {
        // The dark square's corners, the top ones pulled in: still the dark square inside.
        let quad = Quad::from_points([
            Point::new(0.3, 0.25),
            Point::new(0.7, 0.25),
            Point::new(0.75, 0.75),
            Point::new(0.25, 0.75),
        ]);
        let out = figure_image(&page(), &quad).to_luma8();
        assert_eq!((out.width(), out.height()), (180, 201));
        let dark = out.pixels().filter(|p| p.0[0] < 60).count() as f64 / f64::from(out.width() * out.height());
        assert!(dark > 0.97, "{dark}");
        // A corner that maps far outside the square would be light.
        assert!(out.get_pixel(0, 0).0[0] < 60 && out.get_pixel(179, 200).0[0] < 60);
    }
}
