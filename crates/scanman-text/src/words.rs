//! The words the user taught a language ("Learn Word"): one file per language, a word per
//! line, kept sorted.

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Default)]
pub struct WordList {
    path: PathBuf,
    words: BTreeSet<String>,
}

impl WordList {
    /// `language`'s list in `folder` (empty if there's none yet).
    pub fn load(folder: &Path, language: &str) -> Self {
        let path = folder.join(format!("{language}.txt"));
        let words = std::fs::read_to_string(&path)
            .map(|text| text.lines().map(str::trim).filter(|w| !w.is_empty()).map(str::to_owned).collect())
            .unwrap_or_default();
        Self { path, words }
    }

    pub fn contains(&self, word: &str) -> bool {
        self.words.contains(word)
    }

    pub fn words(&self) -> impl Iterator<Item = &str> {
        self.words.iter().map(String::as_str)
    }

    /// Adds `word` and saves the list. False if it was there already.
    pub fn add(&mut self, word: &str) -> std::io::Result<bool> {
        let word = word.trim();
        if word.is_empty() || !self.words.insert(word.to_owned()) {
            return Ok(false);
        }
        self.save()?;
        Ok(true)
    }

    /// Removes `word` and saves the list. False if it wasn't there.
    pub fn remove(&mut self, word: &str) -> std::io::Result<bool> {
        if !self.words.remove(word) {
            return Ok(false);
        }
        self.save()?;
        Ok(true)
    }

    fn save(&self) -> std::io::Result<()> {
        if let Some(parent) = self.path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let mut text: String = self.words.iter().map(|w| format!("{w}\n")).collect();
        if text.is_empty() {
            text.push('\n');
        }
        let part = self.path.with_extension("txt.part");
        std::fs::write(&part, text)?;
        std::fs::rename(part, &self.path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn words_are_kept_sorted_in_a_file_per_language() {
        let dir = tempfile::tempdir().unwrap();
        let mut list = WordList::load(dir.path(), "fi");
        assert!(list.add("Virtasalo").unwrap());
        assert!(list.add("aittakylä").unwrap());
        assert!(!list.add("aittakylä").unwrap());
        assert_eq!(std::fs::read_to_string(dir.path().join("fi.txt")).unwrap(), "Virtasalo\naittakylä\n");
        let again = WordList::load(dir.path(), "fi");
        assert!(again.contains("Virtasalo") && !again.contains("virtasalo"));
        assert!(WordList::load(dir.path(), "sv").words().next().is_none());
        let mut list = again;
        assert!(list.remove("Virtasalo").unwrap());
        assert_eq!(WordList::load(dir.path(), "fi").words().collect::<Vec<_>>(), ["aittakylä"]);
    }
}
