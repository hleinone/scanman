//! Image areas on a page's scan: drawn, moved, fitted to a photo's corners and removed, each
//! undone in one step (the Undo button names it).

use std::path::PathBuf;

use scanman_core::DocumentSet;
use scanman_core::document_text::CombinedDocument;
use scanman_core::geometry::{PageRect, Quad};
use scanman_core::model::Figure;
use uuid::Uuid;

use super::{App, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::AreaAction;

/// How many area changes can be undone, per set.
const UNDO_LIMIT: usize = 20;

/// A page's areas and the texts their tags are in.
#[derive(Debug, Clone, PartialEq)]
struct PageAreas {
    figures: Vec<Figure>,
    dismissed: Vec<Figure>,
    edited_text: Option<String>,
    ai_text: Option<String>,
    document: Option<CombinedDocument>,
}

/// An area change: the page before and after it. Undo puts each text back only if it's still
/// as the change left it, so nothing typed after is lost.
pub(super) struct Undo {
    pub action: AreaAction,
    page: Uuid,
    before: PageAreas,
    after: PageAreas,
}

impl State {
    fn areas(&self, set: &str, page: Uuid) -> AppResult<PageAreas> {
        let (s, p) = self.page(set, page)?;
        Ok(PageAreas {
            figures: p.figures.clone(),
            dismissed: p.dismissed_figures.clone(),
            edited_text: p.edited_text.clone(),
            ai_text: p.ai_text.clone(),
            document: s.document().cloned(),
        })
    }
}

impl App {
    /// The image and the page's area on it, for work done without the lock.
    fn page_area_image(&self, set: &str, page: Uuid) -> AppResult<(PathBuf, PageRect)> {
        let state = self.lock();
        let (s, p) = state.page(set, page)?;
        Ok((s.image_path(p), p.page_rect()))
    }

    /// Changes page `page`'s areas with `change`, as one step that can be undone.
    fn change_areas<T>(
        &self,
        set: &str,
        page: Uuid,
        action: AreaAction,
        change: impl FnOnce(&mut DocumentSet) -> scanman_core::Result<T>,
    ) -> AppResult<T> {
        self.flush_drafts();
        let mut state = self.lock();
        let before = state.areas(set, page)?;
        let result = change(state.set_mut(set)?)?;
        let after = state.areas(set, page)?;
        let document_changed = before.document != after.document;
        if document_changed {
            // Like typing: the whole-document changes before this one can't be undone now.
            state.document_undo.remove(set);
        }
        if before != after {
            let undo = state.area_undo.entry(set.to_owned()).or_default();
            undo.push(Undo { action, page, before, after });
            if undo.len() > UNDO_LIMIT {
                undo.remove(0);
            }
        }
        drop(state);
        self.areas_changed(set, page, document_changed);
        Ok(result)
    }

    fn areas_changed(&self, set: &str, page: Uuid, document_changed: bool) {
        self.emit(Event::Page { set: set.to_owned(), page });
        if document_changed {
            self.emit(Event::Document { set: set.to_owned() });
        }
        self.emit(Event::Set { set: set.to_owned() });
    }

    /// A new area drawn on page `page`'s scan; its tag goes into the text that's edited
    /// (after combining, the page's section of the document text). `tag`: an image tag in the
    /// document text without an area, which gets this one. Returns the area's id.
    pub fn add_figure(
        &self,
        set: &str,
        page: Uuid,
        quad: Quad,
        tag: Option<String>,
        caption: &str,
    ) -> AppResult<String> {
        // Without the rows a tag goes by the recognized lines alone.
        let rows = self.page_rows(set, page).unwrap_or_default();
        self.change_areas(set, page, AreaAction::Add, |s| s.add_figure(page, quad, tag.as_deref(), caption, &rows))
    }

    /// An area's corners moved.
    pub fn update_figure(&self, set: &str, page: Uuid, id: &str, quad: Quad) -> AppResult<()> {
        self.change_areas(set, page, AreaAction::Change, |s| s.update_figure(page, id, quad))
    }

    /// Removes an area and its image tags.
    pub fn remove_figure(&self, set: &str, page: Uuid, id: &str) -> AppResult<()> {
        self.change_areas(set, page, AreaAction::Remove, |s| s.remove_figure(page, id))
    }

    /// Fit to Photo Corners: the area's corners on the photo (or card) found there. False when
    /// none is found near it (the area stays).
    pub fn fit_figure(&self, set: &str, page: Uuid, id: &str) -> AppResult<bool> {
        let (path, rect) = self.page_area_image(set, page)?;
        let near = {
            let state = self.lock();
            let (_, p) = state.page(set, page)?;
            p.figures.iter().find(|f| f.id == id).map(|f| f.quad).ok_or_else(|| AppError::new(ErrorCode::NoArea, id))?
        };
        let failed = |e: scanman_image::Error| AppError::new(ErrorCode::ImageFailed, e);
        let image = scanman_image::straighten(&scanman_image::load(&path).map_err(failed)?, rect);
        let Some(quad) = scanman_image::photo_quad(&image, &near) else { return Ok(false) };
        self.change_areas(set, page, AreaAction::Fit, |s| s.update_figure(page, id, quad))?;
        Ok(true)
    }

    /// Takes the last area change back.
    pub fn undo_area(&self, set: &str) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let Some(undo) = state.area_undo.get_mut(set).and_then(Vec::pop) else { return Ok(()) };
        let now = state.areas(set, undo.page)?;
        let s = state.set_mut(set)?;
        let (before, after) = (undo.before, undo.after);
        s.update_page(undo.page, |p| {
            p.figures = before.figures;
            p.dismissed_figures = before.dismissed;
            if now.edited_text == after.edited_text {
                p.edited_text = before.edited_text;
            }
            if now.ai_text == after.ai_text {
                p.ai_text = before.ai_text;
            }
        })?;
        let document_changed = now.document == after.document && before.document != after.document;
        if document_changed {
            s.set_document(before.document)?;
        }
        s.save()?;
        drop(state);
        self.areas_changed(set, undo.page, document_changed);
        Ok(())
    }
}
