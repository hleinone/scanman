//! The combined document text: page marker lines and each page's section of the text.

use std::collections::{HashMap, HashSet};
use std::ops::Range;

use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::text::{Utf16Range, is_word_char, trim_newlines, trim_spaces, utf16_len};

/// The set's pages combined into one text (Finishing).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CombinedDocument {
    /// Paragraphs separated by blank lines, with page marker lines (`marker_line`).
    pub text: String,
    /// The pages, in order, when the set was combined: marker line N is page
    /// `page_ids[N - 1]` even after pages are moved.
    pub page_ids: Vec<Uuid>,
}

/// Starts a page marker line. A private-use character, so it never appears in real text; the
/// editor shows the line as "— Page 4 —".
pub const MARKER_PREFIX: char = '\u{E000}';

/// The marker line for the start of source page `page` (1-based), e.g. "\u{E000}4".
pub fn marker_line(page: usize) -> String {
    format!("{MARKER_PREFIX}{page}")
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

/// A section of the document text: the lines after a page marker line (for the first
/// section, before any), up to the next marker line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Section {
    /// The page number on the marker line it follows; `None` for the first section.
    pub marker: Option<usize>,
    /// Its lines, as indices into the text's lines (the marker line not included).
    pub lines: Range<usize>,
}

/// A document text's `lines` split at its page marker lines.
pub fn sections<S: AsRef<str>>(lines: &[S]) -> Vec<Section> {
    let mut sections = vec![Section { marker: None, lines: 0..0 }];
    for (index, line) in lines.iter().enumerate() {
        if let Some(number) = page_of_marker_line(line.as_ref()) {
            sections.push(Section { marker: Some(number), lines: index + 1..index + 1 });
        } else if let Some(last) = sections.last_mut() {
            last.lines.end = index + 1;
        }
    }
    sections
}

/// The lines (indices into `lines`) of page `number`'s section (1-based); for a page whose
/// marker was deleted, of the section before it, which has its text.
pub fn section_lines<S: AsRef<str>>(page: usize, lines: &[S]) -> Range<usize> {
    let all = sections(lines);
    let mut found = all[0].lines.clone();
    for section in &all[1..] {
        match section.marker {
            Some(marker) if marker <= page => found = section.lines.clone(),
            _ => break,
        }
    }
    found
}

/// The document text split at its page marker lines into each page's section, by page id:
/// the text before the first marker is page 1's, the text after marker N is page N's (by
/// `page_ids`, the pages in their order when combined). A page whose marker the user deleted
/// has no section (its text is in the page before it); a marker of a page no longer there
/// adds its text to the page before it.
pub fn page_sections(text: &str, page_ids: &[Uuid]) -> HashMap<Uuid, String> {
    let lines: Vec<&str> = text.split('\n').collect();
    let mut result: HashMap<Uuid, Vec<&str>> = HashMap::new();
    let mut current = page_ids.first().copied();
    for section in sections(&lines) {
        if let Some(id) = section.marker.and_then(|m| m.checked_sub(1)).and_then(|i| page_ids.get(i)) {
            current = Some(*id);
            result.entry(*id).or_default();
        }
        if let Some(current) = current
            && !section.lines.is_empty()
        {
            result.entry(current).or_default().extend_from_slice(&lines[section.lines]);
        }
    }
    result.into_iter().map(|(id, lines)| (id, trim_newlines(&lines.join("\n")).to_owned())).collect()
}

/// A section's page and its lines (after its marker line; the first section has none).
type PageSection = (Option<Uuid>, Vec<String>);

/// A document text split into its pages' sections, to add, remove or reorder whole pages.
#[derive(Clone)]
struct PageSections {
    sections: Vec<PageSection>,
}

impl PageSections {
    fn parse(text: &str, page_ids: &[Uuid]) -> Self {
        let lines: Vec<&str> = text.split('\n').collect();
        let sections = sections(&lines)
            .into_iter()
            .map(|s| {
                let id = match s.marker {
                    Some(m) => m.checked_sub(1).and_then(|i| page_ids.get(i)).copied(),
                    None => page_ids.first().copied(),
                };
                (id, lines[s.lines].iter().map(|l| (*l).to_owned()).collect())
            })
            .collect();
        Self { sections }
    }

    /// The text again, markers numbered by `page_ids` (a marker of no known page stays, as
    /// page 0: it's dropped only with its section).
    fn text(&self, page_ids: &[Uuid]) -> String {
        let mut lines: Vec<String> = Vec::new();
        for (index, (id, section)) in self.sections.iter().enumerate() {
            if index > 0 {
                let number = id.and_then(|id| page_ids.iter().position(|p| *p == id)).map_or(0, |i| i + 1);
                lines.push(marker_line(number));
            }
            lines.extend(section.iter().cloned());
        }
        lines.join("\n")
    }
}

/// The document text with new pages' sections added, each after the section of the page
/// before it in `page_order` (the pages' current order), with a marker; at the start for a
/// page before all the others. `page_ids` are the pages in the document (its markers'
/// numbering), `new_pages` the pages to add with their (joined) text. Returns the text and
/// the document's pages after, with every marker numbered by them.
pub fn adding_pages(
    new_pages: &[(Uuid, String)],
    text: &str,
    page_ids: &[Uuid],
    page_order: &[Uuid],
) -> (String, Vec<Uuid>) {
    let mut parsed = PageSections::parse(text, page_ids);
    let mut ids = page_ids.to_vec();
    for (id, page_text) in new_pages {
        if ids.contains(id) {
            continue;
        }
        let body = trim_newlines(page_text).to_owned();
        let before = page_order.iter().take_while(|p| *p != id).filter(|p| ids.contains(p)).last().copied();
        if let Some(before) = before
            && let Some(index) = ids.iter().position(|p| *p == before)
        {
            ids.insert(index + 1, *id);
            // After the last section of that page, or of the page before it in the document.
            let after = parsed
                .sections
                .iter()
                .rposition(|s| s.0 == Some(before))
                .or_else(|| {
                    parsed
                        .sections
                        .iter()
                        .rposition(|s| s.0.is_some_and(|sid| ids.iter().position(|p| *p == sid).unwrap_or(0) < index))
                })
                .unwrap_or(0);
            // A blank line closes the section before.
            if parsed.sections[after].1.last().is_some_and(|l| !l.is_empty()) {
                parsed.sections[after].1.push(String::new());
            }
            parsed.sections.insert(after + 1, (Some(*id), vec![String::new(), body, String::new()]));
        } else {
            // Before every page: it becomes the first section, the old first one gets a marker.
            ids.insert(0, *id);
            if parsed.sections[0].1.first().is_some_and(|l| !l.is_empty()) {
                parsed.sections[0].1.insert(0, String::new());
            }
            parsed.sections.insert(0, (Some(*id), vec![body, String::new()]));
        }
    }
    (parsed.text(&ids), ids)
}

/// The document text without the sections (and markers) of `removed` pages, and the
/// document's pages after, every marker numbered by them.
pub fn removing_pages(removed: &HashSet<Uuid>, text: &str, page_ids: &[Uuid]) -> (String, Vec<Uuid>) {
    let mut parsed = PageSections::parse(text, page_ids);
    parsed.sections.retain(|s| !s.0.is_some_and(|id| removed.contains(&id)));
    if parsed.sections.is_empty() {
        parsed.sections.push((None, Vec::new()));
    }
    let ids: Vec<Uuid> = page_ids.iter().filter(|id| !removed.contains(id)).copied().collect();
    let result = parsed.text(&ids);
    // The new first section's leading blank lines go.
    (result.trim_start_matches('\n').to_owned(), ids)
}

/// The document text with its pages' sections in `order` (the pages' current order), and the
/// document's pages after, every marker numbered by them. A section whose marker is of no
/// known page, or of a page not in `order` (removed), goes with the section before it, as its
/// text does in `page_sections`; pages in `order` but not in the document (added after
/// combining) are left out. A blank line separates each section from the marker after it.
/// Unchanged when the order is already the document's.
pub fn reordering_pages(text: &str, page_ids: &[Uuid], order: &[Uuid]) -> (String, Vec<Uuid>) {
    let in_document: HashSet<Uuid> = page_ids.iter().copied().collect();
    let wanted: Vec<Uuid> = order.iter().filter(|id| in_document.contains(id)).copied().collect();
    let moving: HashSet<Uuid> = wanted.iter().copied().collect();
    // Each moving page's sections, with the sections after it that aren't of a moving page.
    let parsed = PageSections::parse(text, page_ids);
    let mut groups: HashMap<Uuid, Vec<PageSection>> = HashMap::new();
    let mut leading = Vec::new();
    let mut current: Option<Uuid> = None;
    for section in parsed.sections {
        if let Some(id) = section.0
            && moving.contains(&id)
        {
            current = Some(id);
        }
        match current {
            Some(c) => groups.entry(c).or_default().push(section),
            None => leading.push(section),
        }
    }
    let mut ids: Vec<Uuid> = Vec::new();
    let mut result = PageSections { sections: leading };
    for id in &wanted {
        ids.push(*id);
        for section in groups.remove(id).unwrap_or_default() {
            if let Some(other) = section.0
                && other != *id
                && !ids.contains(&other)
            {
                ids.push(other);
            }
            result.sections.push(section);
        }
    }
    // Removed pages with no section left: after the page before them.
    for (index, id) in page_ids.iter().enumerate() {
        if ids.contains(id) {
            continue;
        }
        let at = page_ids[..index]
            .iter()
            .rfind(|p| ids.contains(p))
            .and_then(|p| ids.iter().position(|i| i == p))
            .map_or(0, |i| i + 1);
        ids.insert(at, *id);
    }
    if ids == page_ids {
        return (text.to_owned(), page_ids.to_vec());
    }
    // Blank lines around every marker.
    for index in 1..result.sections.len() {
        if result.sections[index - 1].1.last().is_some_and(|l| !l.is_empty()) {
            result.sections[index - 1].1.push(String::new());
        }
        if result.sections[index].1.first().is_none_or(|l| !l.is_empty()) {
            result.sections[index].1.insert(0, String::new());
        }
    }
    let joined = result.text(&ids);
    let mut lines: Vec<&str> = joined.split('\n').collect();
    while lines.len() > 1 && lines.first().is_some_and(|l| l.is_empty()) {
        lines.remove(0);
    }
    while lines.len() > 1 && lines.last().is_some_and(|l| l.is_empty()) {
        lines.pop();
    }
    let trailing = if text.ends_with('\n') { "\n" } else { "" };
    (lines.join("\n") + trailing, ids)
}

/// Where the marker line of page `number` starts (UTF-16 offset); 0 for page 1, `None` when
/// the text has no marker for it.
pub fn marker_offset(page: usize, text: &str) -> Option<usize> {
    if page <= 1 {
        return Some(0);
    }
    let mut offset = 0;
    for line in text.split('\n') {
        if page_of_marker_line(line) == Some(page) {
            return Some(offset);
        }
        offset += utf16_len(line) + 1;
    }
    None
}

/// The document text with page `number`'s section (between its marker and the next one)
/// replaced by `replacement`, the markers kept; `None` when the page has no marker.
pub fn replacing_page_section(page: usize, text: &str, replacement: &str) -> Option<String> {
    let mut lines: Vec<String> = text.split('\n').map(str::to_owned).collect();
    let all = sections(&lines);
    let section = if page <= 1 { all.first() } else { all.iter().find(|s| s.marker == Some(page)) }?;
    let Range { start, end } = section.lines.clone();
    let body = trim_newlines(replacement);
    // A blank line keeps it apart from the marker after it, as combining does.
    let mut new: Vec<String> = if body.is_empty() { Vec::new() } else { body.split('\n').map(str::to_owned).collect() };
    if end < lines.len() && !new.is_empty() {
        new.push(String::new());
    }
    if start > 0 && new.first().is_some_and(|l| !l.is_empty()) {
        new.insert(0, String::new());
    }
    lines.splice(start..end, new);
    Some(lines.join("\n"))
}

/// Whether combining put the start of a page's own text (`page_text`) at the end of the
/// section before its marker (`previous_section`): a paragraph continued across the page
/// break. Compared by letters and digits only, so joined lines and hyphenation don't matter.
pub fn paragraph_continues_from_previous(page_text: &str, previous_section: &str) -> bool {
    fn letters(s: &str) -> String {
        s.to_lowercase().chars().filter(|&c| is_word_char(c)).collect()
    }
    let first_line = page_text.split('\n').find(|l| !trim_spaces(l).is_empty()).unwrap_or("");
    let start = letters(first_line);
    if start.chars().count() < 8 {
        return false;
    }
    let last_paragraph = previous_section.split("\n\n").filter(|p| !p.trim().is_empty()).last().unwrap_or("");
    let prefix: String = start.chars().take(24).collect();
    letters(last_paragraph).contains(&prefix)
}

/// The text around page `number`'s marker to check: from the start of the last paragraph
/// before it to the end of the first paragraph after it (UTF-16 range), or `None`.
pub fn boundary_range(page: usize, text: &str) -> Option<Utf16Range> {
    if page <= 1 {
        return None;
    }
    let marker = marker_offset(page, text)?;
    let units: Vec<u16> = text.encode_utf16().collect();
    let nl = u16::from(b'\n');
    // The text before the marker without its trailing line breaks.
    let mut before_end = marker;
    while before_end > 0 && units[before_end - 1] == nl {
        before_end -= 1;
    }
    let start = (1..before_end).rev().find(|&i| units[i] == nl && units[i - 1] == nl).map_or(0, |i| i + 1);
    // Past the marker line and the blank lines after it, then to the end of the paragraph.
    let mut location = units[marker..].iter().position(|&u| u == nl).map_or(units.len(), |i| marker + i + 1);
    while location < units.len() && units[location] == nl {
        location += 1;
    }
    let end = (location..units.len().saturating_sub(1))
        .find(|&i| units[i] == nl && units[i + 1] == nl)
        .unwrap_or(units.len());
    Some(Utf16Range { start, len: end.saturating_sub(start) })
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

    fn m(n: usize) -> String {
        marker_line(n)
    }

    fn ids<const N: usize>() -> [Uuid; N] {
        std::array::from_fn(|_| Uuid::new_v4())
    }

    #[test]
    fn marker_lines() {
        assert_eq!(page_of_marker_line(&m(12)), Some(12));
        assert_eq!(page_of_marker_line("12"), None);
        assert_eq!(page_of_marker_line("— Page 4 —"), None);
        assert_eq!(line_by_line(&["a\nb", "c"]), format!("a\nb\n{}\nc", m(2)));
    }

    #[test]
    fn each_page_gets_its_part() {
        let [a, b, c] = ids();
        let text = format!("# Otsikko\n\nEka sivu.\n\n{}\n\nToka sivu.\n\n{}\n\nKolmas.", m(2), m(3));
        let s = page_sections(&text, &[a, b, c]);
        assert_eq!(s[&a], "# Otsikko\n\nEka sivu.");
        assert_eq!(s[&b], "Toka sivu.");
        assert_eq!(s[&c], "Kolmas.");
    }

    /// Joining puts a paragraph that continues on the next page before that page's marker:
    /// the whole paragraph is the first page's.
    #[test]
    fn a_paragraph_over_the_page_boundary_is_in_one_part() {
        let [a, b] = ids();
        let text =
            format!("Alku ja kappale, joka jatkuu seuraavalla sivulla loppuun asti.\n\n{}\n\nToinen kappale.", m(2));
        let s = page_sections(&text, &[a, b]);
        assert_eq!(s[&a], "Alku ja kappale, joka jatkuu seuraavalla sivulla loppuun asti.");
        assert_eq!(s[&b], "Toinen kappale.");
    }

    #[test]
    fn a_deleted_marker_leaves_the_page_without_a_part() {
        let [a, b, c] = ids();
        let text = format!("Eka.\n\nToka ilman merkkiä.\n\n{}\n\nKolmas.", m(3));
        let s = page_sections(&text, &[a, b, c]);
        assert_eq!(s[&a], "Eka.\n\nToka ilman merkkiä.");
        assert!(!s.contains_key(&b));
        assert_eq!(s[&c], "Kolmas.");
        assert_eq!(section_lines(2, &text.split('\n').collect::<Vec<_>>()), 0..4);
    }

    #[test]
    fn moved_and_removed_pages() {
        let [a, b, c] = ids();
        let text = format!("Eka.\n{}\nToka.\n{}\nKolmas.", m(2), m(3));
        // Combined as a, b, c; page c has since been removed.
        let s = page_sections(&text, &[a, b]);
        assert_eq!(s[&a], "Eka.");
        assert_eq!(s[&b], "Toka.\nKolmas.");
        assert!(!s.contains_key(&c));
    }

    #[test]
    fn marker_offsets() {
        let text = format!("Eka.\n{}\nToka.", m(2));
        assert_eq!(marker_offset(1, &text), Some(0));
        assert_eq!(marker_offset(2, &text), Some(5));
        assert_eq!(marker_offset(3, &text), None);
    }

    #[test]
    fn replacing_one_pages_part_keeps_the_rest() {
        let text = format!("Eka, muokattu.\n\n{}\n\nVanha toka.\n\n{}\n\nKolmas, muokattu.", m(2), m(3));
        assert_eq!(
            replacing_page_section(2, &text, "Uusi toka.\nRivi.").unwrap(),
            format!("Eka, muokattu.\n\n{}\n\nUusi toka.\nRivi.\n\n{}\n\nKolmas, muokattu.", m(2), m(3))
        );
        assert_eq!(
            replacing_page_section(1, &text, "Uusi eka.").unwrap(),
            format!("Uusi eka.\n\n{}\n\nVanha toka.\n\n{}\n\nKolmas, muokattu.", m(2), m(3))
        );
        assert_eq!(
            replacing_page_section(3, &text, "Uusi kolmas.").unwrap(),
            format!("Eka, muokattu.\n\n{}\n\nVanha toka.\n\n{}\n\nUusi kolmas.", m(2), m(3))
        );
        assert_eq!(replacing_page_section(4, &text, "x"), None);
    }

    #[test]
    fn a_paragraph_continuing_across_the_break_is_noticed() {
        let previous = "Ensimmäinen kappale.\n\nAino matkusti vielä Tampereelle ja jatkoi sieltä edelleen Turkuun.";
        assert!(paragraph_continues_from_previous("sieltä edelleen Turkuun.\nToinen rivi.", previous));
        assert!(!paragraph_continues_from_previous("Uusi kappale alkaa tästä.", previous));
        assert!(!paragraph_continues_from_previous("", previous));
    }

    #[test]
    fn the_boundary_to_check_spans_the_paragraphs_around_the_marker() {
        let text = format!("Eka.\n\nViimeinen kappale ennen.\n\n{}\n\nEnsimmäinen jälkeen.\n\nToinen.", m(2));
        let range = boundary_range(2, &text).unwrap();
        let selected = range.slice(&text).unwrap();
        assert!(selected.starts_with("Viimeinen kappale ennen."), "{selected}");
        assert!(selected.ends_with("Ensimmäinen jälkeen."), "{selected}");
        assert_eq!(boundary_range(1, &text), None);
        assert_eq!(boundary_range(5, &text), None);
    }

    #[test]
    fn a_new_page_goes_after_the_page_before_it() {
        let [a, b, c, n] = ids();
        let text = format!("# Eka\n\nEka.\n\n{}\n\nToka, muokattu.\n\n{}\n\nKolmas.", m(2), m(3));
        // Scanned after combining, moved between pages 2 and 3.
        let (text, page_ids) = adding_pages(&[(n, "Uusi sivu.".into())], &text, &[a, b, c], &[a, b, n, c]);
        assert_eq!(page_ids, [a, b, n, c]);
        assert_eq!(
            text,
            format!("# Eka\n\nEka.\n\n{}\n\nToka, muokattu.\n\n{}\n\nUusi sivu.\n\n{}\n\nKolmas.", m(2), m(3), m(4))
        );
        let s = page_sections(&text, &page_ids);
        assert_eq!(s[&n], "Uusi sivu.");
        assert_eq!(s[&b], "Toka, muokattu.");
        assert_eq!(s[&c], "Kolmas.");
    }

    #[test]
    fn a_new_page_at_the_end_and_at_the_start() {
        let [a, b, n] = ids();
        let text = format!("Eka.\n\n{}\n\nToka.", m(2));
        let (end, _) = adding_pages(&[(n, "Loppu.".into())], &text, &[a, b], &[a, b, n]);
        assert_eq!(end, format!("Eka.\n\n{}\n\nToka.\n\n{}\n\nLoppu.\n", m(2), m(3)));
        let (start, start_ids) = adding_pages(&[(n, "Alku.".into())], &text, &[a, b], &[n, a, b]);
        assert_eq!(start_ids, [n, a, b]);
        assert_eq!(start, format!("Alku.\n\n{}\n\nEka.\n\n{}\n\nToka.", m(2), m(3)));
        assert_eq!(page_sections(&start, &start_ids)[&a], "Eka.");
    }

    #[test]
    fn a_removed_pages_section_goes() {
        let [a, b, c] = ids();
        let text = format!("Eka.\n\n{}\n\nToka.\n\n{}\n\nKolmas.", m(2), m(3));
        let (middle, middle_ids) = removing_pages(&HashSet::from([b]), &text, &[a, b, c]);
        assert_eq!(middle_ids, [a, c]);
        assert_eq!(middle, format!("Eka.\n\n{}\n\nKolmas.", m(2)));
        let (first, first_ids) = removing_pages(&HashSet::from([a]), &text, &[a, b, c]);
        assert_eq!(first, format!("Toka.\n\n{}\n\nKolmas.", m(2)));
        assert_eq!(page_sections(&first, &first_ids)[&c], "Kolmas.");
    }

    #[test]
    fn sections_follow_the_new_order_and_markers_are_numbered_anew() {
        let [a, b, c] = ids();
        let text = format!("# Otsikko\n\nEka.\n\n{}\n\nToka.\n\n{}\n\nKolmas.\n", m(2), m(3));
        let (moved, moved_ids) = reordering_pages(&text, &[a, b, c], &[c, a, b]);
        assert_eq!(moved_ids, [c, a, b]);
        assert_eq!(moved, format!("Kolmas.\n\n{}\n\n# Otsikko\n\nEka.\n\n{}\n\nToka.\n", m(2), m(3)));
        let s = page_sections(&moved, &moved_ids);
        assert_eq!(s[&a], "# Otsikko\n\nEka.");
        assert_eq!(s[&c], "Kolmas.");
        // And back again.
        let (back, back_ids) = reordering_pages(&moved, &moved_ids, &[a, b, c]);
        assert_eq!(back, text);
        assert_eq!(back_ids, [a, b, c]);
    }

    #[test]
    fn same_order_changes_nothing() {
        let [a, b] = ids();
        let text = format!("Eka.\n{}\nToka.", m(2));
        assert_eq!(reordering_pages(&text, &[a, b], &[a, b]).0, text);
    }

    /// A page whose marker was deleted has its text in the section before: it moves with it.
    /// A removed page's section stays after the page it followed; pages not in the document
    /// (added after combining) are left out.
    #[test]
    fn deleted_markers_removed_and_new_pages() {
        let [a, b, c, gone, new] = ids();
        let text = format!("Eka ja toka.\n\n{}\n\nPoistettu.\n\n{}\n\nNelonen.", m(3), m(4));
        let (moved, moved_ids) = reordering_pages(&text, &[a, b, gone, c], &[c, new, b, a]);
        assert_eq!(moved_ids, [c, b, a, gone]);
        assert_eq!(moved, format!("Nelonen.\n\n{}\n\nEka ja toka.\n\n{}\n\nPoistettu.", m(3), m(4)));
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
