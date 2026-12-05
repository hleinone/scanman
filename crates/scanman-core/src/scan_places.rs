//! Where the document text's blocks start on their pages' scans, for the scan to follow the
//! text as it scrolls (the Swift version's `ScrollSync`, its matching part). The text is cut
//! into blocks (`blocks`): a page marker line, a heading or an image tag line on its own, and
//! runs of other lines up to a blank line. Each block is found on its page's scan by its first
//! words among the recognized lines (`ScanText::y`), or by how far through the page it is.
//! The UI then moves the scan between these places as the text scrolls.

use crate::document_text::page_of_marker_line;
use crate::markdown::figure_id_in_line;
use crate::model::TextLine;

/// A block of the document text.
#[derive(Debug, Clone, PartialEq)]
pub struct Block {
    /// Its first line (0-based).
    pub line: usize,
    /// The page (marker number, 1-based) it's on; a marker line starts its page.
    pub page: usize,
    pub marker: bool,
    /// The image area it shows, for an image tag line.
    pub figure: Option<String>,
    /// Its first line's text (at most 300 characters), for finding it on the scan.
    pub snippet: String,
    /// How far through its page's text it starts, by characters (0 at the start).
    pub fraction: f64,
}

/// The blocks of `text`, top-down.
pub fn blocks(text: &str) -> Vec<Block> {
    let lines: Vec<&str> = text.split('\n').collect();
    // Each page's text, by characters: from after its marker line to the next marker line.
    let mut starts = Vec::with_capacity(lines.len());
    let mut at = 0usize;
    for line in &lines {
        starts.push(at);
        at += line.chars().count() + 1;
    }
    let total = at.saturating_sub(1);
    let markers: Vec<usize> = (0..lines.len()).filter(|&i| page_of_marker_line(lines[i]).is_some()).collect();
    let page_span = |line: usize| -> (usize, usize, usize) {
        let before = markers.iter().rposition(|&m| m <= line);
        let page = before.and_then(|b| page_of_marker_line(lines[markers[b]])).unwrap_or(1);
        let start = before.map_or(0, |b| starts[markers[b]] + lines[markers[b]].chars().count() + 1);
        let end = before.map_or(markers.first().copied(), |b| markers.get(b + 1).copied()).map_or(total, |m| starts[m]);
        (page, start, end)
    };

    let mut out = Vec::new();
    let mut run: Option<usize> = None;
    let push = |out: &mut Vec<Block>, line: usize, marker: bool, figure: Option<String>| {
        let (page, start, end) = page_span(line);
        let fraction = if marker || end <= start {
            0.0
        } else {
            (starts[line].saturating_sub(start) as f64 / (end - start) as f64).clamp(0.0, 1.0)
        };
        let snippet = lines[line].chars().take(300).collect();
        out.push(Block { line, page, marker, figure, snippet, fraction });
    };
    for (i, line) in lines.iter().enumerate() {
        let content = line.trim();
        let marker = page_of_marker_line(line).is_some();
        let figure = figure_id_in_line(content);
        if content.is_empty() {
            run = None;
        } else if marker || content.starts_with('#') || figure.is_some() {
            run = None;
            push(&mut out, i, marker, figure.map(str::to_owned));
        } else if run.is_none() {
            run = Some(i);
            push(&mut out, i, false, None);
        }
    }
    out
}

/// How far from where its fraction puts it a shorter match may be on the scan: short runs of
/// letters recur on a page, so one far off is more likely other text.
const SHORT_MATCH_REACH: f64 = 0.12;

/// Letters and digits only, lowercased.
fn letters(s: &str) -> Vec<char> {
    s.chars().filter(|c| c.is_alphanumeric()).flat_map(char::to_lowercase).collect()
}

/// A page's recognized lines as one run of letters and digits, lowercased (so line breaks,
/// hyphenation and Markdown don't matter), with each letter's line: what `y` searches.
pub struct ScanText<'a> {
    lines: &'a [TextLine],
    letters: Vec<char>,
    line_of: Vec<usize>,
    line_start: Vec<usize>,
    line_count: Vec<usize>,
}

impl<'a> ScanText<'a> {
    pub fn new(lines: &'a [TextLine]) -> Self {
        let mut text = ScanText { lines, letters: vec![], line_of: vec![], line_start: vec![], line_count: vec![] };
        for (i, line) in lines.iter().enumerate() {
            let l = letters(&line.text);
            text.line_start.push(text.letters.len());
            text.line_count.push(l.len());
            text.line_of.extend(std::iter::repeat_n(i, l.len()));
            text.letters.extend(l);
        }
        text
    }

    fn top(&self, i: usize) -> f64 {
        self.lines[i].bbox.min_y()
    }

    /// Letter `q` on the scan: between its line's top and the next one's.
    fn y_at_letter(&self, q: usize) -> f64 {
        let i = self.line_of[q];
        let within = ((q - self.line_start[i]) as f64 / self.line_count[i].max(1) as f64).clamp(0.0, 1.0);
        let bottom = self.lines[i].bbox.max_y();
        let next = self.lines.get(i + 1).map_or(bottom, |l| l.bbox.min_y());
        let next = if next < self.top(i) { bottom } else { next };
        self.top(i) + within * (next - self.top(i))
    }

    /// Where on the scan (0 at the top, 1 at the bottom) the text `fraction` of the way
    /// through the page is: through the recognized lines, by their characters, so margins and
    /// big letters count as they are on paper. Without lines, the same fraction of the page.
    pub fn y_at_fraction(&self, fraction: f64) -> f64 {
        let f = fraction.clamp(0.0, 1.0);
        let weight = |l: &TextLine| l.text.chars().count().max(1) as f64;
        let total: f64 = self.lines.iter().map(weight).sum();
        if total <= 0.0 {
            return f;
        }
        let target = f * total;
        let mut sum = 0.0;
        for line in self.lines {
            let w = weight(line);
            if sum + w >= target {
                let within = (target - sum) / w;
                return (line.bbox.min_y() + within * line.bbox.height).clamp(0.0, 1.0);
            }
            sum += w;
        }
        self.lines.last().map_or(f, |l| l.bbox.max_y().clamp(0.0, 1.0))
    }

    /// Where on the scan the text `snippet` is, the text `fraction` of the way through the
    /// page: found by its first letters on the recognized lines (the place nearest the
    /// fraction if they're on several), as far into its line as its first letter is; else by
    /// the fraction alone. A short snippet's match counts only near where the fraction puts it.
    pub fn y(&self, snippet: &str, fraction: f64) -> f64 {
        let estimate = self.y_at_fraction(fraction);
        let wanted = letters(snippet);
        let text = &self.letters;
        for length in [24, 16, 10] {
            if wanted.len() < length || text.len() < length {
                continue;
            }
            let needle = &wanted[..length];
            let mut best: Option<(usize, f64)> = None;
            for start in 0..=text.len() - length {
                if text[start] != needle[0] || &text[start..start + length] != needle {
                    continue;
                }
                let y = self.top(self.line_of[start]);
                let near = length == 24 || (y - estimate).abs() <= SHORT_MATCH_REACH;
                if near && best.is_none_or(|(_, b)| (y - estimate).abs() < (b - estimate).abs()) {
                    best = Some((start, y));
                }
            }
            if let Some((start, _)) = best {
                return self.y_at_letter(start).clamp(0.0, 1.0);
            }
        }
        estimate
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document_text::marker_line;
    use crate::geometry::Rect;

    fn line(text: &str, top: f64) -> TextLine {
        TextLine { text: text.into(), bbox: Rect::new(0.1, top, 0.8, 0.03), confidence: 0.9, stroke: None }
    }

    #[test]
    fn blocks_by_kind_and_page() {
        let text = format!(
            "# Otsikko\nEnsimmäinen kappale\njatkuu tässä.\n\nToinen kappale.\n{}\n![Kartta](figure:ab3)\nKolmas.",
            marker_line(2)
        );
        let b = blocks(&text);
        let lines: Vec<_> = b.iter().map(|b| (b.line, b.page, b.marker, b.figure.as_deref())).collect();
        assert_eq!(
            lines,
            [
                (0, 1, false, None),
                (1, 1, false, None),
                (4, 1, false, None),
                (5, 2, true, None),
                (6, 2, false, Some("ab3")),
                (7, 2, false, None)
            ]
        );
        assert_eq!(b[1].snippet, "Ensimmäinen kappale");
        assert_eq!(b[0].fraction, 0.0);
        assert!(b[2].fraction > 0.5 && b[2].fraction < 1.0, "{}", b[2].fraction);
        assert_eq!(b[4].fraction, 0.0, "the first block after a marker starts its page");
        assert!(b[5].fraction > 0.5);
    }

    #[test]
    fn a_block_is_found_by_its_words() {
        let lines = [
            line("Hyvä Liisa, kiitos kirjeestäsi", 0.1),
            line("joka tuli eilen. Täällä sataa", 0.14),
            line("Syksyllä menemme mökille ja", 0.5),
            line("kalastamme koko viikon.", 0.54),
        ];
        let scan = ScanText::new(&lines);
        // Found though its fraction says otherwise, and though the scan breaks its line.
        let y = scan.y("Syksyllä menemme mökille ja kalastamme", 0.1);
        assert!((y - 0.5).abs() < 0.01, "{y}");
        // Markdown and case don't matter.
        let y = scan.y("**hyvä liisa**, kiitos kirjeestäsi", 0.9);
        assert!((y - 0.1).abs() < 0.01, "{y}");
        // Not there: by the fraction through the lines' characters.
        let y = scan.y("Tätä ei ole skannauksessa ollenkaan", 0.5);
        assert!(y > 0.14 && y < 0.53, "{y}");
    }

    #[test]
    fn a_short_match_counts_only_near_its_place() {
        let lines =
            [line("kalastamme taas", 0.1), line("muuta tekstiä tässä välissä", 0.4), line("kalastamme taas", 0.8)];
        let scan = ScanText::new(&lines);
        let y = scan.y("Kalastamme taas", 0.95);
        assert!((y - 0.8).abs() < 0.01, "{y}");
        let y = scan.y("Kalastamme taas", 0.0);
        assert!((y - 0.1).abs() < 0.01, "{y}");
    }

    #[test]
    fn without_lines_the_fraction_of_the_page() {
        assert_eq!(ScanText::new(&[]).y("Mitä tahansa tekstiä tässä", 0.3), 0.3);
    }
}
