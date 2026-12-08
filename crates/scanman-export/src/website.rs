//! The web page export: the document text as one standalone `index.html`, its images in the
//! images folder next to it, the details in its `<head>`, and no page markers.

use std::collections::BTreeMap;

use comrak::markdown_to_html;
use scanman_core::document_text::removing_page_markers;
use scanman_core::metadata::DocumentMetadata;
use scanman_core::recognized_text::DEFAULT_CAPTION;

use crate::figures::Resolved;
use crate::plan::IMAGES_FOLDER;

pub fn escape(s: &str) -> String {
    s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;")
}

/// The page. `metadata` (resolved) gives its title, language and details; `default_caption`
/// is the caption image tags have until one is written, not shown under the image.
pub fn html(
    text: &str,
    resolved: &BTreeMap<String, Resolved>,
    metadata: &DocumentMetadata,
    default_caption: &str,
) -> String {
    let body = body(text, resolved, default_caption);
    let lang =
        if metadata.language.is_empty() { String::new() } else { format!(" lang=\"{}\"", escape(&metadata.language)) };
    let details: String = meta_tags(metadata).into_iter().map(|t| t + "\n").collect();
    format!(
        r#"<!DOCTYPE html>
<html{lang}>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="generator" content="Scanman 2">
{details}<title>{title}</title>
<style>
body {{ font-family: Georgia, "Times New Roman", serif; line-height: 1.55; max-width: 40em; margin: 2em auto; padding: 0 1em; color: #222; }}
figure {{ margin: 1.5em 0; text-align: center; }}
figcaption {{ font-size: 0.9em; color: #555; margin-top: 0.4em; }}
img {{ max-width: 100%; height: auto; }}
blockquote {{ margin: 1em 0; padding: 0 1em; border-left: 3px solid #ccc; color: #555; }}
pre {{ background: #f5f5f5; padding: 0.6em 0.8em; overflow-x: auto; }}
code {{ font-family: Menlo, Consolas, monospace; font-size: 0.9em; }}
li:has(> input[type=checkbox]) {{ list-style: none; }}
hr {{ border: none; border-top: 1px solid #ccc; margin: 1.5em 0; }}
table {{ border-collapse: collapse; margin: 1em 0; }}
th, td {{ border: 1px solid #ccc; padding: 0.25em 0.6em; vertical-align: top; }}
th {{ background: #f3f3f3; }}
</style>
</head>
<body>
{body}</body>
</html>
"#,
        title = escape(&metadata.title),
    )
}

/// The `<head>` tags for the details (the title comes separately).
pub fn meta_tags(m: &DocumentMetadata) -> Vec<String> {
    let mut tags = Vec::new();
    let mut meta = |name: &str, value: &str| {
        if !value.is_empty() {
            tags.push(format!("<meta name=\"{name}\" content=\"{}\">", escape(value)));
        }
    };
    meta("author", &m.author);
    meta("description", &m.description);
    meta("keywords", &m.keyword_list().join(", "));
    meta("date", &m.document_date().stored());
    meta("dcterms.source", &m.source);
    tags
}

/// The text as HTML: raw HTML in it shown as text (but `<u>` underlines), dangerous links
/// left out (comrak), image tags pointing at the crops; an image alone in its paragraph is a
/// figure, with its caption under it unless it's the default one.
pub fn body(text: &str, resolved: &BTreeMap<String, Resolved>, default_caption: &str) -> String {
    let html = markdown_to_html(&removing_page_markers(text), &crate::options());
    let html = html.replace("&lt;u&gt;", "<u>").replace("&lt;/u&gt;", "</u>");
    let html = images(&html, resolved);
    figures(&html, default_caption)
}

/// `<img src="figure:ID" …/>` → `<img src="images/p1-fig1.jpg" …>`, or nothing when the area
/// can't be cut out.
fn images(html: &str, resolved: &BTreeMap<String, Resolved>) -> String {
    const SOURCE: &str = "src=\"figure:";
    let mut out = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(at) = rest.find("<img ") {
        out.push_str(&rest[..at]);
        let end = rest[at..].find("/>").map_or(rest.len(), |e| at + e + 2);
        let tag = &rest[at..end];
        rest = &rest[end..];
        let Some(src) = tag.find(SOURCE) else {
            out.push_str(tag);
            continue;
        };
        let id_start = src + SOURCE.len();
        let id_end = tag[id_start..].find('"').map_or(tag.len(), |e| id_start + e);
        if let Some(r) = resolved.get(&tag[id_start..id_end]) {
            out.push_str(&tag[..src]);
            out.push_str(&format!("src=\"{IMAGES_FOLDER}/{}\"", r.file_name));
            out.push_str(&tag[(id_end + 1).min(tag.len())..]);
        }
    }
    out.push_str(rest);
    out
}

/// `<p><img … alt="X" /></p>` → `<figure><img … alt="X" /><figcaption>X</figcaption></figure>`;
/// a paragraph left empty by a dropped image goes.
fn figures(html: &str, default_caption: &str) -> String {
    let mut out = String::with_capacity(html.len());
    for line in html.split_inclusive('\n') {
        let bare = line.trim_end();
        if bare == "<p></p>" {
            continue;
        }
        let img = bare
            .strip_prefix("<p><img ")
            .and_then(|s| s.strip_suffix("</p>"))
            .filter(|s| s.ends_with("/>") && !s.contains("<img "));
        match img {
            Some(rest) => {
                let alt = rest
                    .find("alt=\"")
                    .map(|a| a + 5)
                    .and_then(|a| rest[a..].find('"').map(|e| &rest[a..a + e]))
                    .unwrap_or_default();
                let default = |c: &str| c.trim().eq_ignore_ascii_case(alt.trim());
                let caption = if alt.trim().is_empty() || default(default_caption) || default(DEFAULT_CAPTION) {
                    String::new()
                } else {
                    format!("<figcaption>{alt}</figcaption>")
                };
                out.push_str(&format!("<figure><img {rest}{caption}</figure>\n"));
            }
            None => out.push_str(line),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use scanman_core::document_text::marker_line;

    #[test]
    fn a_page_with_its_details_images_and_no_markers() {
        let text = format!(
            "# Kokous\n\nPöytäkirja <u>tärkeä</u> <script>x</script>\n{}\njatkuu.\n\n![Seuran lippu](figure:a1)\n\n![Image](figure:b2)\n\n![Pois](figure:x9)\n\n[linkki](javascript:alert(1)) ja [koti](https://example.org)\n\n- [x] tehty",
            marker_line(2)
        );
        let resolved = BTreeMap::from([
            ("a1".to_owned(), Resolved { page: 0, file_name: "p1-fig1.jpg".into() }),
            ("b2".to_owned(), Resolved { page: 1, file_name: "p2-fig1.jpg".into() }),
        ]);
        let m = DocumentMetadata {
            title: "Kokous & muuta".into(),
            author: "Seppo Esimerkki".into(),
            language: "fi".into(),
            keywords: "kokous, seura".into(),
            date: "1987-03".into(),
            ..DocumentMetadata::default()
        };
        let page = html(&text, &resolved, &m, "Image");
        assert!(page.contains("<html lang=\"fi\">"), "{page}");
        assert!(page.contains("<title>Kokous &amp; muuta</title>"), "{page}");
        assert!(page.contains("<meta name=\"author\" content=\"Seppo Esimerkki\">"), "{page}");
        assert!(page.contains("<meta name=\"keywords\" content=\"kokous, seura\">"), "{page}");
        assert!(page.contains("<meta name=\"date\" content=\"1987-03\">"), "{page}");
        assert!(page.contains("<p>Pöytäkirja <u>tärkeä</u> &lt;script&gt;x&lt;/script&gt;\njatkuu.</p>"), "{page}");
        assert!(page.contains("<figure><img src=\"images/p1-fig1.jpg\" alt=\"Seuran lippu\" /><figcaption>Seuran lippu</figcaption></figure>"), "{page}");
        assert!(page.contains("<figure><img src=\"images/p2-fig1.jpg\" alt=\"Image\" /></figure>"), "{page}");
        assert!(!page.contains("Pois") && !page.contains("figure:"), "{page}");
        assert!(!page.contains("javascript"), "{page}");
        assert!(page.contains("href=\"https://example.org\""), "{page}");
        assert!(!page.contains('\u{E000}'));
    }
}
