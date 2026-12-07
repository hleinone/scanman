//! "Join lines": turns text with the paper's line breaks into paragraphs. Lines within a
//! paragraph are joined with a space, end-of-line hyphenation is removed (unless the word is
//! really written with a hyphen), and paragraph breaks (blank lines, short last lines, list
//! items) are kept. Markdown headings, image lines, tables, quotes and code stay blocks of
//! their own. Page marker lines are looked through, so words and paragraphs that continue on
//! the next page are joined too; the marker then moves to the end of that paragraph. A
//! continuing marker (`continuing_marker_line`) joins its two pages' paragraph whatever the
//! rules would say, and a blank line around a marker keeps a paragraph break there.

use std::collections::HashMap;

use crate::document_text::{is_continuing_marker_line, marker_line, page_of_marker_line};
use crate::markdown;
use crate::text::{char_len, is_word_char, median, trim_spaces};

/// Says whether a word broken over two lines is really written with a hyphen, given
/// (hyphenated, joined), e.g. ("linja-auto", "linjaauto"). `None` if unknown: the hyphen is
/// then removed. Backed by Voikko or Hunspell in `scanman-text`.
pub trait HyphenPreference {
    fn prefers_hyphen(&mut self, hyphenated: &str, joined: &str) -> Option<bool>;
}

impl<F: FnMut(&str, &str) -> Option<bool>> HyphenPreference for F {
    fn prefers_hyphen(&mut self, hyphenated: &str, joined: &str) -> Option<bool> {
        self(hyphenated, joined)
    }
}

/// No spell checker: every ambiguous hyphen is removed.
pub struct NoPreference;

impl HyphenPreference for NoPreference {
    fn prefers_hyphen(&mut self, _: &str, _: &str) -> Option<bool> {
        None
    }
}

/// The text joined, without a spell checker.
pub fn join(text: &str) -> String {
    join_with(text, &mut NoPreference)
}

/// The text joined, asking `preference` about hyphens that could be either.
pub fn join_with(text: &str, preference: &mut dyn HyphenPreference) -> String {
    plan(text, preference).result()
}

pub(crate) const HYPHEN_MARKS: [char; 3] = ['-', '¬', '\u{00AD}'];
pub(crate) const SENTENCE_ENDS: [char; 10] = ['.', '!', '?', ':', '…', '"', '”', '»', '’', '\''];

/// How two neighbouring lines are put together.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Joint {
    ParagraphBreak,
    /// Kept as its own line, e.g. list items.
    LineBreak,
    Space,
    /// "EU-" + "maat" → "EU-maat".
    KeepHyphen,
    /// "kirjas-" + "tossa" → "kirjastossa".
    RemoveHyphen,
}

struct Plan {
    /// Non-blank, non-marker lines, trimmed (code as it is; list items and quotes keep their
    /// indentation).
    lines: Vec<String>,
    /// Page markers that came right before line i.
    markers_before: HashMap<usize, Vec<usize>>,
    /// Markers after the last line (e.g. empty last pages).
    trailing_markers: Vec<usize>,
    /// `joints[i]` is between `lines[i]` and `lines[i + 1]`.
    joints: Vec<Joint>,
}

/// The lines (indices) a continuing page marker came right before: their paragraph goes on
/// from the line before.
type Continuing = std::collections::HashSet<usize>;

impl Plan {
    /// The joined text. Paragraphs are separated by blank lines; page markers stand on their
    /// own between paragraphs.
    fn result(&self) -> String {
        let mut out = String::new();
        fn emit(out: &mut String, markers: &[usize]) {
            for &page in markers {
                if !out.is_empty() {
                    out.push_str("\n\n");
                }
                out.push_str(&marker_line(page));
            }
        }
        emit(&mut out, self.markers_before.get(&0).map_or(&[], Vec::as_slice));
        let Some(first) = self.lines.first() else {
            emit(&mut out, &self.trailing_markers);
            return out;
        };
        if !out.is_empty() {
            out.push_str("\n\n");
        }
        out.push_str(first);
        // Markers met inside a paragraph wait for its end.
        let mut deferred: Vec<usize> = Vec::new();
        for (i, joint) in self.joints.iter().enumerate() {
            let next = &self.lines[i + 1];
            let markers = self.markers_before.get(&(i + 1)).map_or(&[][..], Vec::as_slice);
            match joint {
                Joint::ParagraphBreak | Joint::LineBreak => {
                    let mut pending = std::mem::take(&mut deferred);
                    pending.extend_from_slice(markers);
                    emit(&mut out, &pending);
                    out.push_str(if *joint == Joint::ParagraphBreak || !pending.is_empty() { "\n\n" } else { "\n" });
                    out.push_str(next);
                }
                Joint::Space => {
                    deferred.extend_from_slice(markers);
                    out.push(' ');
                    out.push_str(next);
                }
                Joint::KeepHyphen => {
                    deferred.extend_from_slice(markers);
                    if out.ends_with(['¬', '\u{00AD}']) {
                        out.pop();
                        out.push('-');
                    }
                    out.push_str(next);
                }
                Joint::RemoveHyphen => {
                    deferred.extend_from_slice(markers);
                    out.pop();
                    out.push_str(next);
                }
            }
        }
        deferred.extend_from_slice(&self.trailing_markers);
        emit(&mut out, &deferred);
        out
    }
}

/// Works out how to join the lines.
fn plan(text: &str, preference: &mut dyn HyphenPreference) -> Plan {
    let mut lines: Vec<String> = Vec::new();
    let mut break_before: Vec<bool> = Vec::new();
    let mut markers_before: HashMap<usize, Vec<usize>> = HashMap::new();
    let mut pending_markers: Vec<usize> = Vec::new();
    let mut continuing = Continuing::new();
    let mut pending_continuing = false;
    let mut pending_break = false;
    // Lines of code (fenced or indented) are kept exactly, blank ones included.
    let mut code: Vec<bool> = Vec::new();
    let mut fence: Option<char> = None;
    let mut previous_blank = true;
    for raw in text.split('\n') {
        if let Some(marker) = page_of_marker_line(raw) {
            pending_markers.push(marker);
            pending_continuing = is_continuing_marker_line(raw);
            continue;
        }
        let mut line = trim_spaces(raw).to_owned();
        let fence_line = line.starts_with("```") || line.starts_with("~~~");
        let indented_code = fence.is_none()
            && (raw.starts_with("    ") || raw.starts_with('\t'))
            && !line.is_empty()
            && !markdown::is_list_item(&line)
            && (previous_blank || code.last() == Some(&true));
        if fence.is_some() || fence_line || indented_code {
            if let Some(open) = fence {
                if fence_line && line.starts_with(open) {
                    fence = None;
                }
            } else if fence_line {
                fence = line.chars().next();
            }
            if !pending_markers.is_empty() {
                markers_before.insert(lines.len(), std::mem::take(&mut pending_markers));
            }
            lines.push(raw.trim_end().to_owned());
            break_before.push(pending_break);
            code.push(true);
            pending_break = false;
            previous_blank = false;
            continue;
        }
        previous_blank = line.is_empty();
        // List items and quotes keep their indentation (nesting).
        if markdown::is_list_item(&line) || line.starts_with('>') {
            let indent: String = raw.chars().take_while(|&c| c == ' ' || c == '\t').collect();
            line = indent + &line;
        }
        if line.is_empty() {
            // Runs of blank lines are one paragraph break.
            pending_break = !lines.is_empty();
        } else {
            if !pending_markers.is_empty() {
                markers_before.insert(lines.len(), std::mem::take(&mut pending_markers));
            }
            if std::mem::take(&mut pending_continuing) && !pending_break {
                continuing.insert(lines.len());
            }
            lines.push(line);
            break_before.push(pending_break);
            code.push(false);
            pending_break = false;
        }
    }
    let mut plan = Plan { lines, markers_before, trailing_markers: pending_markers, joints: Vec::new() };
    if plan.lines.len() <= 1 {
        return plan;
    }

    let lengths = plan
        .lines
        .iter()
        .filter(|l| !markdown::is_list_item(l) && !markdown::is_standalone(l) && !markdown::is_table_line(l))
        .map(|l| char_len(l));
    let median = median(lengths).unwrap_or(0);

    for i in 0..plan.lines.len() - 1 {
        let (line, next) = (&plan.lines[i], &plan.lines[i + 1]);
        let (quote, next_quote) = (is_quote(line), is_quote(next));
        let joint = if code[i] || code[i + 1] {
            // Code stays line by line; blocks of it are set apart from the text.
            if code[i] && code[i + 1] && !break_before[i + 1] { Joint::LineBreak } else { Joint::ParagraphBreak }
        } else if quote || next_quote {
            // A quote's lines stay its own; it's never joined into a paragraph.
            if quote && next_quote && !break_before[i + 1] { Joint::LineBreak } else { Joint::ParagraphBreak }
        } else if is_setext_underline(next) && !break_before[i + 1] {
            // "Title" over "=====" is a heading: kept together.
            Joint::LineBreak
        } else if is_setext_underline(line) || is_rule(line) || is_rule(next) {
            Joint::ParagraphBreak
        } else if markdown::is_table_line(line) && markdown::is_table_line(next) && !break_before[i + 1] {
            // A table's rows stay as they are.
            Joint::LineBreak
        } else if break_before[i + 1]
            || markdown::is_standalone(line)
            || markdown::is_standalone(next)
            || markdown::is_table_line(line)
            || markdown::is_table_line(next)
        {
            Joint::ParagraphBreak
        } else if continuing.contains(&(i + 1)) && !markdown::is_list_item(next) {
            // The paragraph was said to go on to this page.
            hyphen_joint(line, next, preference).unwrap_or(Joint::Space)
        } else if markdown::is_list_item(next) {
            if markdown::is_list_item(line) { Joint::LineBreak } else { Joint::ParagraphBreak }
        } else if ends_paragraph(line, next, median) {
            Joint::ParagraphBreak
        } else {
            hyphen_joint(line, next, preference).unwrap_or(Joint::Space)
        };
        plan.joints.push(joint);
    }
    plan
}

/// "> quoted".
fn is_quote(line: &str) -> bool {
    trim_spaces(line).starts_with('>')
}

/// "=====" or "-----" under a line: a setext heading's underline.
fn is_setext_underline(line: &str) -> bool {
    let t = trim_spaces(line);
    t.chars().count() >= 3 && (t.chars().all(|c| c == '=') || t.chars().all(|c| c == '-'))
}

/// "***", "___", "- - -": a horizontal rule.
fn is_rule(line: &str) -> bool {
    let t: Vec<char> = line.chars().filter(|c| !c.is_whitespace()).collect();
    t.len() >= 3 && ['*', '_', '-'].iter().any(|&r| t.iter().all(|&c| c == r))
}

/// A short line ending a sentence, followed by a line that starts like a new paragraph.
fn ends_paragraph(line: &str, next: &str, median: usize) -> bool {
    if !line.chars().next_back().is_some_and(|c| SENTENCE_ENDS.contains(&c)) {
        return false;
    }
    if median == 0 || char_len(line) as f64 >= median as f64 * 0.6 {
        return false;
    }
    next.chars().next().is_some_and(|c| c.is_uppercase() || c.is_numeric() || "-–—•*".contains(c))
}

/// Joint for a line ending in a hyphen right after a letter, or `None` if it doesn't. The
/// hyphen is removed unless it's a real one or the preference says the word has it.
fn hyphen_joint(line: &str, next: &str, preference: &mut dyn HyphenPreference) -> Option<Joint> {
    let mut back = line.chars().rev();
    let mark = back.next()?;
    if !HYPHEN_MARKS.contains(&mark) {
        return None;
    }
    if !back.next().is_some_and(is_word_char) {
        return None;
    }
    let first = next.chars().next()?;
    let head_rev: Vec<char> = line.chars().rev().skip(1).take_while(|&c| is_word_char(c)).collect();
    let head: String = head_rev.into_iter().rev().collect();
    let tail: String = next.chars().take_while(|&c| is_word_char(c) || c == '-').collect();
    // "Etelä-" + "Suomi", "EU-" + "maat", "2-" + "3": a real hyphen.
    if !first.is_lowercase() || head.chars().all(|c| c.is_uppercase() || c.is_numeric()) {
        return Some(Joint::KeepHyphen);
    }
    let prefers = preference.prefers_hyphen(&format!("{head}-{tail}"), &format!("{head}{tail}"));
    Some(if prefers == Some(true) { Joint::KeepHyphen } else { Joint::RemoveHyphen })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document_text::line_by_line;

    fn m(n: usize) -> String {
        marker_line(n)
    }

    #[test]
    fn joins_lines_and_keeps_blank_line_paragraphs() {
        let text = "Hyvä Matti,\n\nkiitos pitkästä kirjeestäsi, joka\ntuli perille eilen. Täällä on ollut\nkylmää koko viikon.\n\nTerveisin\nLiisa";
        assert_eq!(
            join(text),
            "Hyvä Matti,\n\nkiitos pitkästä kirjeestäsi, joka tuli perille eilen. Täällä on ollut kylmää koko viikon.\n\nTerveisin Liisa"
        );
    }

    #[test]
    fn removes_hyphenation_before_lowercase() {
        assert_eq!(
            join("Me kävimme kirjas-\ntossa ja jäätelö-\nkioskilla."),
            "Me kävimme kirjastossa ja jäätelökioskilla."
        );
        // ¬ and soft hyphen work the same way.
        assert_eq!(join("kirjas¬\ntossa"), "kirjastossa");
        assert_eq!(join("kirjas\u{00AD}\ntossa"), "kirjastossa");
    }

    #[test]
    fn keeps_real_hyphens() {
        // Next line starts uppercase.
        assert_eq!(join("matka Etelä-\nSuomeen"), "matka Etelä-Suomeen");
        // Abbreviation before the hyphen.
        assert_eq!(join("kaikki EU-\nmaat"), "kaikki EU-maat");
        assert_eq!(join("kaikki EU¬\nmaat"), "kaikki EU-maat");
        // A dash after a space is punctuation, not hyphenation.
        assert_eq!(join("sana -\ntoinen"), "sana - toinen");
    }

    #[test]
    fn the_spelling_preference_decides_ambiguous_hyphens() {
        let mut asked: Vec<(String, String)> = Vec::new();
        let mut spelling = |h: &str, j: &str| {
            asked.push((h.to_owned(), j.to_owned()));
            match h {
                "linja-auto" => Some(true),
                "kirjoit-imme" => Some(false),
                _ => None,
            }
        };
        // The checker knows "linja-auto" but not "linja-autolla": unknown words lose the hyphen.
        assert_eq!(
            join_with("Menimme linja-\nautolla ja kirjoit-\nimme.", &mut spelling),
            "Menimme linjaautolla ja kirjoitimme."
        );
        assert_eq!(join_with("Menimme linja-\nauto", &mut spelling), "Menimme linja-auto");
        // A real hyphen (capital or abbreviation) isn't asked about.
        assert_eq!(join_with("kaikki EU-\nmaat", &mut spelling), "kaikki EU-maat");
        let asked: Vec<(&str, &str)> = asked.iter().map(|(a, b)| (a.as_str(), b.as_str())).collect();
        assert_eq!(
            asked,
            [("linja-autolla", "linjaautolla"), ("kirjoit-imme", "kirjoitimme"), ("linja-auto", "linjaauto")]
        );
    }

    #[test]
    fn short_sentence_end_starts_paragraph() {
        let text = "Tämä on ensimmäinen kappale, joka jatkuu\nusealle riville ja päättyy tähän.\nLyhyt.\nUusi kappale alkaa isolla kirjaimella ja\njatkuu tässä.";
        assert_eq!(
            join(text),
            "Tämä on ensimmäinen kappale, joka jatkuu usealle riville ja päättyy tähän. Lyhyt.\n\nUusi kappale alkaa isolla kirjaimella ja jatkuu tässä."
        );
    }

    #[test]
    fn full_length_sentence_end_does_not_break() {
        assert_eq!(
            join("Ensimmäinen lause päättyy tähän pisteeseen.\nToinen lause jatkuu samassa kappaleessa."),
            "Ensimmäinen lause päättyy tähän pisteeseen. Toinen lause jatkuu samassa kappaleessa."
        );
    }

    #[test]
    fn list_items_stay_on_their_own_lines() {
        let text = "Ostoslista:\n- maitoa\n- leipää\n1. ensin\n2) sitten\n• lopuksi\nja tämä jatkuu";
        assert_eq!(join(text), "Ostoslista:\n\n- maitoa\n- leipää\n1. ensin\n2) sitten\n• lopuksi ja tämä jatkuu");
    }

    #[test]
    fn keeps_gaps_and_trims_spaces() {
        assert_eq!(join("  kiitos [?]  \n   kirjeestä  "), "kiitos [?] kirjeestä");
        assert_eq!(join(""), "");
        assert_eq!(join("yksi rivi"), "yksi rivi");
        assert_eq!(join("\n\nyksi\n\n\n\nkaksi\n"), "yksi\n\nkaksi");
    }

    #[test]
    fn joining_twice_changes_nothing() {
        let once = join("Rivi yksi jatkuu\ntoiselle riville.\n\nUusi kappa-\nle tässä.");
        assert_eq!(join(&once), once);
    }

    #[test]
    fn headings_lists_and_images_stay_apart() {
        let text = "# Eilan kesä\nEila Koskisen pitkä ja vaihe-\nrikas kalastajaura sai jatkoa\nkeväällä.\n![Valokuva Eilasta](figure:1)\nHän pyöräili Lahteen\nja sieltä Hollolaan.\n- ensimmäinen kohta\n- toinen kohta";
        assert_eq!(
            join(text),
            "# Eilan kesä\n\nEila Koskisen pitkä ja vaiherikas kalastajaura sai jatkoa keväällä.\n\n![Valokuva Eilasta](figure:1)\n\nHän pyöräili Lahteen ja sieltä Hollolaan.\n\n- ensimmäinen kohta\n- toinen kohta"
        );
    }

    #[test]
    fn tables_quotes_and_code_stay_as_they_are() {
        let text = "Alku\n| a | b |\n| --- | --- |\n| 1 | 2 |\n> lainaus\n> jatkuu\n\n    koodi\n    rivi";
        assert_eq!(
            join(text),
            "Alku\n\n| a | b |\n| --- | --- |\n| 1 | 2 |\n\n> lainaus\n> jatkuu\n\n    koodi\n    rivi"
        );
    }

    // Across pages

    #[test]
    fn hyphenated_word_across_pages_is_joined_and_marker_follows_the_paragraph() {
        let text = line_by_line(&[
            "Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjas-",
            "tossa ja loppuu tähän.\n\nKolmas kappale.",
        ]);
        assert_eq!(
            text,
            format!(
                "Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjas-\n{}\ntossa ja loppuu tähän.\n\nKolmas kappale.",
                m(2)
            )
        );
        assert_eq!(
            join(&text),
            format!(
                "Ensimmäinen kappale.\n\nToinen kappale jatkuu kirjastossa ja loppuu tähän.\n\n{}\n\nKolmas kappale.",
                m(2)
            )
        );
    }

    #[test]
    fn paragraph_across_pages_without_hyphen() {
        assert_eq!(
            join(&line_by_line(&["Kappale jatkuu", "seuraavalla sivulla."])),
            format!("Kappale jatkuu seuraavalla sivulla.\n\n{}", m(2))
        );
    }

    #[test]
    fn marker_between_paragraphs_stays_there() {
        assert_eq!(
            join(&line_by_line(&["Sivu yksi päättyy.\n", "Sivu kaksi alkaa."])),
            format!("Sivu yksi päättyy.\n\n{}\n\nSivu kaksi alkaa.", m(2))
        );
    }

    #[test]
    fn empty_pages_keep_their_markers() {
        // An empty page in between ends the paragraph.
        assert_eq!(
            join(&line_by_line(&["Teksti", "", "Lisää tekstiä", ""])),
            format!("Teksti\n\n{}\n\n{}\n\nLisää tekstiä\n\n{}", m(2), m(3), m(4))
        );
        assert_eq!(join(&line_by_line(&["", "Vain toisella sivulla."])), format!("{}\n\nVain toisella sivulla.", m(2)));
    }

    #[test]
    fn list_across_pages() {
        assert_eq!(
            join(&line_by_line(&["Lista:\n- yksi", "- kaksi"])),
            format!("Lista:\n\n- yksi\n\n{}\n\n- kaksi", m(2))
        );
    }

    #[test]
    fn hyphen_join_across_pages_before_an_image() {
        let text = format!("Hän matkusti Tampereen kaut-\n{}\nta Turkuun.\n![Leima](figure:2)", m(2));
        let joined = join(&text);
        assert!(joined.starts_with("Hän matkusti Tampereen kautta Turkuun."), "{joined}");
        assert!(joined.contains(&m(2)));
        assert!(joined.ends_with("\n\n![Leima](figure:2)"), "{joined}");
    }
}
