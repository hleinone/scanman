//! Spelling: checking the words shown in the editor, suggestions, Learn Word (the user's own
//! word list per language) and Ignore (within one set). The checking is done by the
//! spelling helper, outside the application's lock. Line joining asks it too.

use std::collections::HashSet;
use std::sync::Arc;

use scanman_core::line_joining::{HyphenPreference, NoPreference};
use scanman_core::{DocumentSet, Page, TextLanguage};
use scanman_text::{SpellError, Spelling, SpellingPreference, WordList};
use uuid::Uuid;

use super::{App, State};
use crate::events::{AppError, AppResult, ErrorCode};
use crate::views::SpellingView;

/// The most words checked in one request.
const MAX_WORDS: usize = 5000;

/// What line joining needs to ask about a set's hyphens.
pub(super) struct Joining {
    spelling: Arc<dyn Spelling>,
    language: Option<String>,
    known: HashSet<String>,
}

impl Joining {
    pub(super) fn preference(&self) -> Box<dyn HyphenPreference + '_> {
        match &self.language {
            Some(language) => {
                Box::new(SpellingPreference { spelling: self.spelling.as_ref(), language, known: &self.known })
            }
            None => Box::new(NoPreference),
        }
    }
}

fn primary(tag: &str) -> Option<String> {
    TextLanguage::parse(tag).ok().filter(|l| !l.is_detect()).map(|l| l.primary().to_lowercase())
}

/// The language a page's text is in: the one it was read in, else the set's.
fn page_language(set: &DocumentSet, page: &Page) -> Option<String> {
    page.detected_language.as_ref().and_then(|l| primary(l.as_str())).or_else(|| primary(set.text_language().as_str()))
}

/// The language of the set's document: its details' language (by default the set's), else
/// the one most of its pages were read in.
fn document_language(set: &DocumentSet) -> Option<String> {
    primary(&set.export_metadata().language).or_else(|| {
        let mut counts: Vec<(String, usize)> = Vec::new();
        for language in set.pages().iter().filter_map(|p| page_language(set, p)) {
            match counts.iter_mut().find(|(l, _)| *l == language) {
                Some((_, n)) => *n += 1,
                None => counts.push((language, 1)),
            }
        }
        counts.into_iter().max_by_key(|(_, n)| *n).map(|(l, _)| l)
    })
}

fn spell_error(e: SpellError) -> AppError {
    AppError::new(ErrorCode::Spelling, e)
}

impl State {
    /// The language of a page's text (`page`), or of the document's (`None`).
    fn spelling_language(&self, set: &str, page: Option<Uuid>) -> AppResult<Option<String>> {
        let s = self.set(set)?;
        Ok(match page {
            Some(page) => {
                let p = s.page(page).ok_or_else(|| AppError::new(ErrorCode::NoPage, page))?;
                page_language(s, p)
            }
            None => document_language(s),
        })
    }

    fn learned(&mut self, language: &str) -> &mut WordList {
        let folder = self.words_dir.clone();
        self.learned.entry(language.to_owned()).or_insert_with(|| WordList::load(&folder, language))
    }

    /// The words that count as spelled right in `set`: learned in `language`, or ignored.
    fn known_words(&mut self, set: &str, language: &str) -> AppResult<HashSet<String>> {
        let ignored = self.set(set)?.ignored_words().clone();
        Ok(self.learned(language).words().map(str::to_owned).chain(ignored).collect())
    }

    /// Spelling for joining the lines of `set`'s document.
    pub(super) fn joining(&mut self, set: &str) -> AppResult<Joining> {
        let language = self.spelling_language(set, None)?.filter(|l| self.spelling.has(l));
        let known = match &language {
            Some(l) => self.known_words(set, l)?,
            None => HashSet::new(),
        };
        Ok(Joining { spelling: self.spelling.clone(), language, known })
    }
}

impl App {
    /// The words of `words` that are misspelled in a page's text (`page`) or the document's
    /// (`None`). No language: spelling isn't there for it, and nothing is marked.
    pub fn check_spelling(&self, set: &str, page: Option<Uuid>, words: Vec<String>) -> AppResult<SpellingView> {
        let (spelling, language, known) = {
            let mut state = self.lock();
            let spelling = state.spelling.clone();
            let Some(language) = state.spelling_language(set, page)?.filter(|l| spelling.has(l)) else {
                return Ok(SpellingView { language: None, unknown: Vec::new() });
            };
            let known = state.known_words(set, &language)?;
            (spelling, language, known)
        };
        let mut asked: Vec<String> = Vec::new();
        let mut seen = HashSet::new();
        for word in words.into_iter().take(MAX_WORDS) {
            if !known.contains(&word) && seen.insert(word.clone()) {
                asked.push(word);
            }
        }
        let checked = spelling.check(&language, &asked).map_err(spell_error)?;
        let unknown = asked.into_iter().zip(checked).filter(|(_, ok)| !ok).map(|(w, _)| w).collect();
        Ok(SpellingView { language: Some(language), unknown })
    }

    /// Corrections for `word` in a page's text or the document's.
    pub fn spelling_suggestions(&self, set: &str, page: Option<Uuid>, word: &str) -> AppResult<Vec<String>> {
        let (spelling, language) = {
            let state = self.lock();
            (state.spelling.clone(), state.spelling_language(set, page)?)
        };
        let language = language.ok_or_else(|| spell_error(SpellError::NoDictionary(String::new())))?;
        spelling.suggest(&language, word).map_err(spell_error)
    }

    /// Learn Word: `word` is spelled right in the text's language from now on, in every set.
    pub fn learn_word(&self, set: &str, page: Option<Uuid>, word: &str) -> AppResult<()> {
        let mut state = self.lock();
        let language =
            state.spelling_language(set, page)?.ok_or_else(|| spell_error(SpellError::NoDictionary(String::new())))?;
        state.learned(&language).add(word).map_err(|e| AppError::new(ErrorCode::Save, e))?;
        Ok(())
    }

    /// Ignore: spelling leaves `word` alone in this set.
    pub fn ignore_word(&self, set: &str, word: &str) -> AppResult<()> {
        self.lock().set_mut(set)?.ignore_word(word)?;
        Ok(())
    }
}
