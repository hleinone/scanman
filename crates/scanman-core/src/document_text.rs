//! The document text: the pages' texts in order, each after a page marker line but the
//! first, and the text without them.

use uuid::Uuid;

use crate::text::trim_spaces;

/// Starts a page marker line. A private-use character, so it never appears in real text; the
/// editor shows the line as "— Page 4 —".
pub const MARKER_PREFIX: char = '\u{E000}';

/// The marker line for the start of source page `page` (1-based), e.g. "\u{E000}4".
pub fn marker_line(page: usize) -> String {
    format!("{MARKER_PREFIX}{page}")
}

/// Ends a marker line whose page continues the paragraph of the page before it, for the line
/// joiner (`line_joining`): "\u{E000}4+". Only in the text made for exports, never stored.
pub const CONTINUES_SUFFIX: char = '+';

/// The marker line for page `page` continuing the paragraph before it.
pub fn continuing_marker_line(page: usize) -> String {
    format!("{MARKER_PREFIX}{page}{CONTINUES_SUFFIX}")
}

/// `line` is a continuing marker line.
pub fn is_continuing_marker_line(line: &str) -> bool {
    line.starts_with(MARKER_PREFIX) && line.ends_with(CONTINUES_SUFFIX)
}

/// The page number if `line` is a marker line.
pub fn page_of_marker_line(line: &str) -> Option<usize> {
    let rest = line.strip_prefix(MARKER_PREFIX)?;
    rest.chars().filter(char::is_ascii_digit).collect::<String>().parse().ok()
}

/// The pages' texts one after another, line by line, with a marker line before each page
/// after the first.
pub fn line_by_line<S: AsRef<str>>(pages: &[S]) -> String {
    pages
        .iter()
        .enumerate()
        .map(
            |(i, text)| {
                if i == 0 { text.as_ref().to_owned() } else { format!("{}\n{}", marker_line(i + 1), text.as_ref()) }
            },
        )
        .collect::<Vec<_>>()
        .join("\n")
}

/// `line_by_line`'s text split back into the pages' texts, exactly: marker line N starts
/// page `page_ids[N - 1]`'s text, the text before the first marker is the first page's.
/// A marker of no page in `page_ids` adds its text to the page before it.
pub fn split_pages(text: &str, page_ids: &[Uuid]) -> Vec<(Uuid, String)> {
    let mut result: Vec<(Uuid, Vec<&str>)> = Vec::new();
    if let Some(first) = page_ids.first() {
        result.push((*first, Vec::new()));
    }
    for line in text.split('\n') {
        if let Some(id) = page_of_marker_line(line).and_then(|n| n.checked_sub(1)).and_then(|i| page_ids.get(i)) {
            result.push((*id, Vec::new()));
        } else if let Some((_, lines)) = result.last_mut() {
            lines.push(line);
        }
    }
    result.into_iter().map(|(id, lines)| (id, lines.join("\n"))).collect()
}

/// The text without its page marker lines, as if they had never been there: no blank line is
/// left in their place, and a paragraph cut by one flows on.
pub fn removing_page_markers(text: &str) -> String {
    let lines: Vec<&str> = text.split('\n').collect();
    let mut out: Vec<&str> = Vec::new();
    for (index, line) in lines.iter().enumerate() {
        if page_of_marker_line(line).is_some() {
            continue;
        }
        // A blank line after a marker whose line before it was blank too would double it.
        let blank = trim_spaces(line).is_empty();
        if blank
            && index > 0
            && page_of_marker_line(lines[index - 1]).is_some()
            && out.last().is_none_or(|l| trim_spaces(l).is_empty())
        {
            continue;
        }
        out.push(line);
    }
    out.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_pages_come_back_exactly() {
        let ids: Vec<Uuid> = (0..3).map(|_| Uuid::new_v4()).collect();
        let texts = ["Ensimmäinen\n", "", "Kolmas rivi\n\nja toinen kappale"];
        let back = split_pages(&line_by_line(&texts), &ids);
        assert_eq!(back, ids.iter().zip(texts).map(|(i, t)| (*i, t.to_owned())).collect::<Vec<_>>());
    }

    fn m(n: usize) -> String {
        marker_line(n)
    }

    #[test]
    fn marker_lines() {
        assert_eq!(page_of_marker_line(&m(12)), Some(12));
        assert_eq!(page_of_marker_line("12"), None);
        assert_eq!(page_of_marker_line("— Page 4 —"), None);
        assert_eq!(line_by_line(&["a\nb", "c"]), format!("a\nb\n{}\nc", m(2)));
        assert!(is_continuing_marker_line(&continuing_marker_line(3)));
        assert_eq!(page_of_marker_line(&continuing_marker_line(3)), Some(3));
        assert!(!is_continuing_marker_line(&m(3)));
    }

    #[test]
    fn exports_leave_the_page_markers_out_without_blank_lines() {
        // Between paragraphs, with blank lines around it: one blank line stays.
        assert_eq!(removing_page_markers(&format!("Eka.\n\n{}\n\nToka.", m(2))), "Eka.\n\nToka.");
        // Cutting a paragraph (line by line): it flows on.
        assert_eq!(removing_page_markers(&format!("alku\n{}\njatkuu", m(2))), "alku\njatkuu");
        // At the very start and with a blank line on one side only.
        assert_eq!(removing_page_markers(&format!("{}\nToka.\n{}\n\nKolmas.", m(2), m(3))), "Toka.\n\nKolmas.");
        assert_eq!(removing_page_markers(&format!("Eka.\n\n{}\nToka.", m(2))), "Eka.\n\nToka.");
        assert_eq!(removing_page_markers("Ei merkkejä.\n\nKappale."), "Ei merkkejä.\n\nKappale.");
    }
}
