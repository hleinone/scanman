//! The preview: the document text's Markdown as HTML (CommonMark with GitHub's tables, task
//! lists, strikethrough and autolinks, and `<u>` for underline), each block marked with the
//! lines it comes from (`data-sourcepos`, in the text's own line numbers), page markers as
//! `<div class="page-marker" data-page="N">`, and image tags as `<img data-figure="ID">` for
//! the UI to give their pictures (a tag without an area: `<span class="missing-figure">`).
//!
//! Raw HTML in the text is shown as text, not run: the text comes from scans and from Claude,
//! and the preview lives in the application's own window.

use comrak::{Options, markdown_to_html};

/// Starts a page marker line (`scanman_core::document_text::MARKER_PREFIX`).
const MARKER_PREFIX: char = '\u{E000}';

/// `text` as HTML. `has_area(id)` says whether image area `id` is there to show.
pub fn preview_html(text: &str, has_area: impl Fn(&str) -> bool) -> String {
    let (source, lines) = isolate_markers(text);
    let mut options = Options::default();
    options.extension.strikethrough = true;
    options.extension.table = true;
    options.extension.autolink = true;
    options.extension.tasklist = true;
    options.render.escape = true;
    options.render.sourcepos = true;
    let html = markdown_to_html(&source, &options);
    let html = remap_sourcepos(&html, &lines);
    let html = markers(&html);
    let html = figures(&html, &has_area);
    html.replace("&lt;u&gt;", "<u>").replace("&lt;/u&gt;", "</u>")
}

/// The text with a blank line before and after each marker line where there's none, so each
/// is a paragraph of its own; and for each of its lines (0-based), the text's line (1-based).
fn isolate_markers(text: &str) -> (String, Vec<usize>) {
    let original: Vec<&str> = text.split('\n').collect();
    let mut out: Vec<&str> = Vec::with_capacity(original.len());
    let mut lines = Vec::with_capacity(original.len());
    for (i, line) in original.iter().enumerate() {
        let marker = line.starts_with(MARKER_PREFIX);
        if marker && out.last().is_some_and(|l: &&str| !l.trim().is_empty()) {
            out.push("");
            lines.push(i + 1);
        }
        out.push(line);
        lines.push(i + 1);
        if marker && original.get(i + 1).is_some_and(|l| !l.trim().is_empty()) {
            out.push("");
            lines.push(i + 1);
        }
    }
    (out.join("\n"), lines)
}

/// Every `data-sourcepos="L:C-L:C"` with its lines put back to the text's own.
fn remap_sourcepos(html: &str, lines: &[usize]) -> String {
    const ATTRIBUTE: &str = "data-sourcepos=\"";
    let line = |n: &str| -> String {
        n.parse::<usize>()
            .ok()
            .and_then(|n| n.checked_sub(1))
            .and_then(|i| lines.get(i).or(lines.last()))
            .map_or_else(|| n.to_owned(), usize::to_string)
    };
    let mut out = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(at) = rest.find(ATTRIBUTE) {
        let start = at + ATTRIBUTE.len();
        out.push_str(&rest[..start]);
        let Some(end) = rest[start..].find('"') else { break };
        let value = &rest[start..start + end];
        let mapped = value
            .split('-')
            .map(|pos| match pos.split_once(':') {
                Some((l, c)) => format!("{}:{c}", line(l)),
                None => pos.to_owned(),
            })
            .collect::<Vec<_>>()
            .join("-");
        out.push_str(&mapped);
        rest = &rest[start + end..];
    }
    out.push_str(rest);
    out
}

/// `<p data-sourcepos="…">\u{E000}N</p>` → `<div class="page-marker" data-page="N" …></div>`.
fn markers(html: &str) -> String {
    let mut out = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(at) = rest.find("<p data-sourcepos=\"") {
        out.push_str(&rest[..at]);
        let tag = &rest[at..];
        let replaced = (|| {
            let close = tag.find('>')?;
            let attributes = &tag[3..close];
            let body = tag[close + 1..].strip_prefix(MARKER_PREFIX)?;
            let end = body.find("</p>")?;
            let page: usize = body[..end].trim().parse().ok()?;
            let length = close + 1 + MARKER_PREFIX.len_utf8() + end + "</p>".len();
            Some((format!("<div class=\"page-marker\" data-page=\"{page}\" {attributes}></div>"), length))
        })();
        match replaced {
            Some((div, length)) => {
                out.push_str(&div);
                rest = &tag[length..];
            }
            None => {
                out.push_str("<p");
                rest = &tag[2..];
            }
        }
    }
    out.push_str(rest);
    out
}

/// `<img src="figure:ID" alt="…" …/>` → `<img data-figure="ID" alt="…" …/>`, or a
/// `<span class="missing-figure">` with its description when the area isn't there.
fn figures(html: &str, has_area: &impl Fn(&str) -> bool) -> String {
    const SOURCE: &str = "src=\"figure:";
    let mut out = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(at) = rest.find("<img ") {
        out.push_str(&rest[..at]);
        let tag_end = rest[at..].find("/>").map_or(rest.len(), |e| at + e + 2);
        let tag = &rest[at..tag_end];
        rest = &rest[tag_end..];
        let Some(src) = tag.find(SOURCE) else {
            out.push_str(tag);
            continue;
        };
        let id_start = src + SOURCE.len();
        let id_end = tag[id_start..].find('"').map_or(tag.len(), |e| id_start + e);
        let id = &tag[id_start..id_end];
        if has_area(id) {
            out.push_str(&tag[..src]);
            out.push_str(&format!("data-figure=\"{id}\""));
            out.push_str(&tag[id_end + 1..]);
        } else {
            let alt = tag
                .find("alt=\"")
                .map(|a| a + 5)
                .and_then(|a| tag[a..].find('"').map(|e| &tag[a..a + e]))
                .unwrap_or_default();
            out.push_str(&format!("<span class=\"missing-figure\" data-figure=\"{id}\">{alt}</span>"));
        }
    }
    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn markdown_with_markers_figures_and_lines() {
        let text = "# Kirje\n\nHyvä Liisa,\nkiitos.\n\u{E000}2\n\n![Kartta](figure:ab3)\n\n![Kuva](figure:zz9)\n\n<u>Tärkeää</u> <script>x</script>";
        let html = preview_html(text, |id| id == "ab3");
        assert!(html.contains("<h1 data-sourcepos=\"1:1-1:7\">Kirje</h1>"), "{html}");
        assert!(html.contains("<p data-sourcepos=\"3:1-4:7\">Hyvä Liisa,\nkiitos.</p>"), "{html}");
        assert!(html.contains("<div class=\"page-marker\" data-page=\"2\" data-sourcepos=\"5:1-5:"), "{html}");
        assert!(html.contains("data-figure=\"ab3\" alt=\"Kartta\""), "{html}");
        assert!(html.contains("<p data-sourcepos=\"7:1-7:21\">"), "lines after the marker keep their numbers: {html}");
        assert!(html.contains("<span class=\"missing-figure\" data-figure=\"zz9\">Kuva</span>"), "{html}");
        assert!(html.contains("<u>Tärkeää</u> &lt;script&gt;"), "{html}");
        assert!(!html.contains('\u{E000}'));
    }

    #[test]
    fn tables_task_lists_and_strikethrough() {
        let html = preview_html("| A | B |\n|:--|--:|\n| 1 | 2 |\n\n- [x] tehty\n- [ ] ~~ei~~", |_| true);
        assert!(html.contains("align=\"left\">A</th>"), "{html}");
        assert!(html.contains("type=\"checkbox\""), "{html}");
        assert!(html.contains(">ei</del>"), "{html}");
    }
}
