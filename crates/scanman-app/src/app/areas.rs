//! Image areas on a page's scan: drawn, moved, fitted to a photo's corners and removed, each
//! undone and redone in one step (Edit > Undo names it). Claude's text put in place of a
//! page's (Improve with AI) is undone the same way, with the areas it brought.

use std::path::PathBuf;

use scanman_core::DocumentSet;
use scanman_core::geometry::{PageRect, Quad};
use scanman_core::model::{Figure, IssueKind};
use uuid::Uuid;

use super::history::Step;
use super::{App, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::{AreaAction, Undoable};

/// A page's areas and the text their tags are in, and what Improve with AI marks with it.
#[derive(Debug, Clone, PartialEq)]
pub(super) struct PageAreas {
    figures: Vec<Figure>,
    dismissed: Vec<Figure>,
    edited_text: Option<String>,
    typed: bool,
    improved: bool,
    /// Its hard-to-read warning is dismissed.
    hard_to_read_dismissed: bool,
}

/// An area change (or Claude's text put in): the page before and after it. Undo (and Redo)
/// puts the text back only if it's still as the change (or Undo) left it, so nothing typed
/// after is lost.
pub(super) struct Change {
    pub action: Undoable,
    page: Uuid,
    before: PageAreas,
    after: PageAreas,
}

impl State {
    pub(super) fn areas(&self, set: &str, page: Uuid) -> AppResult<PageAreas> {
        let (_, p) = self.page(set, page)?;
        Ok(PageAreas {
            figures: p.figures.clone(),
            dismissed: p.dismissed_figures.clone(),
            edited_text: p.edited_text.clone(),
            typed: p.typed,
            improved: p.improved,
            hard_to_read_dismissed: p.check.as_ref().is_some_and(|c| c.is_kind_dismissed(IssueKind::HardToRead)),
        })
    }

    /// Records page `page`'s change from `before` to how it is now, as one step to undo.
    /// Whether its text changed.
    pub(super) fn record_page_change(
        &mut self,
        set: &str,
        page: Uuid,
        action: Undoable,
        before: PageAreas,
    ) -> AppResult<bool> {
        let after = self.areas(set, page)?;
        let text_changed = before.edited_text != after.edited_text;
        if before != after {
            self.record(set, Step::Area(Box::new(Change { action, page, before, after })));
        }
        Ok(text_changed)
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
        let document_changed = state.record_page_change(set, page, Undoable::Area(action), before)?;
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

    /// A new area drawn on page `page`'s scan; its tag goes into the page's text. `tag`: an
    /// image tag in the text without an area, which gets this one. Returns the area's id.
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
}

impl Change {
    /// The page it changed.
    pub(super) fn page(&self) -> Uuid {
        self.page
    }

    /// Undoes the change, or (`forward`) does it again. The page and whether the document
    /// text changed; `None` if the page is gone or its areas aren't as the change (or Undo)
    /// left them: they were placed for another image or page area since.
    pub(super) fn apply(&self, state: &mut State, set: &str, forward: bool) -> AppResult<Option<(Uuid, bool)>> {
        let (from, to) = if forward { (&self.before, &self.after) } else { (&self.after, &self.before) };
        let Ok(now) = state.areas(set, self.page) else { return Ok(None) };
        if now.figures != from.figures || now.dismissed != from.dismissed {
            return Ok(None);
        }
        let s = state.set_mut(set)?;
        s.update_page(self.page, |p| {
            p.figures = to.figures.clone();
            p.dismissed_figures = to.dismissed.clone();
            if now.edited_text == from.edited_text {
                p.edited_text = to.edited_text.clone();
                p.typed = to.typed;
                p.improved = to.improved;
                // Only if the change dismissed it: one dismissed by hand since stays so.
                if from.hard_to_read_dismissed != to.hard_to_read_dismissed
                    && let Some(check) = &mut p.check
                {
                    check.set_kind_dismissed(IssueKind::HardToRead, to.hard_to_read_dismissed);
                }
            }
        })?;
        let document_changed = now.edited_text == from.edited_text && from.edited_text != to.edited_text;
        s.save()?;
        Ok(Some((self.page, document_changed)))
    }
}
