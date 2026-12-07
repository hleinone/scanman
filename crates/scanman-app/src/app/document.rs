//! The set's one document: its pages' texts in order, each after a page marker line, edited
//! in one editor; what's typed goes back to the pages it was typed in. Between two pages the
//! paragraph continues or breaks (`scanman_core::page_breaks`), set on a marker or for
//! selected pages, undone and redone in one step.

use std::collections::HashMap;
use std::sync::Arc;

use scanman_core::document_text;
use scanman_core::geometry::{PageRect, Quad};
use scanman_core::model::BreakSetting;
use uuid::Uuid;

use super::history::Step;
use super::{App, Job, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::{BreakAction, DocumentView, FigureRef, ScanPlace};

/// Page breaks set or cleared in one step: each page's setting before and after.
pub(super) struct BreakChange {
    pub action: BreakAction,
    pages: Vec<(Uuid, Option<BreakSetting>, Option<BreakSetting>)>,
}

impl BreakChange {
    /// Undoes the change, or (`forward`) does it again. False if a page's break isn't as the
    /// change (or Undo) left it.
    pub(super) fn apply(&self, state: &mut State, set: &str, forward: bool) -> AppResult<bool> {
        let s = state.set_mut(set)?;
        let fits = self.pages.iter().all(|(id, before, after)| {
            s.page(*id).is_some_and(|p| p.break_before == if forward { *before } else { *after })
        });
        if !fits {
            return Ok(false);
        }
        for (id, before, after) in &self.pages {
            let to = if forward { *after } else { *before };
            s.update_page(*id, |p| p.break_before = to)?;
        }
        s.save()?;
        Ok(true)
    }
}

/// The page's area and an image area's corners, in short: changes when the picture does.
fn figure_key(rect: PageRect, quad: &Quad) -> String {
    let numbers = [rect.x, rect.y, rect.width, rect.height, rect.angle]
        .into_iter()
        .chain(quad.points().into_iter().flat_map(|p| [p.x, p.y]));
    numbers.map(|v| format!("{:.0}", v * 1e5)).collect::<Vec<_>>().join(",")
}

/// Image areas' pictures kept for the preview.
const FIGURE_IMAGES: usize = 80;

/// The pages' texts and breaks of a document, to be joined outside the lock.
pub(super) struct ToJoin {
    texts: Vec<String>,
    continues: Vec<bool>,
    joining: super::spelling::Joining,
}

impl ToJoin {
    /// The pages' texts joined into paragraphs across the breaks that continue.
    pub(super) fn join(self) -> String {
        scanman_core::page_breaks::joined(&self.texts, &self.continues, &mut *self.joining.preference())
    }
}

impl State {
    /// Page `page`'s text as the editors have it: typing not saved yet, else the saved text.
    pub(super) fn page_text(&self, set: &str, page: Uuid) -> AppResult<String> {
        let (_, p) = self.page(set, page)?;
        let job = Job { set: set.to_owned(), page };
        Ok(self.drafts.get(&job).map_or_else(|| p.text(), |d| d.text.clone()))
    }

    /// The pages' texts in order, as the editors have them.
    pub(super) fn page_texts(&self, set: &str) -> AppResult<Vec<String>> {
        let s = self.set(set)?;
        s.pages().iter().map(|p| self.page_text(set, p.id)).collect()
    }

    /// What it takes to make the document as the exports that make new text and the preview
    /// have it. The joining itself may ask the spelling helper, so it's done with
    /// `ToJoin::join` after the lock is let go.
    pub(super) fn join_parts(&mut self, set: &str) -> AppResult<ToJoin> {
        let texts = self.page_texts(set)?;
        let continues = self.set(set)?.page_breaks(&texts).iter().map(|b| b.continues).collect();
        let joining = self.joining(set)?;
        Ok(ToJoin { texts, continues, joining })
    }
}

impl App {
    /// The document: the pages' texts with typing not saved yet, and the breaks between them.
    pub fn document(&self, set: &str) -> AppResult<DocumentView> {
        let state = self.lock();
        let s = state.set(set)?;
        let texts = state.page_texts(set)?;
        Ok(DocumentView {
            text: document_text::line_by_line(&texts),
            pages: s.pages().iter().map(|p| p.id).collect(),
            breaks: s.page_breaks(&texts),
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

    /// Text typed in the document: each page's part of it (between its markers) becomes
    /// typing on that page, saved shortly after typing stops. `pages` are the pages the
    /// editor's markers are of, in order: the text is of them even if pages moved since.
    pub fn edit_document_text(&self, set: &str, text: &str, pages: &[Uuid]) -> AppResult<()> {
        let sections = document_text::split_pages(text, pages);
        for (page, section) in sections {
            let current = {
                let state = self.lock();
                match state.page_text(set, page) {
                    Ok(t) => t,
                    // Removed meanwhile.
                    Err(_) => continue,
                }
            };
            if section != current {
                self.edit_page_text(set, page, section)?;
            }
        }
        Ok(())
    }

    /// Where each block of the document text `text` starts on its page's scan, for the scan
    /// to follow the text as it scrolls (`scanman_core::scan_places`).
    pub fn scan_places(&self, set: &str, text: &str) -> AppResult<Vec<ScanPlace>> {
        let state = self.lock();
        let s = state.set(set)?;
        let pages: Vec<&scanman_core::Page> = s.pages().iter().collect();
        let blocks = scanman_core::scan_places::blocks(text);
        let mut scans: HashMap<usize, scanman_core::scan_places::ScanText> = HashMap::new();
        Ok(blocks
            .into_iter()
            .map(|b| {
                let page = pages.get(b.page.wrapping_sub(1)).copied();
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

    /// The document as it will be exported (its lines joined into paragraphs across the
    /// breaks that continue), rendered for the preview with the set's image areas.
    pub fn preview(&self, set: &str) -> AppResult<String> {
        let (text, figures) = {
            let mut state = self.lock();
            let figures: std::collections::HashSet<String> =
                state.set(set)?.pages().iter().flat_map(|p| p.figures.iter().map(|f| f.id.clone())).collect();
            (state.join_parts(set)?, figures)
        };
        let text = text.join();
        Ok(scanman_export::preview::preview_html(&text, |id| figures.contains(id)))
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

    /// Sets the break before page `page` (from a marker): the paragraph continues across it,
    /// or the pages break there.
    pub fn set_page_break(&self, set: &str, page: Uuid, continues: bool) -> AppResult<()> {
        let action = if continues { BreakAction::Join } else { BreakAction::Keep };
        self.change_breaks(set, action, &[page], Some(continues))
    }

    /// Join Paragraphs Across Pages (`continues`) or Keep Page Breaks for the selected
    /// `pages`: the breaks between them, or with one page, the break before it.
    pub fn set_page_breaks(&self, set: &str, pages: &[Uuid], continues: bool) -> AppResult<()> {
        let targets: Vec<Uuid> = {
            let state = self.lock();
            let s = state.set(set)?;
            let order: Vec<Uuid> = s.pages().iter().map(|p| p.id).collect();
            if pages.len() == 1 {
                pages.to_vec()
            } else {
                // A page whose page before is selected too.
                (1..order.len())
                    .filter(|&i| pages.contains(&order[i]) && pages.contains(&order[i - 1]))
                    .map(|i| order[i])
                    .collect()
            }
        };
        let action = if continues { BreakAction::Join } else { BreakAction::Keep };
        self.change_breaks(set, action, &targets, Some(continues))
    }

    /// Sets the breaks before `pages` (the first page has none), as one step to undo.
    fn change_breaks(&self, set: &str, action: BreakAction, pages: &[Uuid], continues: Option<bool>) -> AppResult<()> {
        let mut state = self.lock();
        let s = state.set_mut(set)?;
        let mut changed = Vec::new();
        for &page in pages {
            let before = s.page(page).ok_or_else(|| AppError::new(ErrorCode::NoPage, page))?.break_before;
            s.set_break_before(page, continues)?;
            let after = s.page(page).and_then(|p| p.break_before);
            if after != before {
                changed.push((page, before, after));
            }
        }
        if changed.is_empty() {
            return Ok(());
        }
        state.record(set, Step::Breaks(BreakChange { action, pages: changed }));
        drop(state);
        self.emit(Event::Document { set: set.to_owned() });
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }
}
