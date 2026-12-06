//! The scans' PDF: each page's straightened scan at its physical size, with its text laid
//! over it invisibly (fill opacity 0) so it can be searched and copied.
//!
//! A page's text is its section of the document text, which may differ from what was read
//! off the scan. It's shared out over the page's recognized lines in proportion to how much
//! each line held, and each line's share is stretched to the line's width, so a selection
//! still lines up with the writing. A page with no recognized lines gets its text flowed
//! inside the margins.

use std::sync::OnceLock;

use krilla::Document;
use krilla::geom::{Point, Size, Transform};
use krilla::image::Image;
use krilla::metadata::Metadata;
use krilla::num::NormalizedF32;
use krilla::page::PageSettings;
use krilla::paint::Fill;
use krilla::surface::Surface;
use krilla::text::{Font, TextDirection};
use scanman_core::geometry::Rect;
use scanman_core::markdown::plain_text;
use scanman_core::metadata::DocumentMetadata;

use crate::plan::Words;

/// One page of the scans' PDF.
pub struct ScanPage {
    /// The straightened scan.
    pub jpeg: Vec<u8>,
    /// Its size in points.
    pub width: f32,
    pub height: f32,
    /// The lines read off it: their text and boxes (normalized, origin top-left).
    pub lines: Vec<(String, Rect)>,
    /// Its text (Markdown, without page markers).
    pub text: String,
}

/// The size in points of a `w` × `h` pixel scan: its real size when its resolution is
/// known (100 dpi or more), else fitted to an A4 page's height.
pub fn page_size(w: u32, h: u32, dpi: Option<f64>) -> (f32, f32) {
    let (w, h) = (f64::from(w), f64::from(h));
    let scale = match dpi {
        Some(dpi) if dpi >= 100.0 => 72.0 / dpi,
        _ => 842.0 / w.max(h).max(1.0),
    };
    ((w * scale) as f32, (h * scale) as f32)
}

/// The PDF's bytes.
pub fn scan_pdf(pages: &[ScanPage], metadata: &DocumentMetadata, words: &Words) -> Result<Vec<u8>, String> {
    if pages.is_empty() {
        return Err("no pages".to_owned());
    }
    let face = TextFace::get();
    let font = Font::new(face.data.to_vec().into(), 0).ok_or("the font couldn't be loaded")?;
    let mut document = Document::new();
    document.set_metadata(pdf_metadata(metadata, words));
    for page in pages {
        let image = Image::from_jpeg(page.jpeg.clone().into(), true)?;
        let size = Size::from_wh(page.width, page.height).ok_or("a page has no size")?;
        let settings = PageSettings::from_wh(page.width, page.height).ok_or("a page has no size")?;
        let mut pdf_page = document.start_page_with(settings);
        let mut surface = pdf_page.surface();
        surface.draw_image(image, size);
        surface.set_fill(Some(Fill { opacity: NormalizedF32::ZERO, ..Fill::default() }));
        let text = plain_text(&page.text);
        let boxes: Vec<(&str, Rect)> = page
            .lines
            .iter()
            .filter(|(t, b)| !t.trim().is_empty() && b.width > 0.0 && b.height > 0.0)
            .map(|(t, b)| (t.as_str(), *b))
            .collect();
        if boxes.is_empty() {
            flowed(&mut surface, &font, face, &text, page.width, page.height);
        } else {
            for (line, b) in shared_out(&text, &boxes).into_iter().zip(&boxes) {
                let (x, y) = (b.1.x as f32 * page.width, b.1.y as f32 * page.height);
                let (w, h) = (b.1.width as f32 * page.width, b.1.height as f32 * page.height);
                if line.is_empty() || w < 1.0 || h < 1.0 {
                    continue;
                }
                let size = h * 0.85;
                let natural = face.width(&line) * size;
                let stretch = if natural > 0.0 { w / natural } else { 1.0 };
                surface.push_transform(&Transform::from_row(stretch, 0.0, 0.0, 1.0, x, y + size));
                surface.draw_text(Point::from_xy(0.0, 0.0), font.clone(), size, &line, false, TextDirection::Auto);
                surface.pop();
            }
        }
        surface.finish();
        pdf_page.finish();
    }
    document.finish().map_err(|e| format!("{e:?}"))
}

fn pdf_metadata(m: &DocumentMetadata, words: &Words) -> Metadata {
    let title = if words.original.contains("{name}") {
        words.original.replace("{name}", &m.title)
    } else {
        format!("{} (original)", m.title)
    };
    let mut metadata = Metadata::new().title(title);
    if !m.author.is_empty() {
        metadata = metadata.authors(vec![m.author.clone()]);
    }
    let keywords: Vec<String> = m.keyword_list().into_iter().map(str::to_owned).collect();
    if !keywords.is_empty() {
        metadata = metadata.keywords(keywords);
    }
    if !m.language.is_empty() {
        metadata = metadata.language(m.language.clone());
    }
    let subject = crate::text_pdf::subject(m, words);
    if !subject.is_empty() {
        metadata = metadata.description(subject);
    }
    metadata
}

/// `text`'s words shared out over the lines in order: each line gets about as large a share
/// of the text as it held of what was read. When the text is what was read, each line gets
/// its own words back.
pub fn shared_out(text: &str, lines: &[(&str, Rect)]) -> Vec<String> {
    // Measured the same way on both sides: a word's characters and the space after it.
    let weigh = |t: &str| t.split_whitespace().map(|w| w.chars().count() + 1).sum::<usize>();
    let weights: Vec<f64> = lines.iter().map(|(t, _)| weigh(t).max(1) as f64).collect();
    let total: f64 = weights.iter().sum();
    let words: Vec<&str> = text.split_whitespace().collect();
    let length = weigh(text) as f64;
    let mut out = vec![Vec::new(); lines.len()];
    let (mut line, mut ends, mut at) = (0, weights[0] / total, 0.0);
    for word in words {
        let size = (word.chars().count() + 1) as f64;
        // The line the word's middle falls in.
        let middle = (at + size / 2.0) / length;
        while middle > ends && line + 1 < lines.len() {
            line += 1;
            ends += weights[line] / total;
        }
        out[line].push(word);
        at += size;
    }
    out.into_iter().map(|w| w.join(" ")).collect()
}

/// The text wrapped inside the page's margins as one block, at the largest size up to 12 pt
/// that fits. Search and copy work; a selection doesn't line up with the writing.
fn flowed(surface: &mut Surface, font: &Font, face: &TextFace, text: &str, width: f32, height: f32) {
    let words: Vec<&str> = text.split_whitespace().collect();
    if words.is_empty() {
        return;
    }
    let (left, top) = (width * 0.06, height * 0.05);
    let (room, tall) = (width - 2.0 * left, height - 2.0 * top);
    let mut size = 12.0f32;
    let lines = loop {
        let lines = wrapped(face, &text.split('\n').collect::<Vec<_>>(), size, room);
        if lines.len() as f32 * size * 1.2 <= tall || size <= 2.0 {
            break lines;
        }
        size *= 0.9;
    };
    for (i, line) in lines.iter().enumerate() {
        let y = top + size * (1.2 * i as f32 + 1.0);
        surface.draw_text(Point::from_xy(left, y), font.clone(), size, line, false, TextDirection::Auto);
    }
}

/// The paragraphs' lines broken to fit `room` points at `size`.
fn wrapped(face: &TextFace, paragraphs: &[&str], size: f32, room: f32) -> Vec<String> {
    let mut lines = Vec::new();
    for paragraph in paragraphs {
        let mut line = String::new();
        for word in paragraph.split_whitespace() {
            let longer = if line.is_empty() { word.to_owned() } else { format!("{line} {word}") };
            if !line.is_empty() && face.width(&longer) * size > room {
                lines.push(std::mem::replace(&mut line, word.to_owned()));
            } else {
                line = longer;
            }
        }
        if !line.is_empty() {
            lines.push(line);
        }
    }
    lines
}

/// The font the invisible text is in (Libertinus Serif, from Typst's own fonts) and its
/// advance widths.
struct TextFace {
    data: &'static [u8],
    face: ttf_parser::Face<'static>,
}

impl TextFace {
    fn get() -> &'static TextFace {
        static FACE: OnceLock<TextFace> = OnceLock::new();
        FACE.get_or_init(|| {
            let mut fallback = None;
            for data in typst_assets::fonts() {
                let Ok(face) = ttf_parser::Face::parse(data, 0) else { continue };
                let family = face
                    .names()
                    .into_iter()
                    .find(|n| n.name_id == ttf_parser::name_id::FAMILY && n.is_unicode())
                    .and_then(|n| n.to_string());
                if family.as_deref() == Some("Libertinus Serif") && face.is_regular() {
                    return TextFace { data, face };
                }
                fallback.get_or_insert(TextFace { data, face });
            }
            fallback.expect("Typst's fonts are built in")
        })
    }

    /// `text`'s width at size 1.
    fn width(&self, text: &str) -> f32 {
        let em = f32::from(self.face.units_per_em());
        text.chars()
            .map(|c| self.face.glyph_index(c).and_then(|g| self.face.glyph_hor_advance(g)).map_or(0.0, f32::from) / em)
            .sum()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rect(y: f64) -> Rect {
        Rect::new(0.1, y, 0.8, 0.03)
    }

    #[test]
    fn the_text_as_read_goes_back_line_by_line() {
        let lines = [("Hyvä Liisa,", rect(0.1)), ("kiitos kortista, joka tuli", rect(0.15)), ("eilen.", rect(0.2))];
        let text = "Hyvä Liisa,\n\nkiitos kortista, joka tuli eilen.";
        assert_eq!(shared_out(text, &lines), ["Hyvä Liisa,", "kiitos kortista, joka tuli", "eilen."]);
    }

    #[test]
    fn edited_text_is_shared_out_in_proportion() {
        let lines = [("Hyva Lisa", rect(0.1)), ("kitos kortsta", rect(0.15))];
        let shared = shared_out("Hyvä Liisa, kiitos kortista ja terveisiä", &lines);
        assert_eq!(shared, ["Hyvä Liisa, kiitos", "kortista ja terveisiä"]);
        // More lines than words: some stay empty, the words keep their order.
        let many = [("a", rect(0.1)), ("b", rect(0.2)), ("c", rect(0.3)), ("d", rect(0.4))];
        assert_eq!(shared_out("yksi kaksi", &many).concat(), "yksikaksi");
        assert_eq!(shared_out("", &many), ["", "", "", ""]);
    }

    #[test]
    fn page_sizes() {
        let (w, h) = page_size(2480, 3508, Some(300.0));
        assert!((w - 595.2).abs() < 0.1 && (h - 841.92).abs() < 0.1);
        let (w, h) = page_size(1000, 2000, None);
        assert!((w - 421.0).abs() < 0.01 && (h - 842.0).abs() < 0.01);
    }

    fn jpeg(w: u32, h: u32) -> Vec<u8> {
        let image = image::GrayImage::from_fn(w, h, |x, y| image::Luma([((x * 3 + y) % 256) as u8]));
        let mut out = Vec::new();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, 80).encode_image(&image).unwrap();
        out
    }

    #[test]
    fn a_searchable_pdf_of_the_scans() {
        let pages = [
            ScanPage {
                jpeg: jpeg(200, 280),
                width: 595.0,
                height: 842.0,
                lines: vec![("Vuosikokous".into(), rect(0.1)), ("pidettiin seurantalolla".into(), rect(0.15))],
                text: "# Vuosikokous\n\nPidettiin seurantalolla.".into(),
            },
            ScanPage {
                jpeg: jpeg(200, 280),
                width: 595.0,
                height: 842.0,
                lines: vec![],
                text: "Käsin kirjoitettu.".into(),
            },
        ];
        let metadata =
            DocumentMetadata { title: "Kokous".into(), author: "Aino".into(), ..DocumentMetadata::default() };
        let words = Words { original: "{name} (alkuperäinen)".into(), ..Words::default() };
        let pdf = scan_pdf(&pages, &metadata, &words).unwrap();
        assert!(pdf.starts_with(b"%PDF-"));
        let has = |needle: &[u8]| pdf.windows(needle.len()).any(|w| w == needle);
        assert!(has(b"/DCTDecode") && has(b"/Count 2"));
        if let Ok(path) = std::env::var("SCANMAN_SCAN_PDF") {
            std::fs::write(path, &pdf).unwrap();
        }
        assert!(scan_pdf(&[], &metadata, &words).is_err());
    }
}
