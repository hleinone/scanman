//! Phase 0, spike 4: the PDF from the document text. The Markdown is parsed with comrak
//! (CommonMark + GFM), turned into Typst markup, and typeset by Typst on A4 with page
//! numbers and the document's details as PDF metadata.
//!
//! Usage: spike-typst <document.md> <images-dir> <fonts-dir> <out.pdf> [<out.typ>]
//! (fonts-dir: every .ttf/.otf in it is given to Typst; the spike asks for DejaVu Serif/Sans)

use std::{env, fs, path::Path};

use comrak::nodes::{ListType, Node, NodeValue, TableAlignment};
use comrak::{Arena, Options, parse_document};
use typst_as_lib::TypstEngine;

/// Escapes text for Typst markup mode: every character with a meaning there gets a backslash.
fn escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        if matches!(
            c,
            '\\' | '#' | '*' | '_' | '`' | '$' | '<' | '>' | '@' | '[' | ']' | '~' | '=' | '-'
                | '+' | '/' | '\'' | '"' | ':'
        ) {
            out.push('\\');
        }
        out.push(c);
    }
    out
}

/// A Typst string literal.
fn string(text: &str) -> String {
    format!("\"{}\"", text.replace('\\', "\\\\").replace('"', "\\\""))
}

struct Writer<'i> {
    out: String,
    images: &'i Path,
}

impl Writer<'_> {
    fn children<'a>(&mut self, node: Node<'a>) {
        for child in node.children() {
            self.node(child);
        }
    }

    /// The inline content of `node` as a Typst content block, `[...]`.
    fn inline<'a>(&mut self, node: Node<'a>) -> String {
        let saved = std::mem::take(&mut self.out);
        self.children(node);
        let inner = std::mem::replace(&mut self.out, saved);
        format!("[{}]", inner.trim())
    }

    fn node<'a>(&mut self, node: Node<'a>) {
        let value = node.data().value.clone();
        match value {
            NodeValue::Document => self.children(node),
            NodeValue::Heading(h) => {
                let body = self.inline(node);
                self.out.push_str(&format!("#heading(level: {}){}\n\n", h.level, body));
            }
            NodeValue::Paragraph => {
                // A paragraph that is only an image is a figure.
                let kids: Vec<_> = node.children().collect();
                if kids.len() == 1 && matches!(kids[0].data().value, NodeValue::Image(_)) {
                    self.node(kids[0]);
                    self.out.push_str("\n\n");
                } else {
                    self.children(node);
                    self.out.push_str("\n\n");
                }
            }
            NodeValue::Text(t) => self.out.push_str(&escape(&t)),
            NodeValue::SoftBreak => self.out.push(' '),
            NodeValue::LineBreak => self.out.push_str(" \\\n"),
            NodeValue::Emph(_) => {
                let b = self.inline(node);
                self.out.push_str(&format!("#emph{b}"));
            }
            NodeValue::Strong(_) => {
                let b = self.inline(node);
                self.out.push_str(&format!("#strong{b}"));
            }
            NodeValue::Strikethrough(_) => {
                let b = self.inline(node);
                self.out.push_str(&format!("#strike{b}"));
            }
            NodeValue::HtmlInline(html) => match html.as_str() {
                "<u>" => self.out.push_str("#underline["),
                "</u>" => self.out.push(']'),
                other => self.out.push_str(&escape(other)), // other HTML is shown as text
            },
            NodeValue::Code(c) => self.out.push_str(&format!("#raw({})", string(&c.literal))),
            NodeValue::CodeBlock(c) => {
                self.out.push_str(&format!("#raw(block: true, {})\n\n", string(&c.literal)))
            }
            NodeValue::Link(l) => {
                let b = self.inline(node);
                self.out.push_str(&format!("#link({}){}", string(&l.url), b));
            }
            NodeValue::Image(l) => {
                let caption = self.inline(node);
                // `figure:ID` refers to an image area cropped from the scan.
                let id = l.url.strip_prefix("figure:").unwrap_or(&l.url);
                let file = format!("{}.png", id.replace("fig", "-fig"));
                if self.images.join(&file).exists() {
                    self.out.push_str(&format!(
                        "#figure(image({}, width: 70%), caption: {})",
                        string(&file),
                        caption
                    ));
                } else {
                    self.out.push_str(&format!("#emph[(kuva puuttuu: {})]", escape(id)));
                }
            }
            NodeValue::BlockQuote => {
                let saved = std::mem::take(&mut self.out);
                self.children(node);
                let inner = std::mem::replace(&mut self.out, saved);
                self.out.push_str(&format!("#quote(block: true)[{}]\n\n", inner.trim()));
            }
            NodeValue::List(list) => {
                let mut items = Vec::new();
                for item in node.children() {
                    let saved = std::mem::take(&mut self.out);
                    let checked = match &item.data().value {
                        NodeValue::TaskItem(t) => Some(t.symbol.is_some()),
                        _ => None,
                    };
                    self.children(item);
                    let body = std::mem::replace(&mut self.out, saved);
                    let body = body.trim().to_string();
                    items.push(match checked {
                        Some(true) => format!("[☒ {body}]"),
                        Some(false) => format!("[☐ {body}]"),
                        None => format!("[{body}]"),
                    });
                }
                let func = match list.list_type {
                    ListType::Ordered => format!("enum.with(start: {})", list.start),
                    ListType::Bullet => "list".to_string(),
                };
                let tight = if list.tight { "true" } else { "false" };
                self.out.push_str(&format!(
                    "#{func}(tight: {tight}, {})\n\n",
                    items.join(", ")
                ));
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
                        let b = self.inline(cell);
                        cells.push(b);
                    }
                }
                self.out.push_str(&format!(
                    "#table(columns: {}, align: ({}), stroke: 0.5pt + luma(160), {})\n\n",
                    align.len(),
                    align.join(", "),
                    cells.join(", ")
                ));
            }
            NodeValue::ThematicBreak(_) => {
                self.out.push_str("#line(length: 100%, stroke: 0.5pt + luma(160))\n\n")
            }
            NodeValue::HtmlBlock(h) => {
                self.out.push_str(&format!("{}\n\n", escape(&h.literal)))
            }
            _ => self.children(node),
        }
    }
}

const PREAMBLE: &str = r#"#set document(title: TITLE, author: AUTHOR, keywords: KEYWORDS, date: datetime(year: 1987, month: 3, day: 14))
#set page(paper: "a4", margin: (x: 25mm, y: 25mm), numbering: "1")
#set text(font: "DejaVu Serif", size: 11pt, lang: "fi")
#set par(justify: true)
#show heading: set text(font: "DejaVu Sans")
#show table.cell.where(y: 0): set text(weight: "bold")
"#;

fn main() {
    let args: Vec<String> = env::args().collect();
    let (md, images, fonts_dir, out) = match &args[..] {
        [_, md, images, fonts, out, ..] => (md, Path::new(images), Path::new(fonts), out),
        _ => {
            eprintln!("usage: spike-typst <document.md> <images-dir> <fonts-dir> <out.pdf> [<out.typ>]");
            std::process::exit(2);
        }
    };
    let markdown = fs::read_to_string(md).unwrap();

    let mut options = Options::default();
    options.extension.strikethrough = true;
    options.extension.table = true;
    options.extension.autolink = true;
    options.extension.tasklist = true;
    let arena = Arena::new();
    let root = parse_document(&arena, &markdown, &options);

    let mut writer = Writer { out: String::new(), images };
    writer.node(root);
    let preamble = PREAMBLE
        .replace("TITLE", &string("Kalastusseuran vuosikokous"))
        .replace("AUTHOR", "(\"Esimerkki\",)")
        .replace("KEYWORDS", "(\"kokous\", \"kalastus\")");
    let source = format!("{preamble}\n{}", writer.out);
    if let Some(typ) = args.get(5) {
        fs::write(typ, &source).unwrap();
    }

    // Fonts and the images the document refers to, given to Typst directly (no file system).
    let fonts: Vec<Vec<u8>> = fs::read_dir(fonts_dir)
        .unwrap()
        .filter_map(|e| e.ok())
        .filter(|e| e.path().extension().is_some_and(|x| x == "ttf" || x == "otf"))
        .filter_map(|e| fs::read(e.path()).ok())
        .collect();
    let image_files: Vec<(String, Vec<u8>)> = fs::read_dir(images)
        .unwrap()
        .filter_map(|e| e.ok())
        .filter(|e| e.path().extension().is_some_and(|x| x == "png"))
        .map(|e| (e.file_name().to_string_lossy().into_owned(), fs::read(e.path()).unwrap()))
        .collect();
    let leaked_fonts: Vec<&'static [u8]> = fonts.into_iter().map(|f| &*f.leak()).collect();
    let leaked_images: Vec<(&'static str, &'static [u8])> = image_files
        .into_iter()
        .map(|(n, d)| (&*n.leak(), &*d.leak()))
        .collect();
    let source: &'static str = source.leak();

    let engine = TypstEngine::builder()
        .main_file(source)
        .fonts(leaked_fonts)
        .with_static_file_resolver(leaked_images)
        .build();
    let compiled = engine.compile();
    for w in &compiled.warnings {
        eprintln!("warning: {}", w.message);
    }
    let doc = compiled.output.unwrap_or_else(|e| panic!("typst failed: {e:?}"));
    let pdf = typst_pdf::pdf(&doc, &Default::default()).unwrap_or_else(|e| panic!("pdf failed: {e:?}"));
    fs::write(out, pdf).unwrap();
    println!("wrote {out}");
}
