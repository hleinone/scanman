//! Line joining's question: is a word broken over two lines written with its hyphen
//! ("linja-" + "auto") or without ("kirjas-" + "tossa")?

use std::collections::HashSet;

use scanman_core::line_joining::HyphenPreference;

use crate::Spelling;

/// Answers line joining from the dictionary of `language`, and the words the user taught
/// or told it to ignore (which count as known).
pub struct SpellingPreference<'a> {
    pub spelling: &'a dyn Spelling,
    pub language: &'a str,
    pub known: &'a HashSet<String>,
}

impl SpellingPreference<'_> {
    fn knows(&self, words: [&str; 2]) -> Option<[bool; 2]> {
        let asked: Vec<String> = words.iter().map(|w| (*w).to_owned()).collect();
        let checked = self.spelling.check(self.language, &asked).ok()?;
        Some([0, 1].map(|i| checked.get(i).copied().unwrap_or(false) || self.known.contains(words[i])))
    }
}

impl HyphenPreference for SpellingPreference<'_> {
    /// The hyphen stays if the dictionary knows the hyphenated word and not the joined one;
    /// it goes if it knows the joined one. Neither: unknown (the hyphen goes).
    fn prefers_hyphen(&mut self, hyphenated: &str, joined: &str) -> Option<bool> {
        if !self.spelling.has(self.language) {
            return None;
        }
        match self.knows([hyphenated, joined])? {
            [_, true] => Some(false),
            [true, false] => Some(true),
            [false, false] => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::FakeSpelling;
    use scanman_core::line_joining::join_with;

    #[test]
    fn the_dictionary_keeps_real_hyphens_and_removes_hyphenation() {
        let spelling = FakeSpelling::new("fi", &["linja-autolla", "kirjastossa", "menimme", "ja"]);
        let known = HashSet::from(["Tuulikki-tädin".to_owned()]);
        let mut preference = SpellingPreference { spelling: &spelling, language: "fi", known: &known };
        assert_eq!(
            join_with("Menimme linja-\nautolla kirjas-\ntossa ja tunte-\nmattomassa.", &mut preference),
            "Menimme linja-autolla kirjastossa ja tuntemattomassa."
        );
        // Another language has no dictionary: every ambiguous hyphen goes.
        let mut other = SpellingPreference { spelling: &spelling, language: "sv", known: &known };
        assert_eq!(join_with("linja-\nautolla", &mut other), "linjaautolla");
    }
}
