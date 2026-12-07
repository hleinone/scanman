//! Page breaks: between two pages in a row, the paragraph either continues onto the next
//! page or the pages break there. Each page keeps its text as read (lines and end-of-line
//! hyphens as on paper); the exports that make new text (Markdown, the text's PDF, the
//! website) join it into paragraphs across the breaks that continue (`joined_text`), the
//! scans' PDF keeps each page's text as it is.
//!
//! A break is guessed from the two texts until the user sets it (`BreakSetting`).

use serde::Serialize;
use uuid::Uuid;

use crate::document_text::{continuing_marker_line, marker_line};
use crate::error::{Error, Result};
use crate::line_joining::{self, HYPHEN_MARKS, HyphenPreference, SENTENCE_ENDS};
use crate::markdown;
use crate::model::BreakSetting;
use crate::set::DocumentSet;
use crate::text::{is_word_char, trim_newlines, trim_spaces};

/// The break before a page (the second one on).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PageBreak {
    /// The paragraph continues onto the page.
    pub continues: bool,
    /// Set by the user, not guessed.
    pub set: bool,
}

/// Whether a paragraph seems to go on from `previous` page's text onto `next`'s: the last
/// line doesn't end a sentence (or ends in a hyphen), or the next page starts in lowercase.
/// Headings, images, tables and list items never continue; nor do empty pages.
pub fn guess(previous: &str, next: &str) -> bool {
    let last = previous.lines().map(trim_spaces).rfind(|l| !l.is_empty());
    let first = next.lines().map(trim_spaces).find(|l| !l.is_empty());
    let (Some(last), Some(first)) = (last, first) else { return false };
    let block = |l: &str| markdown::is_standalone(l) || markdown::is_table_line(l) || l.starts_with('>');
    if block(last) || block(first) || markdown::is_list_item(first) {
        return false;
    }
    let mut back = last.chars().rev();
    let end = back.next();
    let hyphenated = end.is_some_and(|c| HYPHEN_MARKS.contains(&c)) && back.next().is_some_and(is_word_char);
    let open = hyphenated || !end.is_some_and(|c| SENTENCE_ENDS.contains(&c));
    open || first.chars().next().is_some_and(char::is_lowercase)
}

/// The pages' texts made into one: joined into paragraphs, across the breaks that continue
/// (`continues[i]` is the break before page `i + 2`), with page marker lines left between
/// paragraphs for the exports to drop or use.
pub fn joined<S: AsRef<str>>(texts: &[S], continues: &[bool], preference: &mut dyn HyphenPreference) -> String {
    let mut out = String::new();
    for (i, text) in texts.iter().enumerate() {
        let text = trim_newlines(text.as_ref());
        if i > 0 {
            if continues.get(i - 1).copied().unwrap_or(false) {
                out.push('\n');
                out.push_str(&continuing_marker_line(i + 1));
                out.push('\n');
            } else {
                out.push_str("\n\n");
                out.push_str(&marker_line(i + 1));
                out.push_str("\n\n");
            }
        }
        out.push_str(text);
    }
    line_joining::join_with(&out, preference)
}

impl DocumentSet {
    /// The breaks between the pages, in order: `[i]` is the one before page `i + 2`.
    /// `texts` are the pages' texts in order (with typing not saved yet).
    pub fn page_breaks<S: AsRef<str>>(&self, texts: &[S]) -> Vec<PageBreak> {
        let pages = self.pages();
        (1..pages.len())
            .map(|i| match pages[i].break_before {
                Some(set) if set.after == pages[i - 1].id => PageBreak { continues: set.continues, set: true },
                _ => PageBreak {
                    continues: guess(
                        texts.get(i - 1).map_or("", AsRef::as_ref),
                        texts.get(i).map_or("", AsRef::as_ref),
                    ),
                    set: false,
                },
            })
            .collect()
    }

    /// Sets the break before page `id` (`None`: guessed again). The first page has none.
    pub fn set_break_before(&mut self, id: Uuid, continues: Option<bool>) -> Result<()> {
        let index = self.pages().iter().position(|p| p.id == id).ok_or(Error::NoPage(id))?;
        let Some(after) = index.checked_sub(1).map(|i| self.pages()[i].id) else { return Ok(()) };
        let setting = continues.map(|continues| BreakSetting { continues, after });
        if self.pages()[index].break_before == setting {
            return Ok(());
        }
        self.update_page(id, |p| p.break_before = setting)?;
        self.save()
    }

    /// The document as the exports that make new text have it: the pages' texts (`texts`, in
    /// order) joined into paragraphs across the breaks that continue.
    pub fn joined_text<S: AsRef<str>>(&self, texts: &[S], preference: &mut dyn HyphenPreference) -> String {
        let continues: Vec<bool> = self.page_breaks(texts).iter().map(|b| b.continues).collect();
        joined(texts, &continues, preference)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document_text::marker_line;
    use crate::line_joining::NoPreference;
    use crate::set::Transfer;
    use crate::set::tests::Fixture;

    #[test]
    fn a_paragraph_seems_to_continue_when_the_page_ends_mid_sentence() {
        assert!(guess("Kävimme eilen kau-", "pungilla."));
        assert!(guess("Kävimme eilen", "kaupungilla ja torilla."));
        assert!(guess("Hän sanoi esim.", "että sataa."), "starts in lowercase");
        assert!(!guess("Kävimme kaupungilla.", "Seuraavana päivänä satoi."));
        assert!(!guess("Loppu.\n\n", "\n# Toinen luku"), "a heading");
        assert!(!guess("Lista:", "- yksi"), "a list item");
        assert!(!guess("", "teksti"), "an empty page");
        assert!(!guess("![Kuva](figure:abc234)", "teksti"), "an image");
    }

    #[test]
    fn joining_follows_each_break() {
        let texts = ["Kävimme eilen kirjas-", "tossa. Sitten kotiin.", "Uusi kappale alkaa."];
        let mut no = NoPreference;
        assert_eq!(
            joined(&texts, &[true, false], &mut no),
            format!(
                "Kävimme eilen kirjastossa. Sitten kotiin.\n\n{}\n\n{}\n\nUusi kappale alkaa.",
                marker_line(2),
                marker_line(3)
            )
        );
        // A break kept where the rules would join: the paragraph stops at the page.
        assert_eq!(
            joined(&["Kappale jatkuu", "seuraavalla sivulla."], &[false], &mut no),
            format!("Kappale jatkuu\n\n{}\n\nseuraavalla sivulla.", marker_line(2))
        );
        // A continuing break where the rules would not: one paragraph.
        assert_eq!(
            joined(&["Lyhyt rivi.", "Jatkuu silti."], &[true], &mut no),
            format!("Lyhyt rivi. Jatkuu silti.\n\n{}", marker_line(2))
        );
    }

    #[test]
    fn breaks_are_guessed_until_set_and_set_ones_hold_only_after_the_same_page() {
        let f = Fixture::new();
        let mut set = f.open("Kirjeet");
        let ids: Vec<Uuid> =
            (0..3).map(|i| set.add_page(&f.scan(&format!("s{i}.png")), Transfer::Copy).unwrap()).collect();
        let texts = ["Tämä jatkuu", "seuraavalla sivulla.", "Uusi alku."];
        assert_eq!(
            set.page_breaks(&texts),
            vec![PageBreak { continues: true, set: false }, PageBreak { continues: false, set: false }]
        );
        set.set_break_before(ids[1], Some(false)).unwrap();
        set.set_break_before(ids[0], Some(true)).unwrap(); // the first page has none
        assert_eq!(set.page_breaks(&texts)[0], PageBreak { continues: false, set: true });
        assert_eq!(set.joined_text(&texts, &mut NoPreference).matches("\n\n").count(), 4);
        // Reopened: kept.
        let set = f.open("Kirjeet");
        assert_eq!(set.page_breaks(&texts)[0], PageBreak { continues: false, set: true });
        // Another page before it: guessed again.
        let mut set = set;
        set.move_pages(&[2].into(), 1).unwrap();
        let moved = ["Tämä jatkuu", "Uusi alku.", "seuraavalla sivulla."];
        assert!(set.page_breaks(&moved).iter().all(|b| !b.set));
        set.set_break_before(ids[1], None).unwrap();
        assert_eq!(set.pages()[2].break_before, None);
    }
}
