//! The Markdown the text is written in, line by line: headings, list items, tables and image
//! tags that stand on their own line (`![description](figure:ID)`). Parsing whole documents
//! for export and preview is `scanman-export`'s (comrak); these are the line rules combining
//! and editing need.

use std::collections::BTreeSet;

use crate::text::{is_space, trim_spaces};

/// Image targets that point at an image area on a page, resolved to files only on export.
pub const FIGURE_SCHEME: &str = "figure:";

/// "# Title" → 1 … "###### Title" → 6.
pub fn heading_level(line: &str) -> Option<usize> {
    let trimmed = trim_spaces(line);
    let hashes = trimmed.chars().take_while(|&c| c == '#').count();
    if !(1..=6).contains(&hashes) {
        return None;
    }
    let rest = &trimmed[hashes..];
    (rest.is_empty() || rest.starts_with(' ')).then_some(hashes)
}

/// The heading's text without the hashes.
pub fn heading_text(line: &str) -> &str {
    trim_spaces(trim_spaces(line).trim_start_matches('#'))
}

/// "- item", "* item", "+ item", "• item", "– item", "1. item", "2) item".
pub fn is_list_item(line: &str) -> bool {
    let t = trim_spaces(line);
    let mut chars = t.chars();
    let Some(first) = chars.next() else { return false };
    let after_marker = if matches!(first, '-' | '–' | '•' | '*' | '+') {
        chars.next()
    } else if first.is_ascii_digit() {
        let digits = 1 + t[1..].chars().take_while(|c| c.is_ascii_digit()).count();
        if digits > 3 {
            return false;
        }
        let mut rest = t[digits..].chars();
        if !matches!(rest.next(), Some('.' | ')')) {
            return false;
        }
        rest.next()
    } else {
        return false;
    };
    after_marker.is_some_and(char::is_whitespace)
}

/// An image on its own line: `![description](target)`, as (description, target).
pub fn image_in_line(line: &str) -> Option<(&str, &str)> {
    let t = trim_spaces(line);
    let rest = t.strip_prefix("![")?;
    let close = rest.find(']')?;
    let alt = &rest[..close];
    let target = rest[close + 1..].strip_prefix('(')?.strip_suffix(')')?;
    if target.is_empty() || target.contains(')') || target.chars().any(char::is_whitespace) {
        return None;
    }
    Some((alt, target))
}

pub fn is_image_line(line: &str) -> bool {
    image_in_line(line).is_some()
}

/// The area id of an image target (`figure:ID`), if it is one.
pub fn figure_id_of_target(target: &str) -> Option<&str> {
    target.strip_prefix(FIGURE_SCHEME).filter(|id| !id.is_empty())
}

/// The area id of an image tag line (`![…](figure:ID)`), if it is one.
pub fn figure_id_in_line(line: &str) -> Option<&str> {
    image_in_line(line).and_then(|(_, target)| figure_id_of_target(target))
}

/// The image tag line for an area.
pub fn tag(id: &str, description: &str) -> String {
    let alt = description.replace(']', ")").replace('\n', " ");
    format!("![{alt}]({FIGURE_SCHEME}{id})")
}

/// The area ids of the image tags in `text`.
pub fn tag_ids(text: &str) -> BTreeSet<String> {
    text.split('\n').filter_map(figure_id_in_line).map(str::to_owned).collect()
}

/// Whether `text` has an image tag for area `id`.
pub fn has_tag(id: &str, text: &str) -> bool {
    text.split('\n').any(|l| figure_id_in_line(l) == Some(id))
}

/// `text` without the image tag lines of area `id`.
pub fn removing_tags(id: &str, text: &str) -> String {
    text.split('\n').filter(|l| figure_id_in_line(l) != Some(id)).collect::<Vec<_>>().join("\n")
}

/// A line that stands as a block of its own: a heading or an image. Never joined with the
/// lines around it.
pub fn is_standalone(line: &str) -> bool {
    heading_level(line).is_some() || is_image_line(line)
}

/// A row of a pipe table: "| a | b |".
pub fn is_table_line(line: &str) -> bool {
    let t = trim_spaces(line);
    t.chars().count() >= 2 && t.starts_with('|') && t.ends_with('|')
}

/// A pipe table's separator row: "| --- | :---: |".
pub fn is_table_separator(line: &str) -> bool {
    if !is_table_line(line) {
        return false;
    }
    let cells = table_cells(line);
    !cells.is_empty()
        && cells.iter().all(|c| {
            let inner = c.strip_prefix(':').unwrap_or(c);
            let inner = inner.strip_suffix(':').unwrap_or(inner);
            inner.len() >= 3 && inner.chars().all(|ch| ch == '-')
        })
}

/// A pipe-table row's cells, trimmed, with escaped pipes unescaped.
pub fn table_cells(line: &str) -> Vec<String> {
    let mut t = trim_spaces(line);
    if let Some(rest) = t.strip_prefix('|') {
        t = rest;
    }
    if t.ends_with('|') && !t.ends_with("\\|") {
        t = &t[..t.len() - 1];
    }
    let mut cells = Vec::new();
    let mut current = String::new();
    let mut escaped = false;
    for ch in t.chars() {
        if escaped {
            current.push(ch);
            escaped = false;
        } else if ch == '\\' {
            escaped = true;
        } else if ch == '|' {
            cells.push(current.trim_matches(is_space).to_owned());
            current.clear();
        } else {
            current.push(ch);
        }
    }
    cells.push(current.trim_matches(is_space).to_owned());
    cells
}

/// A one-line summary of Markdown text for lists: no image tags or table rules, table cells
/// as plain words, and no heading hashes or emphasis marks.
pub fn plain_snippet(text: &str) -> String {
    text.split('\n')
        .filter_map(|line| {
            if is_image_line(line) || is_table_separator(line) {
                None
            } else if is_table_line(line) {
                Some(table_cells(line).into_iter().filter(|c| !c.is_empty()).collect::<Vec<_>>().join(" "))
            } else if heading_level(line).is_some() {
                Some(heading_text(line).to_owned())
            } else {
                Some(line.to_owned())
            }
        })
        .map(|l| l.replace('*', "").replace("<u>", "").replace("</u>", ""))
        .filter(|l| !trim_spaces(l).is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

/// A line without its bold and italic marks: runs of `*` next to text. A `*` with spaces on
/// both sides (a list marker, "5 * 3"), between digits or escaped stays.
fn without_emphasis(line: &str) -> String {
    let chars: Vec<char> = line.chars().collect();
    let mut out = String::with_capacity(line.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] != '*' || (i > 0 && chars[i - 1] == '\\') {
            out.push(chars[i]);
            i += 1;
            continue;
        }
        let start = i;
        while i < chars.len() && chars[i] == '*' {
            i += 1;
        }
        let before = start.checked_sub(1).map(|k| chars[k]);
        let after = chars.get(i).copied();
        let spaced = |c: Option<char>| c.is_none_or(char::is_whitespace);
        let digit = |c: Option<char>| c.is_some_and(|c| c.is_ascii_digit());
        if (spaced(before) && spaced(after)) || (digit(before) && digit(after)) {
            out.extend(&chars[start..i]);
        }
    }
    out
}

/// Markdown as plain text, line by line, for sending to Claude: no image tags, page markers
/// or table rules, table cells separated by tabs, and no heading hashes, list-free emphasis
/// marks or underline tags. Paragraphs stay apart.
pub fn plain_text(text: &str) -> String {
    let lines: Vec<String> = text
        .split('\n')
        .filter_map(|line| {
            if is_image_line(line)
                || is_table_separator(line)
                || crate::document_text::page_of_marker_line(line).is_some()
            {
                None
            } else if is_table_line(line) {
                Some(table_cells(line).join("\t"))
            } else if heading_level(line).is_some() {
                Some(heading_text(line).to_owned())
            } else {
                Some(line.to_owned())
            }
        })
        .map(|l| without_emphasis(&l).replace("<u>", "").replace("</u>", ""))
        .collect();
    // Blank runs left by dropped lines become one blank line.
    let mut out: Vec<&str> = Vec::new();
    for line in &lines {
        let blank = trim_spaces(line).is_empty();
        if blank && out.last().is_none_or(|l| trim_spaces(l).is_empty()) {
            continue;
        }
        out.push(if blank { "" } else { line });
    }
    while out.last().is_some_and(|l| l.is_empty()) {
        out.pop();
    }
    out.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plain_text_keeps_lines_and_drops_markup() {
        let md = "# Otsikko\n\n![Kuva](figure:abc234)\n\nTeksti **lihava** ja <u>alleviivattu</u>.\n\n| a | b |\n|---|---|\n| 1 | 2 |\n";
        assert_eq!(plain_text(md), "Otsikko\n\nTeksti lihava ja alleviivattu.\n\na\tb\n1\t2");
        assert_eq!(
            plain_text("Tämä on *kursiivi*, ***molemmat*** ja **lihava**.\n* lista\n5 * 3 ja 2*3 ja \\*tähti"),
            "Tämä on kursiivi, molemmat ja lihava.\n* lista\n5 * 3 ja 2*3 ja \\*tähti"
        );
    }

    #[test]
    fn line_kinds() {
        assert_eq!(heading_level("# Otsikko"), Some(1));
        assert_eq!(heading_level("### Alaotsikko"), Some(3));
        assert_eq!(heading_level("#hashtag"), None);
        assert_eq!(heading_level("Ei otsikko"), None);
        assert_eq!(heading_text("## Kirje  "), "Kirje");
        assert!(is_list_item("- omenat"));
        assert!(is_list_item("+ päärynät"));
        assert!(is_list_item("2) toinen"));
        assert!(is_list_item("• lopuksi"));
        assert!(is_list_item("– ajatusviiva"));
        assert!(!is_list_item("-2 astetta"));
        assert!(!is_list_item("1234. liian pitkä numero"));
        assert_eq!(image_in_line(" ![Valokuva talosta](figure:ab12) ").map(|i| i.0), Some("Valokuva talosta"));
        assert_eq!(figure_id_in_line("![Leima](figure:ab12)"), Some("ab12"));
        assert_eq!(figure_id_in_line("![Kuva](images/p1-fig1.jpg)"), None);
        assert!(image_in_line("Teksti ![kuva](figure:1) keskellä").is_none());
        assert_eq!(tag("x1", "Kartta [vanha]"), "![Kartta [vanha)](figure:x1)");
        assert_eq!(figure_id_in_line(&tag("x1", "a]b")), Some("x1"));
    }

    #[test]
    fn tags_in_text() {
        let text = "Alku\n![A](figure:a1)\nväli\n![B](figure:b2)";
        assert_eq!(tag_ids(text).into_iter().collect::<Vec<_>>(), ["a1", "b2"]);
        assert!(has_tag("b2", text));
        assert_eq!(removing_tags("a1", text), "Alku\nväli\n![B](figure:b2)");
    }

    #[test]
    fn tables() {
        assert!(is_table_line("| a | b |"));
        assert!(is_table_separator("| --- | :---: |"));
        assert!(!is_table_separator("| -- | b |"));
        assert_eq!(table_cells("| a \\| b | c |"), ["a | b", "c"]);
        assert_eq!(
            plain_snippet("# Otsikko\n| a | b |\n| --- | --- |\n![x](figure:1)\n**lihava**"),
            "Otsikko a b lihava"
        );
    }
}
