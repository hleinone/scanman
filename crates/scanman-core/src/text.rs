//! Small string helpers shared by the text rules.

/// Spaces and tabs (not line breaks), as Swift's `.whitespaces`.
pub fn is_space(c: char) -> bool {
    c.is_whitespace() && !is_newline(c)
}

pub fn is_newline(c: char) -> bool {
    matches!(c, '\n' | '\r' | '\u{0B}' | '\u{0C}' | '\u{85}' | '\u{2028}' | '\u{2029}')
}

/// Trimmed of spaces and tabs, line breaks kept.
pub fn trim_spaces(s: &str) -> &str {
    s.trim_matches(is_space)
}

/// Trimmed of line breaks only.
pub fn trim_newlines(s: &str) -> &str {
    s.trim_matches(is_newline)
}

/// Letters and digits (Swift's `isLetter || isNumber`).
pub fn is_word_char(c: char) -> bool {
    c.is_alphabetic() || c.is_numeric()
}

/// The text's lines, split at `\n` (an empty text is one empty line).
pub fn lines(s: &str) -> Vec<&str> {
    s.split('\n').collect()
}

/// Length in UTF-16 code units: the offsets the editor (JavaScript strings) works in.
pub fn utf16_len(s: &str) -> usize {
    s.encode_utf16().count()
}

/// Length in characters.
pub fn char_len(s: &str) -> usize {
    s.chars().count()
}

/// The middle value (the upper one of the two middle values for an even count), or `None`
/// when empty.
pub fn median<T: PartialOrd + Copy>(values: impl IntoIterator<Item = T>) -> Option<T> {
    let mut v: Vec<T> = values.into_iter().collect();
    if v.is_empty() {
        return None;
    }
    v.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    Some(v[v.len() / 2])
}

/// A UTF-16 range in a text, for selecting in the editor.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Utf16Range {
    pub start: usize,
    pub len: usize,
}

impl Utf16Range {
    pub fn end(&self) -> usize {
        self.start + self.len
    }

    /// The part of `text` the range covers (`None` if it doesn't fall on character bounds).
    pub fn slice(&self, text: &str) -> Option<String> {
        let units: Vec<u16> = text.encode_utf16().collect();
        units.get(self.start..self.end()).and_then(|u| String::from_utf16(u).ok())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn median_takes_the_upper_middle() {
        assert_eq!(median([3, 1, 2]), Some(2));
        assert_eq!(median([4, 1, 3, 2]), Some(3));
        assert_eq!(median(Vec::<i32>::new()), None);
    }

    #[test]
    fn trimming() {
        assert_eq!(trim_spaces("  a b \t"), "a b");
        assert_eq!(trim_spaces(" \na\n "), "\na\n");
        assert_eq!(trim_newlines("\n\na\n"), "a");
        assert_eq!(utf16_len("ä😀"), 3);
    }
}
