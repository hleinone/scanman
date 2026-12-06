//! The Markdown export: the document text as written, with YAML front matter from the
//! details, image tags pointing at the crops in the images folder, and no page markers.

use std::collections::BTreeMap;

use scanman_core::document_text::removing_page_markers;
use scanman_core::markdown::{FIGURE_SCHEME, figure_id_in_line};

use crate::figures::Resolved;
use crate::plan::IMAGES_FOLDER;

/// The Markdown file's text. An image tag line whose area can't be cut out is left out; code
/// blocks are kept as they are. `front_matter` (YAML, or empty) goes first.
pub fn markdown(text: &str, resolved: &BTreeMap<String, Resolved>, front_matter: &str) -> String {
    let mut out: Vec<String> = Vec::new();
    let mut fence: Option<String> = None;
    for line in removing_page_markers(text).split('\n') {
        let trimmed = line.trim();
        if let Some(open) = &fence {
            out.push(line.to_owned());
            let first = open.chars().next().unwrap_or('`');
            if trimmed.starts_with(open.as_str()) && trimmed.trim_start_matches(first).trim().is_empty() {
                fence = None;
            }
            continue;
        }
        if trimmed.starts_with("```") || trimmed.starts_with("~~~") {
            let first = trimmed.chars().next().unwrap_or('`');
            fence = Some(trimmed.chars().take_while(|&c| c == first).collect());
            out.push(line.to_owned());
            continue;
        }
        if figure_id_in_line(line).is_some_and(|id| !resolved.contains_key(id)) {
            continue;
        }
        out.push(pointing_at_files(line, resolved));
    }
    let mut text = out.join("\n");
    while text.contains("\n\n\n") {
        text = text.replace("\n\n\n", "\n\n");
    }
    format!("{front_matter}{}\n", text.trim_matches('\n'))
}

/// `](figure:ID)` → `](images/p1-fig1.jpg)` for each resolved area.
fn pointing_at_files(line: &str, resolved: &BTreeMap<String, Resolved>) -> String {
    let opening = format!("]({FIGURE_SCHEME}");
    let mut out = String::with_capacity(line.len());
    let mut rest = line;
    while let Some(at) = rest.find(&opening) {
        let start = at + opening.len();
        let end = rest[start..].find(')').map_or(rest.len(), |e| start + e);
        let id = &rest[start..end];
        out.push_str(&rest[..at]);
        match resolved.get(id) {
            Some(r) if end < rest.len() => out.push_str(&format!("]({IMAGES_FOLDER}/{})", r.file_name)),
            _ => out.push_str(&rest[at..(end + 1).min(rest.len())]),
        }
        rest = &rest[(end + 1).min(rest.len())..];
    }
    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use scanman_core::document_text::marker_line;

    #[test]
    fn markers_out_images_to_files_front_matter_first() {
        let text = format!(
            "# Kirje\n\nHyvä Liisa,\n{}\nkiitos kortista.\n\n![Kortti](figure:k1)\n\n![Pois](figure:x9)\n\n```\n![koodissa](figure:x9)\n\n\n```\n\n\n\nTerveisin",
            marker_line(2)
        );
        let resolved = BTreeMap::from([("k1".to_owned(), Resolved { page: 1, file_name: "p2-fig1.jpg".into() })]);
        let md = markdown(&text, &resolved, "---\ntitle: \"Kirje\"\n---\n\n");
        assert_eq!(
            md,
            "---\ntitle: \"Kirje\"\n---\n\n# Kirje\n\nHyvä Liisa,\nkiitos kortista.\n\n![Kortti](images/p2-fig1.jpg)\n\n```\n![koodissa](figure:x9)\n\n```\n\nTerveisin\n"
        );
    }
}
