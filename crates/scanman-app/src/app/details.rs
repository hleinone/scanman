//! Suggest details: Claude describes the document and finds its author and date where it
//! states them; the suggestion fills the empty details and the rest is shown to accept.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use scanman_ai::details::source_text;
use scanman_core::details::{Stated, Suggestion, check};
use scanman_core::document_date::{DocumentDate, Precision};
use scanman_core::markdown;
use scanman_core::metadata::DocumentMetadata;

use super::App;
use crate::events::{AppResult, Event};
use crate::views::{DetailsSuggestion, DetailsSuggestionView, DetailsView};

impl App {
    /// Asks Claude for the set's details from its text (the combined document, else the
    /// pages' texts in order). Empty details are filled and saved; what would replace written
    /// ones (or an author or date stated mid-text) comes back to show. Blocks until Claude
    /// answers or `cancel_suggest_details` is called. Only ever called from a button press.
    pub fn suggest_details(&self, set: &str) -> AppResult<DetailsSuggestion> {
        let key = self.key()?;
        // The text as typed so far.
        self.flush_drafts();
        let cancel = Arc::new(AtomicBool::new(false));
        let (text, language) = {
            let mut state = self.lock();
            let s = state.set(set)?;
            let text = match s.document() {
                Some(doc) => doc.text.clone(),
                None => s.pages().iter().map(|p| p.text()).collect::<Vec<_>>().join("\n\n"),
            };
            let chosen = &s.metadata().language;
            let language = if chosen.trim().is_empty() { s.text_language().to_string() } else { chosen.clone() };
            if let Some(earlier) = state.suggesting.replace(cancel.clone()) {
                earlier.store(true, Ordering::Relaxed);
            }
            (text, language)
        };
        let sent = source_text(&markdown::plain_text(&text));
        let reply = self.shared.claude.suggest_details(&key, &sent, &language, &cancel);
        {
            let mut state = self.lock();
            if state.suggesting.as_ref().is_some_and(|c| Arc::ptr_eq(c, &cancel)) {
                state.suggesting = None;
            }
        }
        let reply = reply?;
        let stated = |c: &Option<scanman_ai::Claim>| {
            c.as_ref().map(|c| Stated { value: c.value.clone(), evidence: c.evidence.clone() })
        };
        let mut checked = check(
            &reply.description,
            &reply.keywords,
            stated(&reply.author).as_ref(),
            stated(&reply.date).as_ref(),
            &sent,
        );
        let primary = language.split('-').next().unwrap_or(&language).to_owned();
        if let Some(detected) = self.shared.ocr.clear_language(&sent)
            && detected.tag != primary
        {
            checked.suggestion.language = Some(detected.tag.to_owned());
        }
        let mut state = self.lock();
        let s = state.set_mut(set)?;
        let (filled, leftover) = s.metadata().filling(&checked);
        s.set_metadata(filled.clone())?;
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
        Ok(DetailsSuggestion { details: filled, leftover: leftover.map(Into::into) })
    }

    /// Stops asking for details; nothing is changed.
    pub fn cancel_suggest_details(&self) {
        if let Some(cancel) = self.lock().suggesting.take() {
            cancel.store(true, Ordering::Relaxed);
        }
    }

    /// The set's details as written (empty fields take the defaults in exports).
    pub fn details(&self, set: &str) -> AppResult<DocumentMetadata> {
        Ok(self.lock().set(set)?.metadata().clone())
    }

    /// The Details sheet: the details as written, and what an empty title and language mean.
    pub fn details_view(&self, set: &str) -> AppResult<DetailsView> {
        let state = self.lock();
        let s = state.set(set)?;
        let defaults = DocumentMetadata::default().resolved(s.name(), s.text_language());
        Ok(DetailsView {
            details: s.metadata().clone(),
            default_title: defaults.title,
            default_language: defaults.language,
        })
    }

    pub fn set_details(&self, set: &str, details: DocumentMetadata) -> AppResult<()> {
        self.lock().set_mut(set)?.set_metadata(details)?;
        Ok(())
    }

    /// A shown suggestion accepted: it replaces what's written.
    pub fn accept_details_suggestion(
        &self,
        set: &str,
        suggestion: DetailsSuggestionView,
    ) -> AppResult<DocumentMetadata> {
        let mut state = self.lock();
        let s = state.set_mut(set)?;
        let accepted = s.metadata().accepting(&suggestion.into());
        s.set_metadata(accepted.clone())?;
        Ok(accepted)
    }
}

impl App {
    /// A date typed in the Details sheet ("14.3.1987", "7.2022", "2001") in its stored form,
    /// or `None` when it can't be read.
    pub fn date_from_typed(typed: &str) -> Option<String> {
        let date = DocumentDate::from_typed(typed);
        (date != DocumentDate::None).then(|| date.stored())
    }

    /// The stored date `stored` made as exact as `precision`, what isn't known from today.
    pub fn date_with_precision(stored: &str, precision: Precision) -> String {
        let today = jiff::tz::TimeZone::system().to_datetime(jiff::Timestamp::now()).date();
        DocumentDate::from_stored(stored).with_precision(precision, today).stored()
    }
}

impl From<Suggestion> for DetailsSuggestionView {
    fn from(s: Suggestion) -> Self {
        Self { description: s.description, keywords: s.keywords, author: s.author, date: s.date, language: s.language }
    }
}

impl From<DetailsSuggestionView> for Suggestion {
    fn from(s: DetailsSuggestionView) -> Self {
        Self { description: s.description, keywords: s.keywords, author: s.author, date: s.date, language: s.language }
    }
}
