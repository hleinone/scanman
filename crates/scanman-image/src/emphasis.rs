//! How recognized text is printed, from the page's pixels: how thick a line's strokes are
//! (bold lines may be headings), and which words stand out from the page's typical word as
//! bold (thicker strokes), italic (slanted) or underlined (a thin rule under the word).
//!
//! Tesseract's own font attributes aren't used: its LSTM engine doesn't give them.

use image::GrayImage;
use scanman_core::geometry::Rect;
use scanman_core::model::{TextLine, Word};
use scanman_core::text::median;

/// The longest side of the grey copy the measurements are made on.
pub const STYLE_SIDE: u32 = 2400;

/// A word is bold when its strokes are this much thicker than the page's typical word.
pub const BOLD_RATIO: f64 = 1.35;
/// A word is italic when it leans this much more (x per unit of height) than the typical word.
pub const ITALIC_SLANT: f64 = 0.15;

/// Sets each line's stroke thickness (`TextLine::stroke`) and, with `mark` on, its text with
/// the emphasis found (`TextLine::styled`, none when it has none). `words` are the lines'
/// words, line by line; a line without them gets no emphasis. `gray` is the straightened page
/// (any size; `grayscale(page, STYLE_SIDE)` is enough).
///
/// A word is measured across its line's height, so short and tall words compare evenly.
pub fn measure(gray: &GrayImage, lines: &mut [TextLine], words: &[Vec<Word>], mark: bool) {
    if lines.is_empty() {
        return;
    }
    let page = Pixels::new(gray);
    for line in lines.iter_mut() {
        line.stroke = stroke(&page, line.bbox);
        line.styled = None;
    }
    if !mark || words.len() != lines.len() {
        return;
    }
    let boxed: Vec<Vec<(&str, Rect)>> = lines
        .iter()
        .zip(words)
        .map(|(line, words)| {
            words
                .iter()
                .map(|w| (w.text.as_str(), Rect::new(w.bbox.x, line.bbox.y, w.bbox.width, line.bbox.height)))
                .collect()
        })
        .collect();
    let all = || boxed.iter().flatten();
    let Some(typical_stroke) = median(all().filter_map(|(_, b)| stroke(&page, *b))) else { return };
    let typical_slant =
        median(all().filter(|(t, _)| t.chars().count() >= 4).filter_map(|(_, b)| slant(&page, *b))).unwrap_or(0.0);
    for (line, words) in lines.iter_mut().zip(&boxed) {
        let styles = word_styles(&page, words, typical_stroke, typical_slant);
        let texts: Vec<&str> = words.iter().map(|(t, _)| *t).collect();
        line.styled = styled_text(&texts, &styles);
    }
}

/// A grey page and the level below which a pixel is ink.
struct Pixels<'a> {
    data: &'a [u8],
    width: usize,
    height: usize,
    ink: u8,
}

impl<'a> Pixels<'a> {
    fn new(gray: &'a GrayImage) -> Self {
        let mut histogram = [0usize; 256];
        for &p in gray.as_raw() {
            histogram[p as usize] += 1;
        }
        let half = gray.as_raw().len() / 2;
        let mut seen = 0;
        let paper = histogram.iter().position(|&n| {
            seen += n;
            seen > half
        });
        let ink = (paper.unwrap_or(255) as f64 * 0.6).max(30.0) as u8;
        Self { data: gray.as_raw(), width: gray.width() as usize, height: gray.height() as usize, ink }
    }

    fn dark(&self, x: usize, y: usize) -> bool {
        self.data[y * self.width + x] < self.ink
    }

    /// A normalized box in pixel columns and rows (`x0..x1`, `y0..y1`), when it's big enough.
    fn rect(&self, r: Rect) -> Option<(usize, usize, usize, usize)> {
        let (w, h) = (self.width as f64, self.height as f64);
        let x0 = (r.min_x() * w).max(0.0) as usize;
        let x1 = ((r.max_x() * w).min(w)) as usize;
        let y0 = (r.min_y() * h).max(0.0) as usize;
        let y1 = ((r.max_y() * h).min(h)) as usize;
        (x1 >= x0 + 4 && y1 >= y0 + 4).then_some((x0, x1, y0, y1))
    }
}

/// Stroke thickness in a box, relative to its height: the mean length of horizontal runs of
/// ink (a bold letter's stems are longer runs). None when there's too little ink to tell.
fn stroke(page: &Pixels, r: Rect) -> Option<f64> {
    let (x0, x1, y0, y1) = page.rect(r)?;
    let (mut ink, mut runs) = (0usize, 0usize);
    for y in y0..y1 {
        // A rule across the word (an underline) isn't a stroke.
        if is_rule(page, y, x0, x1) {
            continue;
        }
        let mut in_run = false;
        for x in x0..x1 {
            let dark = page.dark(x, y);
            if dark {
                ink += 1;
                if !in_run {
                    runs += 1;
                }
            }
            in_run = dark;
        }
    }
    (runs >= 10).then(|| ink as f64 / runs as f64 / (y1 - y0) as f64)
}

/// Whether row `y` is one unbroken run of ink across most of `x0..x1` (a rule; the serifs
/// along a baseline have gaps between the letters).
fn is_rule(page: &Pixels, y: usize, x0: usize, x1: usize) -> bool {
    let (mut longest, mut run) = (0, 0);
    for x in x0..x1 {
        run = if page.dark(x, y) { run + 1 } else { 0 };
        longest = longest.max(run);
    }
    longest as f64 >= (x1 - x0) as f64 * 0.8
}

/// The slant of the writing in a box: the shear (x shift per unit of height) that makes its
/// strokes most upright, from the left edges of its strokes (so thick or blurred strokes
/// count no more than thin ones). Positive leans right, as italics do.
fn slant(page: &Pixels, r: Rect) -> Option<f64> {
    let (x0, x1, y0, y1) = page.rect(r)?;
    let (w, h) = (x1 - x0, y1 - y0);
    let mut edges = Vec::new();
    for y in y0..y1 {
        if is_rule(page, y, x0, x1) {
            continue;
        }
        for x in x0..x1 {
            let dark = page.dark(x, y);
            if dark && (x == x0 || !page.dark(x - 1, y)) || dark && (x + 1 == x1 || !page.dark(x + 1, y)) {
                edges.push(((x - x0) as f64, (y1 - 1 - y) as f64));
            }
        }
    }
    if edges.len() < 20 {
        return None;
    }
    let mut columns = vec![0u32; w + h + 2];
    let mut best = (0.0, -1.0);
    for step in -20..=20 {
        let shear = step as f64 * 0.025;
        columns.iter_mut().for_each(|c| *c = 0);
        for &(x, up) in &edges {
            let at = (x - shear * up).round() as i64 + (h / 2) as i64 + 1;
            if let Some(c) = usize::try_from(at).ok().and_then(|at| columns.get_mut(at)) {
                *c += 1;
            }
        }
        let score: f64 = columns.iter().map(|&c| (c as f64) * (c as f64)).sum();
        if score > best.1 {
            best = (shear, score);
        }
    }
    Some(best.0)
}

/// Whether a thin rule of ink runs under most of the word, at or just below its bottom.
fn underlined(page: &Pixels, r: Rect) -> bool {
    let Some((x0, x1, y0, y1)) = page.rect(r) else { return false };
    let (w, h) = (x1 - x0, y1 - y0);
    if w < 6 {
        return false;
    }
    let from = y1.saturating_sub(h / 6);
    let to = (y1 + h / 3).min(page.height);
    let rows: Vec<bool> = (from..to).map(|y| is_rule(page, y, x0, x1)).collect();
    // A thin band of such rows, not a block of them.
    let Some(first) = rows.iter().position(|&r| r) else { return false };
    let band = rows[first..].iter().take_while(|&&r| r).count();
    band <= (h / 6).max(2)
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct WordStyle {
    pub bold: bool,
    pub italic: bool,
    pub underline: bool,
}

impl WordStyle {
    fn is_plain(&self) -> bool {
        !self.bold && !self.italic && !self.underline
    }
}

/// A line's words' styles, marked only where a word clearly stands out from the page's
/// typical word. A line bold as a whole is a heading's business, not emphasis, so all-bold
/// lines get no bold.
fn word_styles(page: &Pixels, words: &[(&str, Rect)], typical_stroke: f64, typical_slant: f64) -> Vec<WordStyle> {
    let mut styles: Vec<WordStyle> = words
        .iter()
        .map(|&(text, b)| {
            let letters = text.chars().filter(|c| c.is_alphabetic()).count();
            let mut style = WordStyle::default();
            if letters < 2 {
                return style;
            }
            style.bold = stroke(page, b).is_some_and(|s| s >= typical_stroke * BOLD_RATIO);
            style.italic = letters >= 4 && slant(page, b).is_some_and(|s| s - typical_slant >= ITALIC_SLANT);
            style.underline = letters >= 3 && underlined(page, b);
            style
        })
        .collect();
    if styles.len() >= 2 && styles.iter().all(|s| s.bold) {
        styles.iter_mut().for_each(|s| s.bold = false);
    }
    styles
}

/// The line's words with their emphasis: `**bold**`, `*italic*`, `<u>underline</u>`; next
/// words in the same style share one span, and punctuation at a span's ends stays outside it.
/// None when nothing is emphasized.
pub fn styled_text(words: &[&str], styles: &[WordStyle]) -> Option<String> {
    if words.len() != styles.len() || styles.iter().all(WordStyle::is_plain) {
        return None;
    }
    let mut out: Vec<String> = Vec::new();
    let mut i = 0;
    while i < words.len() {
        let style = styles[i];
        let mut j = i;
        while j + 1 < words.len() && styles[j + 1] == style {
            j += 1;
        }
        let span = words[i..=j].join(" ");
        let marked = |c: char| c.is_alphanumeric();
        match (span.find(marked), span.rfind(marked)) {
            (Some(start), Some(last)) if !style.is_plain() => {
                let end = last + span[last..].chars().next().map_or(1, char::len_utf8);
                let mut inner = span[start..end].to_owned();
                if style.underline {
                    inner = format!("<u>{inner}</u>");
                }
                if style.italic {
                    inner = format!("*{inner}*");
                }
                if style.bold {
                    inner = format!("**{inner}**");
                }
                out.push(format!("{}{inner}{}", &span[..start], &span[end..]));
            }
            _ => out.push(span),
        }
        i = j + 1;
    }
    Some(out.join(" "))
}

#[cfg(test)]
mod tests {
    use super::*;

    const B: WordStyle = WordStyle { bold: true, italic: false, underline: false };
    const I: WordStyle = WordStyle { bold: false, italic: true, underline: false };
    const U: WordStyle = WordStyle { bold: false, italic: false, underline: true };
    const P: WordStyle = WordStyle { bold: false, italic: false, underline: false };

    #[test]
    fn spans_are_merged_and_punctuation_stays_outside() {
        let words = ["Tämä", "on", "tärkeä", "asia,", "ja", "tämä", "alleviivattu."];
        assert_eq!(
            styled_text(&words, &[P, P, B, B, P, I, U]).as_deref(),
            Some("Tämä on **tärkeä asia**, ja *tämä* <u>alleviivattu</u>.")
        );
        assert_eq!(styled_text(&words, &[P; 7]), None);
        let both = WordStyle { bold: true, italic: true, underline: false };
        assert_eq!(styled_text(&["(sana)"], &[both]).as_deref(), Some("(***sana***)"));
        assert_eq!(styled_text(&["—"], &[B]).as_deref(), Some("—"), "nothing to mark");
    }

    /// The emphasis test page (`scanman-ocr/tests/fixtures`, made-up Finnish in Georgia at 300
    /// dpi) with its words' boxes as drawn, and its text as marked.
    fn fixture() -> (GrayImage, Vec<TextLine>, Vec<Vec<Word>>, Vec<String>) {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../scanman-ocr/tests/fixtures");
        let page = crate::load(&dir.join("page-emphasis.png")).unwrap().to_luma8();
        let (w, h) = (page.width() as f64, page.height() as f64);
        let truth: Vec<String> =
            std::fs::read_to_string(dir.join("page-emphasis.md")).unwrap().lines().map(str::to_owned).collect();
        let mut words: Vec<Vec<Word>> = vec![Vec::new(); truth.len()];
        for row in std::fs::read_to_string(dir.join("page-emphasis.tsv")).unwrap().lines() {
            let f: Vec<&str> = row.split('\t').collect();
            let n = |i: usize| f[i].parse::<f64>().unwrap();
            let bbox = Rect::new(n(1) / w, n(2) / h, (n(3) - n(1)) / w, (n(4) - n(2)) / h);
            words[n(0) as usize].push(Word { text: f[5].to_owned(), bbox });
        }
        let lines = words
            .iter()
            .map(|ws| {
                let text = ws.iter().map(|w| w.text.as_str()).collect::<Vec<_>>().join(" ");
                let bbox = ws.iter().skip(1).fold(ws[0].bbox, |b, w| b.union(&w.bbox));
                TextLine::new(text, bbox, 1.0)
            })
            .collect();
        (page, lines, words, truth)
    }

    #[test]
    fn bold_italic_and_underlined_words_are_found() {
        let (page, mut lines, words, truth) = fixture();
        let gray = crate::grayscale(&image::DynamicImage::ImageLuma8(page), STYLE_SIDE);
        measure(&gray, &mut lines, &words, true);
        for (line, truth) in lines.iter().zip(&truth) {
            assert_eq!(line.marked_text(), truth);
            assert!(line.stroke.is_some());
        }
        // Off: the strokes are still measured, for headings.
        measure(&gray, &mut lines, &words, false);
        assert!(lines.iter().all(|l| l.styled.is_none() && l.stroke.is_some()));
    }

    #[test]
    fn found_on_a_worse_copy_too() {
        let (page, mut lines, words, truth) = fixture();
        // Blurred, greyer and with speckle, at about 200 dpi.
        let small = image::imageops::resize(
            &page,
            page.width() * 2 / 3,
            page.height() * 2 / 3,
            image::imageops::FilterType::Triangle,
        );
        let blurred = image::imageops::blur(&small, 0.8);
        let worse = GrayImage::from_fn(blurred.width(), blurred.height(), |x, y| {
            let p = blurred.get_pixel(x, y)[0] as f64;
            let h = (x.wrapping_mul(73_856_093) ^ y.wrapping_mul(19_349_663)) % 1000;
            let speck = if h < 3 { -120.0 } else { 0.0 };
            image::Luma([(70.0 + p * 0.65 + speck).clamp(0.0, 255.0) as u8])
        });
        measure(&worse, &mut lines, &words, true);
        let found: Vec<&str> = lines.iter().map(TextLine::marked_text).collect();
        assert_eq!(found, truth);
    }

    #[test]
    fn a_line_all_in_bold_gets_no_bold_marks() {
        let (page, mut lines, mut words, _) = fixture();
        // Only the bold words of the first line, as a line of their own.
        words[0].retain(|w| w.text == "syysjuhla");
        let again = words[0][0].clone();
        words[0].push(again);
        lines[0].text = "syysjuhla syysjuhla".into();
        measure(&page, &mut lines, &words, true);
        assert_eq!(lines[0].styled, None);
    }
}
