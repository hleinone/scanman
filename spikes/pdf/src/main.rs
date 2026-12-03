//! Phase 0, spike 3: a searchable PDF of a scan. The scan is drawn as an image filling the
//! page, and each recognized line is drawn on top as invisible text (fill opacity 0),
//! stretched horizontally to the line's box so selections line up with the scan.
//!
//! Usage: spike-pdf <scan.png> <lines.json> <font.ttf> <out.pdf>

use std::{env, fs};

use krilla::geom::{Point, Size, Transform};
use krilla::image::Image;
use krilla::metadata::Metadata;
use krilla::num::NormalizedF32;
use krilla::page::PageSettings;
use krilla::paint::Fill;
use krilla::text::{Font, TextDirection};
use krilla::Document;
use serde::Deserialize;

#[derive(Deserialize)]
struct Fixture {
    width_mm: f32,
    height_mm: f32,
    lines: Vec<Line>,
}

#[derive(Deserialize)]
struct Line {
    text: String,
    /// Normalized x, y, width, height; origin top-left.
    box_: [f32; 4],
}

const PT_PER_MM: f32 = 72.0 / 25.4;

/// Width of `text` at size 1 in the font's units per em, from its advance widths.
fn text_width(face: &ttf_parser::Face, text: &str) -> f32 {
    let upem = face.units_per_em() as f32;
    text.chars()
        .map(|c| {
            face.glyph_index(c)
                .and_then(|g| face.glyph_hor_advance(g))
                .unwrap_or(0) as f32
                / upem
        })
        .sum()
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let [_, scan, lines, font_path, out] = &args[..] else {
        eprintln!("usage: spike-pdf <scan.png> <lines.json> <font.ttf> <out.pdf>");
        std::process::exit(2);
    };
    let json = fs::read_to_string(lines).unwrap().replace("\"box\"", "\"box_\"");
    let fixture: Fixture = serde_json::from_str(&json).unwrap();
    let font_data = fs::read(font_path).unwrap();
    let face = ttf_parser::Face::parse(&font_data, 0).unwrap();
    let font = Font::new(font_data.clone().into(), 0).unwrap();
    let image = Image::from_png(fs::read(scan).unwrap().into(), true).unwrap();

    let (w, h) = (fixture.width_mm * PT_PER_MM, fixture.height_mm * PT_PER_MM);
    let mut doc = Document::new();
    doc.set_metadata(
        Metadata::new()
            .title("Kalastusseuran vuosikokous (alkuperäinen)".into())
            .authors(vec!["Esimerkki".into()])
            .keywords(vec!["kokous".into(), "kalastus".into()])
            .language("fi-FI".into()),
    );
    let mut page = doc.start_page_with(PageSettings::from_wh(w, h).unwrap());
    let mut surface = page.surface();
    surface.draw_image(image, Size::from_wh(w, h).unwrap());

    surface.set_fill(Some(Fill {
        opacity: NormalizedF32::ZERO,
        ..Fill::default()
    }));
    for line in &fixture.lines {
        let [x, y, bw, bh] = line.box_;
        let (x, y, bw, bh) = (x * w, y * h, bw * w, bh * h);
        let size = bh; // box height ≈ ascender to descender
        let natural = text_width(&face, &line.text) * size;
        let stretch = if natural > 0.0 { bw / natural } else { 1.0 };
        // Baseline about 80 % down the box.
        surface.push_transform(&Transform::from_row(stretch, 0.0, 0.0, 1.0, x, y + bh * 0.8));
        surface.draw_text(Point::from_xy(0.0, 0.0), font.clone(), size, &line.text, false, TextDirection::Auto);
        surface.pop();
    }
    surface.finish();
    page.finish();
    fs::write(out, doc.finish().unwrap()).unwrap();
    println!("wrote {out}");
}
