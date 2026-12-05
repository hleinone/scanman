//! The dictionaries asked for so far, open.

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use crate::hunspell::Hunspell;
use crate::voikko::Voikko;

/// The most suggestions given for a word.
pub const MAX_SUGGESTIONS: usize = 8;

pub enum Engine {
    Voikko(Voikko),
    Hunspell(Box<Hunspell>),
}

impl Engine {
    /// Opens the dictionary in `folder`: Voikko's (a `5/` folder inside) or Hunspell's.
    fn open(folder: &Path) -> Result<Self, String> {
        if !folder.is_dir() {
            return Err(format!("no dictionary folder {}", folder.display()));
        }
        if folder.join("5").is_dir() {
            Voikko::open(folder).map(Engine::Voikko)
        } else {
            Hunspell::open(folder).map(|h| Engine::Hunspell(Box::new(h)))
        }
    }

    pub fn check(&self, word: &str) -> bool {
        match self {
            Engine::Voikko(v) => v.check(word),
            Engine::Hunspell(h) => h.check(word),
        }
    }

    pub fn suggest(&self, word: &str) -> Vec<String> {
        let mut out = match self {
            Engine::Voikko(v) => v.suggest(word),
            Engine::Hunspell(h) => h.suggest(word),
        };
        out.truncate(MAX_SUGGESTIONS);
        out
    }
}

#[derive(Default)]
pub struct Engines {
    open: HashMap<PathBuf, Engine>,
}

impl Engines {
    pub fn open(&mut self, folder: &Path) -> Result<&Engine, String> {
        if !self.open.contains_key(folder) {
            let engine = Engine::open(folder)?;
            self.open.insert(folder.to_owned(), engine);
        }
        Ok(&self.open[folder])
    }
}
