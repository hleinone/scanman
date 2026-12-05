//! Hunspell dictionaries, read by spellbook (a Rust reimplementation of Hunspell's checking
//! and suggesting). The folder holds one `.aff` and one `.dic`, in UTF-8.

use std::path::{Path, PathBuf};

use spellbook::Dictionary;

pub struct Hunspell {
    dictionary: Dictionary,
}

impl Hunspell {
    pub fn open(folder: &Path) -> Result<Self, String> {
        let aff = only_file(folder, "aff")?;
        let dic = aff.with_extension("dic");
        let read = |path: &Path| std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()));
        let dictionary = Dictionary::new(&read(&aff)?, &read(&dic)?)
            .map_err(|e| format!("{}: not a Hunspell dictionary: {e}", folder.display()))?;
        Ok(Self { dictionary })
    }

    pub fn check(&self, word: &str) -> bool {
        self.dictionary.check(word)
    }

    pub fn suggest(&self, word: &str) -> Vec<String> {
        let mut out = Vec::new();
        self.dictionary.suggest(word, &mut out);
        out
    }
}

/// The folder's one file with the extension `ext`.
fn only_file(folder: &Path, ext: &str) -> Result<PathBuf, String> {
    let entries = std::fs::read_dir(folder).map_err(|e| format!("{}: {e}", folder.display()))?;
    let mut found: Vec<PathBuf> =
        entries.filter_map(|e| e.ok().map(|e| e.path())).filter(|p| p.extension().is_some_and(|e| e == ext)).collect();
    match found.len() {
        1 => Ok(found.remove(0)),
        0 => Err(format!("{}: no .{ext} file", folder.display())),
        _ => Err(format!("{}: more than one .{ext} file", folder.display())),
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// A made-up dictionary of a few Finnish-like words, with one suffix rule.
    pub fn small_dictionary() -> tempfile::TempDir {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("xx.aff"), "SET UTF-8\nTRY aeioutlskn\n\nSFX A Y 1\nSFX A 0 issa .\n").unwrap();
        std::fs::write(dir.path().join("xx.dic"), "3\ntalo/A\nkissa\nmetsä\n").unwrap();
        dir
    }

    #[test]
    fn checks_words_with_their_suffixes() {
        let dir = small_dictionary();
        let h = Hunspell::open(dir.path()).unwrap();
        assert!(h.check("talo") && h.check("taloissa") && h.check("metsä"));
        assert!(!h.check("kissaissa") && !h.check("mets"));
        assert!(h.suggest("kisa").contains(&"kissa".to_owned()));
    }

    #[test]
    fn needs_one_aff_file() {
        let dir = tempfile::tempdir().unwrap();
        assert!(Hunspell::open(dir.path()).err().unwrap().contains("no .aff file"));
    }
}
