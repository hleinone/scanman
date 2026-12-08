//! The PDF from the document text: the Markdown (comrak) turned into Typst markup and
//! typeset by Typst on A4 pages with page numbers, its images cut from the scans, and the
//! details in the PDF's metadata, never in its text. No page markers. The fonts are built in
//! (`fonts`: Libertinus Serif, DejaVu Sans Mono), so it looks the same on every system.

use std::collections::BTreeMap;

use comrak::nodes::{AstNode, ListType, NodeValue, TableAlignment};
use comrak::{Arena, parse_document};
use scanman_core::document_text::removing_page_markers;
use scanman_core::markdown::figure_id_of_target;
use scanman_core::metadata::DocumentMetadata;
use scanman_core::recognized_text::DEFAULT_CAPTION;
use typst_as_lib::TypstEngine;

use crate::figures::Resolved;
use crate::plan::Words;

/// A crop for the PDF: its JPEG and its size in pixels.
pub struct Picture {
    pub jpeg: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// The text area's width and the tallest an image may be, in millimetres (A4, 25 mm margins).
const TEXT_WIDTH: f64 = 160.0;
const IMAGE_HEIGHT: f64 = 170.0;
/// Images are shown at no more than this resolution's size, so small ones stay small.
const IMAGE_DPI: f64 = 150.0;

/// The PDF's bytes. `pictures`: the resolved areas' crops, by area id.
pub fn text_pdf(
    text: &str,
    resolved: &BTreeMap<String, Resolved>,
    pictures: &BTreeMap<String, Picture>,
    metadata: &DocumentMetadata,
    words: &Words,
) -> Result<Vec<u8>, String> {
    let (source, files) = typst_source(text, resolved, pictures, metadata, words);
    let engine = TypstEngine::builder()
        .main_file(source)
        .fonts(crate::fonts::ALL)
        .with_static_file_resolver(files.iter().map(|(name, bytes)| (name.as_str(), bytes.clone())))
        .build();
    let document = engine.compile().output.map_err(|e| format!("{e:?}"))?;
    typst_pdf::pdf(&document, &typst_pdf::PdfOptions::default()).map_err(|e| format!("{e:?}"))
}

/// The Typst markup, and the image files it refers to.
pub fn typst_source(
    text: &str,
    resolved: &BTreeMap<String, Resolved>,
    pictures: &BTreeMap<String, Picture>,
    metadata: &DocumentMetadata,
    words: &Words,
) -> (String, Vec<(String, Vec<u8>)>) {
    let arena = Arena::new();
    let root = parse_document(&arena, &removing_page_markers(text), &crate::options());
    let mut writer =
        Writer { out: String::new(), resolved, pictures, default_caption: &words.default_caption, used: Vec::new() };
    writer.block(root);
    let files = writer
        .used
        .iter()
        .filter_map(|id| Some((resolved.get(id)?.file_name.clone(), pictures.get(id)?.jpeg.clone())))
        .collect();
    (format!("{}\n{}", preamble(metadata, words), writer.out), files)
}

/// A Typst string literal.
fn string(text: &str) -> String {
    let mut out = String::with_capacity(text.len() + 2);
    out.push('"');
    for c in text.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => {}
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// A language Typst knows the form of: two or three lowercase letters.
fn language(tag: &str) -> Option<String> {
    let primary = tag.split(['-', '_']).next()?.to_ascii_lowercase();
    ((2..=3).contains(&primary.len()) && primary.chars().all(|c| c.is_ascii_lowercase())).then_some(primary)
}

/// The PDFs' subject: the description, then the date and the source, which PDF has no
/// fields of its own for. Empty when there's none of them.
pub(crate) fn subject(m: &DocumentMetadata, words: &Words) -> String {
    [m.description.as_str(), words.date.as_str(), words.source.as_str()]
        .into_iter()
        .filter(|s| !s.is_empty())
        .collect::<Vec<_>>()
        .join("\n")
}

fn preamble(m: &DocumentMetadata, words: &Words) -> String {
    let authors: Vec<String> = if m.author.is_empty() { Vec::new() } else { vec![string(&m.author)] };
    let keywords: Vec<String> = m.keyword_list().iter().map(|k| string(k)).collect();
    let subject = subject(m, words);
    let array = |items: &[String]| format!("({}{})", items.join(", "), if items.len() == 1 { "," } else { "" });
    let lang = language(&m.language).map(|l| format!(", lang: {}", string(&l))).unwrap_or_default();
    format!(
        "#set document(title: {title}, author: {authors}, keywords: {keywords}, description: {subject}, date: none)
#set page(paper: \"a4\", margin: (x: 25mm, y: 25mm), numbering: \"1\")
#set text(font: (\"Libertinus Serif\", \"DejaVu Sans Mono\"), size: 11pt{lang})
#set par(justify: true)
#show heading: set block(above: 1.4em, below: 0.8em)
#show raw: set text(font: \"DejaVu Sans Mono\", size: 9pt)
#show table.cell.where(y: 0): set text(weight: \"bold\")
#show figure.caption: set text(size: 9.5pt)
",
        title = string(&m.title),
        authors = array(&authors),
        keywords = array(&keywords),
        subject = if subject.is_empty() { "none".to_owned() } else { string(&subject) },
    )
}

struct Writer<'r> {
    out: String,
    resolved: &'r BTreeMap<String, Resolved>,
    pictures: &'r BTreeMap<String, Picture>,
    default_caption: &'r str,
    /// The areas shown, for their files.
    used: Vec<String>,
}

impl Writer<'_> {
    fn blocks<'a>(&mut self, node: &'a AstNode<'a>) {
        for child in node.children() {
            self.block(child);
        }
    }

    /// The blocks inside `node` as Typst markup, on their own.
    fn nested<'a>(&mut self, node: &'a AstNode<'a>) -> String {
        let saved = std::mem::take(&mut self.out);
        self.blocks(node);
        std::mem::replace(&mut self.out, saved).trim().to_owned()
    }

    /// The inline content of `node` as a content block, `[…]`. An underline opened with
    /// `<u>` and not closed is closed at its end; a `</u>` with nothing open is text.
    fn inline<'a>(&mut self, node: &'a AstNode<'a>) -> String {
        let mut out = String::new();
        let mut open = 0;
        for child in node.children() {
            self.inline_node(child, &mut out, &mut open);
        }
        out.push_str(&"]".repeat(open));
        format!("[{out}]")
    }

    fn inline_node<'a>(&mut self, node: &'a AstNode<'a>, out: &mut String, open: &mut usize) {
        let value = node.data().value.clone();
        match value {
            NodeValue::Text(t) => {
                out.push('#');
                out.push_str(&string(&t));
            }
            NodeValue::SoftBreak => out.push(' '),
            NodeValue::LineBreak => out.push_str("#linebreak()"),
            NodeValue::Code(c) => out.push_str(&format!("#raw({})", string(&c.literal))),
            NodeValue::Emph(_) => out.push_str(&format!("#emph{}", self.inline(node))),
            NodeValue::Strong(_) => out.push_str(&format!("#strong{}", self.inline(node))),
            NodeValue::Strikethrough(_) => out.push_str(&format!("#strike{}", self.inline(node))),
            NodeValue::Link(link) => {
                let body = self.inline(node);
                if is_safe_link(&link.url) {
                    out.push_str(&format!("#link({}){body}", string(&link.url)));
                } else {
                    out.push_str(&format!("#{{{body}}}"));
                }
            }
            NodeValue::Image(link) => {
                if let Some(image) = self.image(&link.url, 0.25) {
                    out.push_str(&format!("#box({image})"));
                }
            }
            NodeValue::HtmlInline(html) => match html.trim() {
                "<u>" => {
                    out.push_str("#underline[");
                    *open += 1;
                }
                "</u>" if *open > 0 => {
                    out.push(']');
                    *open -= 1;
                }
                other => {
                    out.push('#');
                    out.push_str(&string(other));
                }
            },
            _ => {
                for child in node.children() {
                    self.inline_node(child, out, open);
                }
            }
        }
    }

    /// `image("p1-fig1.jpg", width: …)` for an area's crop, at most `share` of the text's width
    /// (and its height kept within the page); None for anything else (no network, no files).
    fn image(&mut self, url: &str, share: f64) -> Option<String> {
        let id = figure_id_of_target(url)?;
        let (r, picture) = (self.resolved.get(id)?, self.pictures.get(id)?);
        let (w, h) = (f64::from(picture.width.max(1)), f64::from(picture.height.max(1)));
        let natural = w / IMAGE_DPI * 25.4;
        let width = natural.min(TEXT_WIDTH * share).min(IMAGE_HEIGHT * w / h).max(10.0);
        if !self.used.iter().any(|u| u == id) {
            self.used.push(id.to_owned());
        }
        Some(format!("image({}, width: {width:.1}mm)", string(&r.file_name)))
    }

    fn block<'a>(&mut self, node: &'a AstNode<'a>) {
        let value = node.data().value.clone();
        match value {
            NodeValue::Document => self.blocks(node),
            NodeValue::Heading(h) => {
                let body = self.inline(node);
                self.out.push_str(&format!("#heading(level: {}){body}\n\n", h.level.clamp(1, 6)));
            }
            NodeValue::Paragraph => {
                // An image alone in its paragraph is a figure, with its caption unless it's
                // the default one.
                let kids: Vec<_> = node.children().collect();
                if let [only] = kids[..]
                    && let NodeValue::Image(link) = &only.data().value
                {
                    let caption: String = only
                        .descendants()
                        .filter_map(|n| match &n.data().value {
                            NodeValue::Text(t) => Some(t.to_string()),
                            _ => None,
                        })
                        .collect();
                    if let Some(image) = self.image(&link.url, 1.0) {
                        let plain = caption.trim().is_empty()
                            || caption.trim().eq_ignore_ascii_case(self.default_caption.trim())
                            || caption.trim().eq_ignore_ascii_case(DEFAULT_CAPTION);
                        if plain {
                            self.out.push_str(&format!("#figure({image})\n\n"));
                        } else {
                            self.out.push_str(&format!("#figure({image}, caption: [#{}])\n\n", string(caption.trim())));
                        }
                    }
                    return;
                }
                let body = self.inline(node);
                // In a tight list an item's text is just its text.
                let tight = node
                    .parent()
                    .and_then(|item| item.parent())
                    .is_some_and(|list| matches!(&list.data().value, NodeValue::List(l) if l.tight));
                if tight {
                    self.out.push_str(&format!("{}\n\n", &body[1..body.len() - 1]));
                } else {
                    self.out.push_str(&format!("#par{body}\n\n"));
                }
            }
            NodeValue::BlockQuote => {
                let inner = self.nested(node);
                self.out.push_str(&format!("#quote(block: true)[{inner}]\n\n"));
            }
            NodeValue::List(list) => {
                let mut items = Vec::new();
                for item in node.children() {
                    let mark = match &item.data().value {
                        NodeValue::TaskItem(t) => Some(if t.symbol.is_some() { "☒" } else { "☐" }),
                        _ => None,
                    };
                    let body = self.nested(item);
                    items.push(match mark {
                        Some(m) => format!("[#{} {body}]", string(m)),
                        None => format!("[{body}]"),
                    });
                }
                let func = match list.list_type {
                    ListType::Ordered => format!("enum.with(start: {})", list.start),
                    ListType::Bullet => "list".to_owned(),
                };
                self.out.push_str(&format!("#{func}(tight: {}, {})\n\n", list.tight, items.join(", ")));
            }
            NodeValue::CodeBlock(c) => {
                let lang = c.info.split_whitespace().next().filter(|l| l.chars().all(|c| c.is_ascii_alphanumeric()));
                let lang = lang.map(|l| format!(", lang: {}", string(l))).unwrap_or_default();
                self.out
                    .push_str(&format!("#raw(block: true{lang}, {})\n\n", string(c.literal.trim_end_matches('\n'))));
            }
            NodeValue::Table(table) => {
                let align: Vec<&str> = table
                    .alignments
                    .iter()
                    .map(|a| match a {
                        TableAlignment::Center => "center",
                        TableAlignment::Right => "right",
                        _ => "left",
                    })
                    .collect();
                let mut cells = Vec::new();
                for row in node.children() {
                    for cell in row.children() {
                        cells.push(self.inline(cell));
                    }
                }
                let columns = align.len().max(1);
                let align = if align.is_empty() { "left".to_owned() } else { format!("({},)", align.join(", ")) };
                self.out.push_str(&format!(
                    "#table(columns: {columns}, align: {align}, stroke: 0.5pt + luma(160), inset: 5pt, {})\n\n",
                    cells.join(", ")
                ));
            }
            NodeValue::ThematicBreak(_) => self.out.push_str("#line(length: 100%, stroke: 0.5pt + luma(160))\n\n"),
            // Raw HTML is shown as text, as in the preview.
            NodeValue::HtmlBlock(h) => {
                self.out.push_str(&format!("#par[#{}]\n\n", string(h.literal.trim_end())));
            }
            _ => self.blocks(node),
        }
    }
}

/// Link targets safe to follow from the PDF.
fn is_safe_link(url: &str) -> bool {
    let lower = url.trim().to_ascii_lowercase();
    ["http://", "https://", "mailto:"].iter().any(|s| lower.starts_with(s))
}

#[cfg(test)]
mod tests {
    use super::*;
    use scanman_core::document_text::marker_line;

    fn jpeg(w: u32, h: u32) -> Vec<u8> {
        let image = image::DynamicImage::ImageLuma8(image::GrayImage::from_fn(w, h, |x, y| {
            image::Luma([((x + y) % 255) as u8])
        }));
        let mut bytes = std::io::Cursor::new(Vec::new());
        image.write_to(&mut bytes, image::ImageFormat::Jpeg).unwrap();
        bytes.into_inner()
    }

    fn sample() -> (String, BTreeMap<String, Resolved>, BTreeMap<String, Picture>, DocumentMetadata, Words) {
        let text = format!(
            "# Vuosikokous\n\nVuonna 1987 *kokous* pidettiin \"seurantalolla\" #3 [a] $5 <u>tärkeä\n{}\n\n![Seuran lippu](figure:a1)\n\n![Kuva](figure:b2)\n\n![Pois](figure:x9)\n\n- [x] tehty\n- [ ] kesken\n\n| A | B |\n|:-|-:|\n| 1 | 2 |\n\n[linkki](javascript:x) ja [koti](https://example.org)\n\n```\nkoodi \"x\"\n```\n\n<div>raaka</div>",
            marker_line(2)
        );
        let resolved = BTreeMap::from([
            ("a1".to_owned(), Resolved { page: 0, file_name: "p1-fig1.jpg".into() }),
            ("b2".to_owned(), Resolved { page: 1, file_name: "p2-fig1.jpg".into() }),
        ]);
        let pictures = BTreeMap::from([
            ("a1".to_owned(), Picture { jpeg: jpeg(3000, 1500), width: 3000, height: 1500 }),
            ("b2".to_owned(), Picture { jpeg: jpeg(150, 300), width: 150, height: 300 }),
        ]);
        let metadata = DocumentMetadata {
            title: "Kokous \"87\"".into(),
            author: "Aino Esimerkki".into(),
            language: "fi".into(),
            keywords: "kokous, seura".into(),
            description: "Pöytäkirja".into(),
            ..DocumentMetadata::default()
        };
        let words =
            Words { default_caption: "Kuva".into(), date: "Päiväys: maaliskuu 1987".into(), ..Words::default() };
        (text, resolved, pictures, metadata, words)
    }

    #[test]
    fn markdown_to_typst() {
        let (text, resolved, pictures, metadata, words) = sample();
        let (source, files) = typst_source(&text, &resolved, &pictures, &metadata, &words);
        assert!(source.contains("#set document(title: \"Kokous \\\"87\\\"\", author: (\"Aino Esimerkki\",), keywords: (\"kokous\", \"seura\"), description: \"Pöytäkirja\\nPäiväys: maaliskuu 1987\", date: none)"), "{source}");
        assert!(source.contains("lang: \"fi\""), "{source}");
        assert!(source.contains("#heading(level: 1)[#\"Vuosikokous\"]"), "{source}");
        assert!(
            source.contains(
                "#par[#\"Vuonna 1987 \"#emph[#\"kokous\"]#\" pidettiin \\\"seurantalolla\\\" #3 [a] $5 \"#underline["
            ),
            "every character is text: {source}"
        );
        assert!(
            source.contains("#figure(image(\"p1-fig1.jpg\", width: 160.0mm), caption: [#\"Seuran lippu\"])"),
            "{source}"
        );
        assert!(
            source.contains("#figure(image(\"p2-fig1.jpg\", width: 25.4mm))"),
            "the default caption isn't shown, a small image stays small: {source}"
        );
        assert!(!source.contains("Pois") && !source.contains('\u{E000}'), "{source}");
        assert!(source.contains("[#\"☒\" #\"tehty\"]"), "{source}");
        assert!(source.contains("#table(columns: 2, align: (left, right,)"), "{source}");
        assert!(source.contains("#{[#\"linkki\"]}") && source.contains("#link(\"https://example.org\")"), "{source}");
        assert!(source.contains("#raw(block: true, \"koodi \\\"x\\\"\")"), "{source}");
        assert!(source.contains("#par[#\"<div>raaka</div>\"]"), "{source}");
        assert_eq!(files.iter().map(|f| f.0.as_str()).collect::<Vec<_>>(), ["p1-fig1.jpg", "p2-fig1.jpg"]);
    }

    #[test]
    fn everything_the_text_can_have_typesets() {
        let (text, resolved, pictures, metadata, words) = sample();
        let pdf = text_pdf(&text, &resolved, &pictures, &metadata, &words).unwrap();
        assert!(pdf.starts_with(b"%PDF-"));
        if let Ok(out) = std::env::var("SCANMAN_TEXT_PDF") {
            std::fs::write(out, &pdf).unwrap();
        }
        // Unbalanced underline tags don't break it either.
        let pdf = text_pdf("a </u> b <u>c\n\n<u>d", &resolved, &pictures, &metadata, &words).unwrap();
        assert!(pdf.starts_with(b"%PDF-"));
    }

    #[test]
    fn typeset_into_a_pdf_with_its_details() {
        let text = "# Kirje\n\nHyvä Liisa,\n\nkiitos kortista. Åke ja Öljy, Ärrä, 1987. Ещё.\n\n> Lainaus\n\n1. yksi\n2. kaksi";
        let metadata = DocumentMetadata {
            title: "Kirje Liisalle".into(),
            author: "Aino".into(),
            language: "fi".into(),
            ..DocumentMetadata::default()
        };
        let pdf = text_pdf(text, &BTreeMap::new(), &BTreeMap::new(), &metadata, &Words::default()).unwrap();
        assert!(pdf.starts_with(b"%PDF-"));
        let raw = String::from_utf8_lossy(&pdf);
        assert!(raw.contains("Kirje Liisalle") || raw.contains("<dc:title>"), "title in the metadata");
    }
}
