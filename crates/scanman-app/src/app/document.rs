//! Finishing: the stage a set is in, combining its pages into one document text, typing in
//! it, and the whole-document changes (Combine Again, Add to / Remove from Document, Reorder
//! Document, a page's section filled), each undone in one step.

use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use scanman_core::DocumentSet;
use scanman_core::autosave::Autosave;
use scanman_core::document_text::{self, CombinedDocument};
use scanman_core::geometry::{PageRect, Quad};
use scanman_core::line_joining::{self, HyphenPreference};
use scanman_core::stage::SetStage;
use uuid::Uuid;

use super::{App, Draft, Job, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::{BoundaryCheck, DocumentAction, DocumentView, FigureRef, ScanPlace};

/// A whole-document change and the document before it.
pub(super) struct Undo {
    pub action: DocumentAction,
    before: CombinedDocument,
}

/// Undo goes back this many whole-document changes.
const UNDO_LIMIT: usize = 20;

/// The page's area and an image area's corners, in short: changes when the picture does.
fn figure_key(rect: PageRect, quad: &Quad) -> String {
    let numbers = [rect.x, rect.y, rect.width, rect.height, rect.angle]
        .into_iter()
        .chain(quad.points().into_iter().flat_map(|p| [p.x, p.y]));
    numbers.map(|v| format!("{:.0}", v * 1e5)).collect::<Vec<_>>().join(",")
}

/// Image areas' pictures kept for the preview.
const FIGURE_IMAGES: usize = 80;

fn not_combined(set: &str) -> AppError {
    AppError::new(ErrorCode::NotCombined, set)
}

/// Where a combined page's new text comes from, to replace its section of the document text
/// when it arrives.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Refresh {
    /// Read Again, or a rescan being read.
    Reading,
    /// Improve with AI.
    Ai,
}

/// A page whose new text goes into the document: from where, as which undoable change, and
/// the page's text before (to tell whether a paragraph ran across its start).
pub(super) struct Pending {
    kind: Refresh,
    action: DocumentAction,
    before: String,
}

impl State {
    /// After combining, page `job`'s next text from `kind` replaces its section of the
    /// document text (if it has one).
    pub(super) fn expect_refresh(&mut self, job: &Job, kind: Refresh, action: DocumentAction) {
        let Ok((s, p)) = self.page(&job.set, job.page) else { return };
        let in_document = s.document().is_some_and(|d| d.page_ids.contains(&job.page));
        if in_document {
            let before = p.text();
            self.document_refreshes.insert(job.clone(), Pending { kind, action, before });
        }
    }

    /// Page `job`'s new text from `kind` arrived (it's the page's text now): into its section
    /// of the document, as asked. True if the document changed.
    pub(super) fn refresh_document(&mut self, job: &Job, kind: Refresh) -> Result<bool, AppError> {
        if self.document_refreshes.get(job).is_none_or(|p| p.kind != kind) {
            return Ok(false);
        }
        let pending = self.document_refreshes.remove(job).expect("found above");
        let joining = self.joining(&job.set)?;
        let s = self.set_mut(&job.set)?;
        let Some(doc) = s.document().cloned() else { return Ok(false) };
        let Some(number) = doc.page_ids.iter().position(|p| *p == job.page).map(|i| i + 1) else { return Ok(false) };
        let crossing = number > 1
            && s.document_sections()
                .get(&doc.page_ids[number - 2])
                .is_some_and(|previous| document_text::paragraph_continues_from_previous(&pending.before, previous));
        let text = s
            .page(job.page)
            .map(|p| line_joining::join_with(&p.text(), &mut *joining.preference()))
            .unwrap_or_default();
        let Some(after) = s.replacing_section(job.page, &text).filter(|a| *a != doc) else { return Ok(false) };
        let boundary = crossing.then(|| document_text::boundary_range(number, &after.text)).flatten();
        s.set_document(Some(after))?;
        self.document_drafts.remove(&job.set);
        self.push_undo(&job.set, pending.action, doc);
        if let Some(range) = boundary {
            let n = self.boundary.get(&job.set).map_or(1, |b| b.n + 1);
            self.boundary
                .insert(job.set.clone(), BoundaryCheck { page: number, from: range.start, to: range.end(), n });
        }
        Ok(true)
    }

    /// A page's new text won't come (failed, cancelled): its section stays.
    pub(super) fn drop_refresh(&mut self, job: &Job) {
        self.document_refreshes.remove(job);
    }

    fn push_undo(&mut self, set: &str, action: DocumentAction, before: CombinedDocument) {
        let undo = self.document_undo.entry(set.to_owned()).or_default();
        undo.push(Undo { action, before });
        if undo.len() > UNDO_LIMIT {
            undo.remove(0);
        }
    }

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
        let joining = state.joining(set)?;
        let s = state.set_mut(set)?;
        let combine = SetStage::needs_combining(stage, s.is_combined());
        if combine {
            let doc = s.combined_pages(&mut *joining.preference());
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
            figures: s
                .pages()
                .iter()
                .flat_map(|p| {
                    p.figures.iter().map(|f| FigureRef {
                        id: f.id.clone(),
                        page: p.id,
                        version: p.image_version,
                        key: figure_key(p.page_rect(), &f.quad),
                    })
                })
                .collect(),
        })
    }

    /// Where each block of the document text `text` starts on its page's scan, for the scan
    /// to follow the text as it scrolls (`scanman_core::scan_places`).
    pub fn scan_places(&self, set: &str, text: &str) -> AppResult<Vec<ScanPlace>> {
        let state = self.lock();
        let s = state.set(set)?;
        let doc = s.document().ok_or_else(|| not_combined(set))?;
        let pages: Vec<Option<&scanman_core::Page>> =
            doc.page_ids.iter().map(|id| s.pages().iter().find(|p| p.id == *id)).collect();
        let blocks = scanman_core::scan_places::blocks(text);
        let mut scans: HashMap<usize, scanman_core::scan_places::ScanText> = HashMap::new();
        Ok(blocks
            .into_iter()
            .map(|b| {
                let page = pages.get(b.page.wrapping_sub(1)).copied().flatten();
                let y = if b.marker {
                    0.0
                } else if let Some(rect) = page
                    .and_then(|p| b.figure.as_ref().and_then(|id| p.figures.iter().find(|f| &f.id == id)))
                    .map(|f| f.quad.bounding_box())
                {
                    rect.min_y().clamp(0.0, 1.0)
                } else {
                    let lines = page.and_then(|p| p.ocr_lines.as_deref()).unwrap_or_default();
                    scans
                        .entry(b.page)
                        .or_insert_with(|| scanman_core::scan_places::ScanText::new(lines))
                        .y(&b.snippet, b.fraction)
                };
                ScanPlace { line: b.line, page: b.page, marker: b.marker, y }
            })
            .collect())
    }

    /// `text` (the document's, or a page's) rendered for the preview, with the set's image
    /// areas.
    pub fn preview(&self, set: &str, text: &str) -> AppResult<String> {
        let figures: std::collections::HashSet<String> = {
            let state = self.lock();
            state.set(set)?.pages().iter().flat_map(|p| p.figures.iter().map(|f| f.id.clone())).collect()
        };
        Ok(scanman_export::preview::preview_html(text, |id| figures.contains(id)))
    }

    /// Image area `id` of page `page`, straightened, at most `size` pixels on its longest
    /// side, as a JPEG; cached.
    pub fn figure_image(&self, set: &str, page: Uuid, id: &str, size: u32) -> AppResult<Arc<Vec<u8>>> {
        let (path, rect, quad, version) = {
            let state = self.lock();
            let (s, p) = state.page(set, page)?;
            let figure = p.figures.iter().find(|f| f.id == id).ok_or_else(|| AppError::new(ErrorCode::NoPage, id))?;
            (s.image_path(p), p.page_rect(), figure.quad, p.image_version)
        };
        let key = format!("{page}/{version}/{id}/{size}/{}", figure_key(rect, &quad));
        {
            let mut cache = self.shared.figure_images.lock().unwrap();
            if let Some(at) = cache.iter().position(|(k, _)| *k == key) {
                let entry = cache.remove(at).unwrap();
                let bytes = entry.1.clone();
                cache.push_front(entry);
                return Ok(bytes);
            }
        }
        let failed = |e: scanman_image::Error| AppError::new(ErrorCode::ImageFailed, e);
        let page_image = scanman_image::straighten(&scanman_image::load(&path).map_err(failed)?, rect);
        let picture = scanman_image::figure_image(&page_image, &quad);
        let jpeg = Arc::new(scanman_image::thumbnail::thumbnail_jpeg(&picture, size, &path).map_err(failed)?);
        let mut cache = self.shared.figure_images.lock().unwrap();
        cache.push_front((key, jpeg.clone()));
        cache.truncate(FIGURE_IMAGES);
        Ok(jpeg)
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
        self.change_document(set, DocumentAction::CombineAgain, |s, p| Some(s.combined_pages(p)))
    }

    /// Adds the pages added after combining, each after the page before it.
    pub fn add_to_document(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::AddToDocument, DocumentSet::adding_new_pages)
    }

    /// Takes the removed pages' sections out of the document text.
    pub fn remove_from_document(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::RemoveFromDocument, |s, _| s.removing_removed_pages())
    }

    /// Puts the document's sections in the pages' order.
    pub fn reorder_document(&self, set: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::ReorderDocument, |s, _| s.reordering_to_page_order())
    }

    /// Replaces page `page`'s section of the document text (its gaps filled).
    pub fn set_document_section(&self, set: &str, page: Uuid, text: &str) -> AppResult<()> {
        self.change_document(set, DocumentAction::FillGaps, |s, _| s.replacing_section(page, text))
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
        change: impl FnOnce(&DocumentSet, &mut dyn HyphenPreference) -> Option<CombinedDocument>,
    ) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let joining = state.joining(set)?;
        let s = state.set_mut(set)?;
        let before = s.document().cloned().ok_or_else(|| not_combined(set))?;
        let Some(after) = change(s, &mut *joining.preference()).filter(|after| *after != before) else { return Ok(()) };
        s.set_document(Some(after))?;
        state.push_undo(set, action, before);
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
        self.emit(Event::Document { set: set.to_owned() });
        Ok(())
    }
}
