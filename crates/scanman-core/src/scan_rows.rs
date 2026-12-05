//! The rows of writing on a page and where a line of its text is on the page: for finding a
//! gap on the scan (`gaps::locate`). Pure functions, as the Swift version's `ScanRows`.
//! Everything is in shares of the page area, origin top-left.

use crate::gaps;
use crate::geometry::Rect;
use crate::markdown;
use crate::text::median;

/// Finds the rows of writing in a grayscale image (row-major, top row first) from its
/// horizontal projection profile: dark pixels per pixel row, smoothed and thresholded into
/// bands. Returns rects top row first, each spanning the row's ink from left to right.
pub fn detect(pixels: &[u8], width: usize, height: usize) -> Vec<Rect> {
    if width <= 20 || height <= 20 || pixels.len() < width * height {
        return Vec::new();
    }
    // Leave out a thin border, where the scanner lid or paper edge often shows as dark.
    let x0 = width * 3 / 100;
    let x1 = width - x0;
    let y0 = height * 15 / 1000;
    let y1 = height - y0;
    let usable = (x1 - x0) as f64;

    // "Dark" is relative to the paper: well below the typical brightness.
    let mut histogram = [0usize; 256];
    for y in (y0..y1).step_by(2) {
        for x in (x0..x1).step_by(2) {
            histogram[pixels[y * width + x] as usize] += 1;
        }
    }
    let total: usize = histogram.iter().sum();
    let mut seen = 0;
    let mut paper = 255;
    for (v, n) in histogram.iter().enumerate() {
        seen += n;
        if seen * 2 >= total {
            paper = v;
            break;
        }
    }
    let dark = 30.max((paper as f64 * 0.65) as usize).min(255) as u8;

    let mut profile = vec![0.0; height];
    for (y, p) in profile.iter_mut().enumerate().take(y1).skip(y0) {
        *p = pixels[y * width + x0..y * width + x1].iter().filter(|&&v| v < dark).count() as f64;
    }
    // Smooth over a few pixel rows so thin strokes and gaps inside letters don't split rows.
    let radius = 1.max(height / 400);
    let mut smooth = profile.clone();
    for (y, s) in smooth.iter_mut().enumerate().take(y1).skip(y0) {
        let lo = y0.max(y.saturating_sub(radius));
        let hi = (y1 - 1).min(y + radius);
        *s = profile[lo..=hi].iter().sum::<f64>() / (hi - lo + 1) as f64;
    }

    // Rows with some ink, but not solid lines (rules, borders, shadows).
    let min_ink = 1.5f64.max(usable * 0.003);
    let max_ink = usable * 0.6;
    let mut bands: Vec<(usize, usize)> = Vec::new();
    let mut start = None;
    for (y, &ink) in smooth.iter().enumerate().take(y1).skip(y0) {
        let ink = ink >= min_ink && ink <= max_ink;
        match (ink, start) {
            (true, None) => start = Some(y),
            (false, Some(s)) => {
                bands.push((s, y - 1));
                start = None;
            }
            _ => {}
        }
    }
    if let Some(s) = start {
        bands.push((s, y1 - 1));
    }
    let len = |b: &(usize, usize)| b.1 - b.0 + 1;
    let Some(mut typical) = median(bands.iter().map(len)) else { return Vec::new() };

    // Merge pieces of one row (dots, accents) separated by a small gap.
    let mut merged: Vec<(usize, usize)> = Vec::new();
    for band in bands {
        match merged.last_mut() {
            Some(last) if band.0 - last.1 <= 2.max(typical / 4) => last.1 = band.1,
            _ => merged.push(band),
        }
    }
    typical = median(merged.iter().map(len)).unwrap_or(typical);
    // Drop specks.
    merged.retain(|b| len(b) >= 2.max(typical / 3));
    let Some(typical) = median(merged.iter().map(len)) else { return Vec::new() };

    // Split bands where touching handwriting merged several rows, at the profile's lowest
    // point near each expected cut.
    let mut rows: Vec<(usize, usize)> = Vec::new();
    for band in merged {
        let count = len(&band);
        let parts = (count as f64 / typical as f64).round() as usize;
        if parts < 2 || count as f64 <= typical as f64 * 1.6 {
            rows.push(band);
            continue;
        }
        let mut cuts = Vec::new();
        for p in 1..parts {
            let ideal = band.0 + count * p / parts;
            let window = 1.max(typical / 3);
            let lo = (band.0 + 1).max(ideal.saturating_sub(window));
            let hi = (band.1 - 1).min(ideal + window);
            if lo > hi {
                continue;
            }
            let cut = (lo..=hi).fold(lo, |best, y| if smooth[y] < smooth[best] { y } else { best });
            cuts.push(cut);
        }
        let mut from = band.0;
        for cut in cuts {
            if cut > from {
                rows.push((from, cut));
                from = cut + 1;
            }
        }
        if from <= band.1 {
            rows.push((from, band.1));
        }
    }

    // Left and right ink extent of each row.
    let (w, h) = (width as f64, height as f64);
    rows.into_iter()
        .filter_map(|(top, bottom)| {
            let mut columns = vec![false; width];
            for y in top..=bottom {
                for x in x0..x1 {
                    if pixels[y * width + x] < dark {
                        columns[x] = true;
                    }
                }
            }
            let inked: Vec<usize> = (x0..x1).filter(|&x| columns[x]).collect();
            if inked.is_empty() {
                return None;
            }
            let left = inked[inked.len() / 100];
            let right = inked[inked.len() - 1 - inked.len() / 100];
            Some(Rect::new(
                left as f64 / w,
                top as f64 / h,
                (right - left + 1) as f64 / w,
                (bottom - top + 1) as f64 / h,
            ))
        })
        .collect()
}

/// Lines of the text with writing on them (indices into `text_lines`). Image tag lines
/// aren't rows of writing on the page, so they don't count.
pub fn written_lines<S: AsRef<str>>(text_lines: &[S]) -> Vec<usize> {
    (0..text_lines.len())
        .filter(|&i| {
            let line = text_lines[i].as_ref();
            !line.trim().is_empty() && !markdown::is_image_line(line)
        })
        .collect()
}

/// Where an image area whose top is at `top` goes among `text_lines`: before the first
/// written line whose centre on the page is below it (by its recognized line where it has
/// one, else by the layout of the writing from `rows`, or failing that the recognized lines).
pub fn insertion_index<S: AsRef<str>>(
    top: f64,
    text_lines: &[S],
    ocr_lines: &[(String, Rect)],
    rows: &[Rect],
) -> usize {
    let written = written_lines(text_lines);
    let texts: Vec<&str> = ocr_lines.iter().map(|(t, _)| t.as_str()).collect();
    let boxes: Vec<Rect> = ocr_lines.iter().map(|(_, b)| *b).collect();
    let layout = layout(text_lines, ocr_lines, if rows.is_empty() { &boxes } else { rows }, !rows.is_empty());
    for (position, &index) in written.iter().enumerate() {
        let center = gaps::best_match(text_lines[index].as_ref(), &texts)
            .map(|m| ocr_lines[m].1.mid_y())
            .or_else(|| layout.as_ref().map(|l| l.center_y(position)));
        if center.is_some_and(|c| c > top) {
            return index;
        }
    }
    text_lines.len()
}

/// Where the written lines are on the page. The text's line breaks follow the paper, so
/// written line `k` (counting only non-blank lines) sits about `k + 0.5` line pitches below
/// the top of the writing. Lines matched to recognized text pin the mapping locally.
#[derive(Debug, Clone, PartialEq)]
pub struct LineLayout {
    /// Half a line above the first row's centre and below the last's, so that `count` lines
    /// fill the span evenly.
    pub top: f64,
    pub bottom: f64,
    /// Number of written (non-blank) lines.
    pub count: usize,
    /// Written-line positions pinned to a recognized line's box, in reading order.
    pub anchors: Vec<(usize, Rect)>,
}

impl LineLayout {
    pub fn pitch(&self) -> f64 {
        (self.bottom - self.top) / self.count.max(1) as f64
    }

    /// Estimated vertical centre of written line `position`: linear between the top and
    /// bottom of the writing, corrected piecewise between anchors.
    pub fn center_y(&self, position: usize) -> f64 {
        let mut points = vec![(-0.5, self.top)];
        points.extend(self.anchors.iter().map(|(p, b)| (*p as f64, b.mid_y())));
        points.push((self.count as f64 - 0.5, self.bottom));
        let x = position as f64;
        for k in 1..points.len() {
            if x <= points[k].0 {
                let (a, b) = (points[k - 1], points[k]);
                return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0);
            }
        }
        // Past the last line: keep going at the last segment's spacing.
        let (a, b) = (points[points.len() - 2], points[points.len() - 1]);
        b.1 + (b.1 - a.1) * (x - b.0) / (b.0 - a.0)
    }
}

/// The layout of the writing: its vertical span from the first and last rows of `extent`
/// (the ink rows, or failing that the recognized lines), and anchors where a written line
/// matches recognized text and, with `check_spacing`, its box is where the even spacing
/// roughly expects it.
pub fn layout<S: AsRef<str>>(
    text_lines: &[S],
    ocr_lines: &[(String, Rect)],
    extent: &[Rect],
    check_spacing: bool,
) -> Option<LineLayout> {
    let written = written_lines(text_lines);
    if written.is_empty() || extent.is_empty() {
        return None;
    }
    // Centres of the first and last rows, not the ink's outer edges: a tall first line (a
    // signature, a heading) or a small page number would otherwise shift every line.
    let first_y = extent.iter().map(Rect::mid_y).fold(f64::INFINITY, f64::min);
    let last_y = extent.iter().map(Rect::mid_y).fold(f64::NEG_INFINITY, f64::max);
    let n = written.len() as f64;
    let pitch = if written.len() > 1 {
        (last_y - first_y) / (n - 1.0)
    } else {
        extent.iter().map(Rect::max_y).fold(f64::NEG_INFINITY, f64::max)
            - extent.iter().map(Rect::min_y).fold(f64::INFINITY, f64::min)
    };
    if pitch <= 0.0 {
        return None;
    }
    let mut layout = LineLayout {
        top: first_y - pitch / 2.0,
        bottom: last_y + pitch / 2.0,
        count: written.len(),
        anchors: Vec::new(),
    };
    let texts: Vec<&str> = ocr_lines.iter().map(|(t, _)| t.as_str()).collect();
    let mut last = (-0.5, layout.top);
    for (p, &i) in written.iter().enumerate() {
        let Some(m) = gaps::best_match(text_lines[i].as_ref(), &texts) else { continue };
        let y = ocr_lines[m].1.mid_y();
        // In reading order, inside the writing, and spaced like lines of writing (a match
        // whose spacing from the previous anchor is far off is probably the wrong line).
        let spacing = (y - last.1) / (p as f64 - last.0);
        if y <= layout.top || y >= layout.bottom || (check_spacing && !(spacing > pitch * 0.5 && spacing < pitch * 2.0))
        {
            continue;
        }
        layout.anchors.push((p, ocr_lines[m].1));
        last = (p as f64, y);
    }
    Some(layout)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A white page with dark bars for rows of writing at the given pixel rows.
    fn page(width: usize, height: usize, rows: &[(usize, usize, usize, usize)]) -> Vec<u8> {
        let mut pixels = vec![235u8; width * height];
        for &(top, bottom, left, right) in rows {
            for y in top..=bottom {
                for x in left..=right {
                    // Gaps between "letters", like real writing.
                    if x % 9 < 6 {
                        pixels[y * width + x] = 40;
                    }
                }
            }
        }
        pixels
    }

    #[test]
    fn an_area_goes_before_the_first_line_below_its_top() {
        let text = ["Ensimmäinen rivi", "Toinen rivi", "", "Kolmas rivi"];
        let ocr = [
            ("Ensimmäinen rivi".to_owned(), Rect::new(0.1, 0.1, 0.5, 0.02)),
            ("Toinen rivi".to_owned(), Rect::new(0.1, 0.2, 0.5, 0.02)),
            ("Kolmas rivi".to_owned(), Rect::new(0.1, 0.7, 0.5, 0.02)),
        ];
        assert_eq!(insertion_index(0.05, &text, &ocr, &[]), 0);
        assert_eq!(insertion_index(0.3, &text, &ocr, &[]), 3);
        assert_eq!(insertion_index(0.9, &text, &ocr, &[]), 4);
    }

    #[test]
    fn finds_rows_of_writing_top_first() {
        let rows = [(100, 120, 60, 500), (160, 180, 60, 420), (220, 240, 60, 540)];
        let found = detect(&page(600, 800, &rows), 600, 800);
        assert_eq!(found.len(), 3, "{found:?}");
        for (rect, (top, bottom, left, _)) in found.iter().zip(rows) {
            // Smoothing widens a row by a pixel or two.
            assert!((rect.y * 800.0 - top as f64).abs() <= 3.0, "{rect:?}");
            assert!((rect.max_y() * 800.0 - (bottom + 1) as f64).abs() <= 3.0, "{rect:?}");
            assert!((rect.x * 600.0 - left as f64).abs() <= 6.0, "{rect:?}");
        }
        assert!(found[1].width < found[2].width);
    }

    #[test]
    fn splits_touching_rows() {
        // Two rows of writing all but touching, then normal rows: the first band is split
        // where the ink is thinnest.
        let rows = [(100, 119, 60, 500), (122, 141, 60, 500), (200, 220, 60, 500), (260, 280, 60, 500)];
        let found = detect(&page(600, 800, &rows), 600, 800);
        assert_eq!(found.len(), 4, "{found:?}");
        assert!((found[0].max_y() * 800.0 - 121.0).abs() <= 2.0, "{found:?}");
        assert!((found[1].y * 800.0 - 121.0).abs() <= 2.0, "{found:?}");
    }

    #[test]
    fn a_blank_or_tiny_page_has_no_rows() {
        assert!(detect(&vec![240; 400 * 400], 400, 400).is_empty());
        assert!(detect(&[0; 100], 10, 10).is_empty());
    }

    #[test]
    fn layout_spaces_lines_evenly_and_anchors_matches() {
        let text = ["Hyvä ystävä,", "", "kiitos [?] kirjeestä", "Terveisin Aino"];
        let rows = [Rect::new(0.1, 0.1, 0.8, 0.04), Rect::new(0.1, 0.2, 0.8, 0.04), Rect::new(0.1, 0.3, 0.8, 0.04)];
        let ocr = vec![("kiitos pitkästä kirjeestä".to_owned(), Rect::new(0.1, 0.21, 0.7, 0.04))];
        let l = layout(&text, &ocr, &rows, true).unwrap();
        assert_eq!(l.count, 3);
        assert!((l.pitch() - 0.1).abs() < 1e-9);
        assert_eq!(l.anchors.len(), 1);
        assert!((l.center_y(1) - 0.23).abs() < 1e-9, "the anchor pins it");
        // Between the top of the writing (0.07) and the anchor, and the anchor and the bottom.
        assert!((l.center_y(0) - (0.07 + 0.16 / 3.0)).abs() < 1e-9);
        assert!((l.center_y(2) - (0.23 + 0.14 / 1.5)).abs() < 1e-9);
        assert_eq!(written_lines(&["a", " ", "![Kuva](figure:abc)", "b"]), [0, 3]);
    }
}
