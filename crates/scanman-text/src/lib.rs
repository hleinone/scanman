//! Spelling for Scanman. The checking itself is done by `scanman-spell`, a separate GPL
//! program (Voikko for Finnish, Hunspell dictionaries for other languages) started as a child
//! process and talked to over pipes, so nothing GPL is linked into Scanman. This crate is
//! its client, plus what stays on Scanman's side: the words the user taught it, and the
//! spelling question line joining asks.

mod helper;
mod joining;
mod words;

pub use helper::{HelperSpelling, SPELL_PROGRAM};
pub use joining::SpellingPreference;
pub use words::WordList;

/// Spelling in the languages whose dictionaries are there. Languages are primary subtags
/// (`fi`, `sv`).
pub trait Spelling: Send + Sync {
    /// Whether `language` can be checked: the helper and its dictionary are there.
    fn has(&self, language: &str) -> bool;
    /// For each word, whether the dictionary knows it.
    fn check(&self, language: &str, words: &[String]) -> Result<Vec<bool>, SpellError>;
    /// Corrections for `word`, the likeliest first.
    fn suggest(&self, language: &str, word: &str) -> Result<Vec<String>, SpellError>;
}

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum SpellError {
    #[error("no spelling for {0}")]
    NoDictionary(String),
    #[error("the spelling helper isn't there")]
    NoHelper,
    #[error("the spelling helper: {0}")]
    Helper(String),
}

/// No spelling at all.
pub struct NoSpelling;

impl Spelling for NoSpelling {
    fn has(&self, _: &str) -> bool {
        false
    }
    fn check(&self, language: &str, _: &[String]) -> Result<Vec<bool>, SpellError> {
        Err(SpellError::NoDictionary(language.to_owned()))
    }
    fn suggest(&self, language: &str, _: &str) -> Result<Vec<String>, SpellError> {
        Err(SpellError::NoDictionary(language.to_owned()))
    }
}

/// For tests: a dictionary of the given words in each given language, with suggestions of
/// the known words that differ by one letter.
#[derive(Default)]
pub struct FakeSpelling {
    pub words: std::collections::HashMap<String, std::collections::HashSet<String>>,
}

impl FakeSpelling {
    pub fn new(language: &str, words: &[&str]) -> Self {
        let mut fake = Self::default();
        fake.words.insert(language.to_owned(), words.iter().map(|w| (*w).to_owned()).collect());
        fake
    }

    fn known(&self, language: &str) -> Result<&std::collections::HashSet<String>, SpellError> {
        self.words.get(language).ok_or_else(|| SpellError::NoDictionary(language.to_owned()))
    }
}

impl Spelling for FakeSpelling {
    fn has(&self, language: &str) -> bool {
        self.words.contains_key(language)
    }
    fn check(&self, language: &str, words: &[String]) -> Result<Vec<bool>, SpellError> {
        let known = self.known(language)?;
        Ok(words.iter().map(|w| known.contains(w) || known.contains(&w.to_lowercase())).collect())
    }
    fn suggest(&self, language: &str, word: &str) -> Result<Vec<String>, SpellError> {
        let mut out: Vec<String> =
            self.known(language)?.iter().filter(|w| edit_distance(w, word) == 1).cloned().collect();
        out.sort();
        Ok(out)
    }
}

/// Levenshtein distance, by characters.
fn edit_distance(a: &str, b: &str) -> usize {
    let b: Vec<char> = b.chars().collect();
    let mut row: Vec<usize> = (0..=b.len()).collect();
    for (i, ca) in a.chars().enumerate() {
        let mut previous = row[0];
        row[0] = i + 1;
        for (j, cb) in b.iter().enumerate() {
            let next = (row[j + 1] + 1).min(row[j] + 1).min(previous + usize::from(ca != *cb));
            previous = row[j + 1];
            row[j + 1] = next;
        }
    }
    row[b.len()]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_fake_suggests_words_one_letter_away() {
        let fake = FakeSpelling::new("fi", &["kissa", "kassa", "koira"]);
        assert_eq!(fake.suggest("fi", "kisa").unwrap(), ["kissa"]);
        assert_eq!(fake.suggest("fi", "kossa").unwrap(), ["kassa", "kissa"]);
        assert_eq!(fake.check("fi", &["Kissa".into(), "kisa".into()]).unwrap(), [true, false]);
        assert_eq!(fake.check("sv", &[]), Err(SpellError::NoDictionary("sv".into())));
    }
}
