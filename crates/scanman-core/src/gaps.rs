//! The "[?]" marks Claude leaves for words it couldn't read: finding them, matching their
//! line to recognized text, and editing around them. (Placing a gap on the scan needs the
//! scan's text rows and comes with Fill Gaps.)

use std::ops::Range;

use crate::text::{Utf16Range, char_len, utf16_len};

pub const MARKER: &str = "[?]";

/// One "[?]" in a text.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Gap {
    /// 0-based position among all gaps in the text.
    pub number: usize,
    /// 0-based line the gap is on, and that line's text.
    pub line_index: usize,
    pub line: String,
    /// Characters before the gap on its line.
    pub column: usize,
}

/// A place in the text: line and character column.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct Position {
    pub line: usize,
    pub column: usize,
}

impl Gap {
    pub fn position(&self) -> Position {
        Position { line: self.line_index, column: self.column }
    }
}

pub fn count(text: &str) -> usize {
    text.matches(MARKER).count()
}

pub fn find(text: &str) -> Vec<Gap> {
    let mut gaps = Vec::new();
    for (line_index, line) in text.split('\n').enumerate() {
        for (byte, _) in line.match_indices(MARKER) {
            gaps.push(Gap { number: gaps.len(), line_index, line: line.to_owned(), column: char_len(&line[..byte]) });
        }
    }
    gaps
}

/// Lowercased letters and digits, single spaces, without the gap mark.
pub fn normalize(s: &str) -> String {
    let cleaned: String =
        s.replace(MARKER, " ").to_lowercase().chars().map(|c| if c.is_alphanumeric() { c } else { ' ' }).collect();
    cleaned.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// 0…1, where 1 means the same text after normalizing (edit distance over characters).
pub fn similarity(a: &str, b: &str) -> f64 {
    let x: Vec<char> = normalize(a).chars().collect();
    let y: Vec<char> = normalize(b).chars().collect();
    if x.is_empty() && y.is_empty() {
        return 1.0;
    }
    if x.is_empty() || y.is_empty() {
        return 0.0;
    }
    let mut previous: Vec<usize> = (0..=y.len()).collect();
    for i in 1..=x.len() {
        let mut current = vec![i; y.len() + 1];
        for j in 1..=y.len() {
            let substitute = previous[j - 1] + usize::from(x[i - 1] != y[j - 1]);
            current[j] = (previous[j] + 1).min(current[j - 1] + 1).min(substitute);
        }
        previous = current;
    }
    1.0 - previous[y.len()] as f64 / x.len().max(y.len()) as f64
}

/// Below this, a line is treated as not found on the scan.
pub const MATCH_THRESHOLD: f64 = 0.45;

/// The recognized line most like `line`, if it's similar enough.
pub fn best_match<S: AsRef<str>>(line: &str, ocr_lines: &[S]) -> Option<usize> {
    let mut best: Option<(usize, f64)> = None;
    for (i, candidate) in ocr_lines.iter().enumerate() {
        let score = similarity(line, candidate.as_ref());
        if best.is_none_or(|(_, b)| score > b) {
            best = Some((i, score));
        }
    }
    best.filter(|&(_, s)| s >= MATCH_THRESHOLD).map(|(i, _)| i)
}

/// The first gap after `position` (strictly), if any.
pub fn gap_after(position: Position, text: &str) -> Option<Gap> {
    find(text).into_iter().find(|g| g.position() > position)
}

/// The last gap before `position` (strictly), if any.
pub fn gap_before(position: Position, text: &str) -> Option<Gap> {
    find(text).into_iter().rev().find(|g| g.position() < position)
}

/// Lines shown for editing around a line: the one before, the line, and the one after.
pub fn context_range(line: usize, line_count: usize) -> Range<usize> {
    let lo = line.saturating_sub(1);
    let hi = line_count.min(line + 2);
    lo..hi.max(lo)
}

/// Replaces `range` of `lines` with the edited text (which may have more or fewer lines).
/// Returns the new lines and the range the edited text now covers.
pub fn replace(range: Range<usize>, lines: &[String], edited: &str) -> (Vec<String>, Range<usize>) {
    let replacement: Vec<String> = edited.split('\n').map(str::to_owned).collect();
    let covered = range.start..range.start + replacement.len();
    let mut result = lines.to_vec();
    result.splice(range, replacement);
    (result, covered)
}

/// Where a gap's "[?]" is inside the context text that starts at line `context_start`, in
/// UTF-16 units for selecting it in the editor.
pub fn selection(gap: &Gap, lines: &[String], context_start: usize) -> Option<Utf16Range> {
    if gap.line_index < context_start || gap.line_index >= lines.len() {
        return None;
    }
    let before: usize = lines[context_start..gap.line_index].iter().map(|l| utf16_len(l) + 1).sum();
    let line = &lines[gap.line_index];
    let prefix: String = line.chars().take(gap.column).collect();
    if char_len(&prefix) < gap.column {
        return None;
    }
    Some(Utf16Range { start: before + utf16_len(&prefix), len: utf16_len(MARKER) })
}

#[cfg(test)]
mod tests {
    use super::*;

    const TEXT: &str = "Hyvä ystävä,\nkiitos [?] kirjeestä ja [?].\nTerveisin [?]";

    #[test]
    fn finds_gaps_with_line_and_column() {
        let gaps = find(TEXT);
        assert_eq!(gaps.len(), 3);
        assert_eq!(count(TEXT), 3);
        assert_eq!(gaps.iter().map(|g| g.line_index).collect::<Vec<_>>(), [1, 1, 2]);
        assert_eq!(gaps.iter().map(|g| g.column).collect::<Vec<_>>(), [7, 24, 10]);
        assert_eq!(gaps.iter().map(|g| g.number).collect::<Vec<_>>(), [0, 1, 2]);
        assert_eq!(gaps[0].line, "kiitos [?] kirjeestä ja [?].");
    }

    #[test]
    fn normalize_and_similarity() {
        assert_eq!(normalize("Kiitos [?] kirjeestä, ja"), "kiitos kirjeestä ja");
        assert_eq!(similarity("Abc", "abc!"), 1.0);
        assert_eq!(similarity("", "abc"), 0.0);
        assert!(similarity("kiitos [?] kirjeestä", "kiitos pitkästä kirjeestä") > 0.6);
    }

    #[test]
    fn best_match_picks_the_similar_line_or_none() {
        let ocr = ["Hyvä ystävä,", "kiitos pitkasta kirjeesta ja kuvista.", "Terveisin Aino"];
        assert_eq!(best_match("kiitos [?] kirjeestä ja [?].", &ocr), Some(1));
        assert_eq!(best_match("Terveisin [?]", &ocr), Some(2));
        assert_eq!(best_match("täysin eri rivi tässä", &ocr), None);
    }

    #[test]
    fn next_and_previous_gap() {
        let gaps = find(TEXT);
        let first = gaps[0].position();
        assert_eq!(gap_after(first, TEXT).as_ref(), Some(&gaps[1]));
        assert_eq!(gap_before(first, TEXT), None);
        assert_eq!(gap_before(gaps[2].position(), TEXT).as_ref(), Some(&gaps[1]));
        // After the first gap is filled, "next" from its old position is still the second one.
        let filled = TEXT.replacen(MARKER, "pitkästä", 1);
        assert_eq!(gap_after(first, &filled).map(|g| g.column), Some(29));
    }

    #[test]
    fn context_range_and_replace() {
        assert_eq!(context_range(0, 3), 0..2);
        assert_eq!(context_range(1, 3), 0..3);
        assert_eq!(context_range(2, 3), 1..3);
        let lines: Vec<String> = TEXT.split('\n').map(str::to_owned).collect();
        let (edited, range) = replace(1..3, &lines, "kiitos pitkästä kirjeestä ja [?].\nTerveisin\nAino");
        assert_eq!(edited, ["Hyvä ystävä,", "kiitos pitkästä kirjeestä ja [?].", "Terveisin", "Aino"]);
        assert_eq!(range, 1..4);
    }

    #[test]
    fn selection_points_at_the_marker() {
        let lines = vec!["Ääkköset ensin 😀".to_owned(), "kiitos [?] kirjeestä".to_owned()];
        let gap = &find(&lines.join("\n"))[0];
        let range = selection(gap, &lines, 0).unwrap();
        assert_eq!(range.slice(&lines.join("\n")).as_deref(), Some("[?]"));
        assert_eq!(selection(gap, &lines, 1), Some(Utf16Range { start: 7, len: 3 }));
        assert_eq!(selection(gap, &lines, 2), None);
    }
}
