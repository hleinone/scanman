//! Finishing: the stage a set is in, combining its pages into one document text, typing in
//! it, and the whole-document changes (Combine Again, Add to / Remove from Document, Reorder
//! Document, a page's section filled), each undone in one step.

use std::time::Duration;

use scanman_core::DocumentSet;
use scanman_core::autosave::Autosave;
use scanman_core::document_text::{self, CombinedDocument};
use scanman_core::stage::SetStage;
use uuid::Uuid;

use super::{App, Draft, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::{DocumentAction, DocumentView};

/// A whole-document change and the document before it.
pub(super) struct Undo {
    pub action: DocumentAction,
    before: CombinedDocument,
}

/// Undo goes back this many whole-document changes.
const UNDO_LIMIT: usize = 20;

fn not_combined(set: &str) -> AppError {
    AppError::new(ErrorCode::NotCombined, set)
}

impl State {
    /// The document text as the editor has it: typing not saved yet, else the saved text.
    fn document_text<'a>(&'a self, set: &str, saved: &'a CombinedDocument) -> &'a str {
        self.document_drafts.get(set).map_or(saved.text.as_str(), |d| d.text.as_str())
    }

    /// Page `page`'s section of the document text, once combined and if it's in the
    /// document (empty if its marker was deleted: its text is then in the page before it).
    pub(super) fn document_section(&self, set: &str, page: Uuid) -> Option<String> {
        let doc = self.set(set).ok()?.document()?;
        if !doc.page_ids.contains(&page) {
            return None;
        }
        let mut sections = document_text::page_sections(self.document_text(set, doc), &doc.page_ids);
        Some(sections.remove(&page).unwrap_or_default())
    }
}

impl App {
    /// Switches the set to `stage`, kept for the next time it's opened. Entering Finishing
    /// for the first time combines the pages (the UI asks first).
    pub fn set_stage(&self, set: &str, stage: SetStage) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let s = state.set_mut(set)?;
        let combine = SetStage::needs_combining(stage, s.is_combined());
        if combine {
            let doc = s.combined_pages();
            s.set_document(Some(doc))?;
        }
        state.settings.stages.insert(set.to_owned(), stage);
        self.save_settings(&state.settings);
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
        if combine {
            self.emit(Event::Document { set: set.to_owned() });
        }
        Ok(())
    }

    /// The combined document, with typing not saved yet.
    pub fn document(&self, set: &str) -> AppResult<DocumentView> {
        let state = self.lock();
        let s = state.set(set)?;
        let doc = s.document().ok_or_else(|| not_combined(set))?;
        Ok(DocumentView {
            text: state.document_text(set, doc).to_owned(),
            pages: doc.page_ids.clone(),
            figures: s.pages().iter().flat_map(|p| p.figures.iter().map(|f| f.id.clone())).collect(),
        })
    }

    /// Text typed in the document editor, saved shortly after typing stops (`tick`) or when
    /// the set is left (`flush_drafts`). Typing ends what Undo could take back.
    pub fn edit_document_text(&self, set: &str, text: String) -> AppResult<()> {
        let now = self.shared.epoch.elapsed();
        let mut state = self.lock();
        if !state.set(set)?.is_combined() {
            return Err(not_combined(set));
        }
        let draft = state
            .document_drafts
            .entry(set.to_owned())
            .or_insert_with(|| Draft { text: String::new(), autosave: Autosave::default() });
        draft.text = text;
        draft.autosave.changed(now);
        let had_undo = state.document_undo.remove(set).is_some_and(|u| !u.is_empty());
        drop(state);
        if had_undo {
            self.emit(Event::Set { set: set.to_owned() });
        }
        Ok(())
    }

    /// Saves typed document text whose time has come (all of it with `now` `None`).
    pub(super) fn save_document_drafts(&self, state: &mut State, now: Option<Duration>) {
        let due: Vec<String> = state
            .document_drafts
            .iter()
            .filter(|(_, d)| now.is_none_or(|now| d.autosave.is_due(now)))
            .map(|(set, _)| set.clone())
            .collect();
        for set in due {
            let Some(draft) = state.document_drafts.remove(&set) else { continue };
            let Ok(s) = state.set_mut(&set) else { continue };
            let Some(doc) = s.document() else { continue };
            if doc.text == draft.text {
                continue;
            }
            let changed = CombinedDocument { text: draft.text, page_ids: doc.page_ids.clone() };
            if let Err(e) = s.set_document(Some(changed)) {
                self.emit(Event::Error(AppError::from(e)));
            }
        }
    }

    /// Combines the pages again, replacing the document text and every edit in it (the UI
    /// asks first); Undo brings the old text back.
    pub fn combine_again(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::CombineAgain, |s| Some(s.combined_pages()))
    }

    /// Adds the pages added after combining, each after the page before it.
    pub fn add_to_document(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::AddToDocument, DocumentSet::adding_new_pages)
    }

    /// Takes the removed pages' sections out of the document text.
    pub fn remove_from_document(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::RemoveFromDocument, DocumentSet::removing_removed_pages)
    }

    /// Puts the document's sections in the pages' order.
    pub fn reorder_document(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::ReorderDocument, DocumentSet::reordering_to_page_order)
    }

    /// Replaces page `page`'s section of the document text (its gaps filled).
    pub fn set_document_section(&self, set: &str, page: Uuid, text: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::FillGaps, |s| s.replacing_section(page, text))
    }

    /// Undoes the last whole-document change.
    pub fn undo_document(&self, set: &str) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let Some(undo) = state.document_undo.get_mut(set).and_then(Vec::pop) else { return Ok(()) };
        state.set_mut(set)?.set_document(Some(undo.before))?;
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
        self.emit(Event::Document { set: set.to_owned() });
        Ok(())
    }

    /// Saves what's typed, then changes the document with `change` (nothing when it gives
    /// `None`), keeping the document before it for Undo.
    fn change_document(
        &self,
        set: &str,
        action: DocumentAction,
        change: impl FnOnce(&DocumentSet) -> Option<CombinedDocument>,
    ) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let s = state.set_mut(set)?;
        let before = s.document().cloned().ok_or_else(|| not_combined(set))?;
        let Some(after) = change(s).filter(|after| *after != before) else { return Ok(()) };
        s.set_document(Some(after))?;
        let undo = state.document_undo.entry(set.to_owned()).or_default();
        undo.push(Undo { action, before });
        if undo.len() > UNDO_LIMIT {
            undo.remove(0);
        }
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
        self.emit(Event::Document { set: set.to_owned() });
        Ok(())
    }
}
