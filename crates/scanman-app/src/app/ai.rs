//! AI assist: the API key (kept in the keyring, read once) and its test. Nothing is sent to
//! the API unless the user presses a button that says so.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use scanman_ai::{AiError, Transcription, transcribe};
use scanman_core::geometry::{PageRect, Rect};
use scanman_core::set::FoundFigure;
use uuid::Uuid;

use super::{App, Job, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::AiKeyView;

impl App {
    /// Whether a key is saved, and whether the Swift version's can be taken over. Reads no
    /// secret, so the system asks no permission.
    pub fn ai_key(&self) -> AiKeyView {
        let saved = self.shared.key.lock().unwrap().as_ref().map_or_else(|| self.shared.keys.exists(), Option::is_some);
        AiKeyView { saved, legacy: !saved && self.shared.keys.legacy_exists() }
    }

    /// The saved key, read from the keyring the first time.
    pub(crate) fn key(&self) -> Result<String, AiError> {
        let mut cached = self.shared.key.lock().unwrap();
        if cached.is_none() {
            *cached = Some(self.shared.keys.get()?);
        }
        cached.clone().flatten().ok_or(AiError::NoKey)
    }

    /// Saves `key` (trimmed) in the keyring, replacing any earlier one.
    pub fn save_ai_key(&self, key: &str) -> AppResult<()> {
        let key = key.trim();
        if key.is_empty() {
            return Err(AiError::NoKey.into());
        }
        self.shared.keys.set(key)?;
        *self.shared.key.lock().unwrap() = Some(Some(key.to_owned()));
        Ok(())
    }

    pub fn remove_ai_key(&self) -> AppResult<()> {
        self.shared.keys.delete()?;
        *self.shared.key.lock().unwrap() = Some(None);
        Ok(())
    }

    /// Takes over the Swift version's key (the system may ask the user's permission).
    pub fn use_legacy_ai_key(&self) -> AppResult<()> {
        let key = self.shared.keys.legacy()?.ok_or(AiError::NoKey)?;
        self.save_ai_key(&key)
    }

    /// Checks `draft` (a key typed but not saved), or else the saved key, with a request that
    /// generates nothing. Blocks until the API answers.
    pub fn test_ai_key(&self, draft: Option<&str>) -> AppResult<()> {
        let key = match draft.map(str::trim).filter(|d| !d.is_empty()) {
            Some(draft) => draft.to_owned(),
            None => self.key()?,
        };
        Ok(self.shared.claude.test_key(&key)?)
    }
}

/// A page Claude is reading.
pub(super) struct Improving {
    /// Characters written so far.
    pub chars: usize,
    cancel: Arc<AtomicBool>,
}

impl Improving {
    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }
}

/// Progress is told to the UI at most this often.
const PROGRESS_EVERY: Duration = Duration::from_millis(250);

impl App {
    /// Sends the page's image (its straightened page area) and its current text to Claude to
    /// be read again; the answer becomes the page's AI text, to compare and maybe use. Only
    /// ever called from a button press. Returns once it has started.
    pub fn improve_with_ai(&self, set: &str, page: Uuid) -> AppResult<()> {
        let key = self.key()?;
        let job = Job { set: set.to_owned(), page };
        let mut state = self.lock();
        let (s, p) = state.page(set, page)?;
        if s.is_image_missing(page) {
            return Err(AppError::new(ErrorCode::ImageFailed, "the page's image is missing"));
        }
        if state.improving.contains_key(&job) {
            return Ok(());
        }
        let path = s.image_path(p);
        let version = p.image_version;
        let rect = p.page_rect();
        let language = match (s.text_language(), &p.detected_language) {
            (language, Some(detected)) if language.is_detect() => detected.to_string(),
            (language, _) => language.to_string(),
        };
        let draft = state.drafts.get(&job).map(|d| d.text.clone()).unwrap_or_else(|| p.text());
        let cancel = Arc::new(AtomicBool::new(false));
        state.improving.insert(job.clone(), Improving { chars: 0, cancel: cancel.clone() });
        drop(state);
        self.emit(Event::Page { set: set.to_owned(), page });
        self.emit(Event::Set { set: set.to_owned() });

        let app = self.clone();
        std::thread::spawn(move || {
            let outcome = (|| {
                let image = scanman_image::load(&path).map_err(|e| AiError::Image(e.to_string()))?;
                let jpeg = transcribe::jpeg(&scanman_image::straighten(&image, rect))?;
                drop(image);
                let mut told: Option<Instant> = None;
                app.shared.claude.transcribe(&key, &jpeg, &draft, &language, &cancel, |chars| {
                    if told.is_none_or(|t| t.elapsed() >= PROGRESS_EVERY) {
                        told = Some(Instant::now());
                        app.progress(&cancel, chars);
                    }
                })
            })();
            app.finish_improving(&cancel, version, rect, outcome);
        });
        Ok(())
    }

    /// The job whose cancel flag is `cancel`: found that way, it follows a renamed set.
    fn improving_job(state: &State, cancel: &Arc<AtomicBool>) -> Option<Job> {
        state.improving.iter().find(|(_, i)| Arc::ptr_eq(&i.cancel, cancel)).map(|(j, _)| j.clone())
    }

    fn progress(&self, cancel: &Arc<AtomicBool>, chars: usize) {
        let mut state = self.lock();
        let Some(job) = Self::improving_job(&state, cancel) else { return };
        state.improving.get_mut(&job).expect("found above").chars = chars;
        drop(state);
        self.emit(Event::Improving { set: job.set, page: job.page, chars });
    }

    fn finish_improving(
        &self,
        cancel: &Arc<AtomicBool>,
        version: u32,
        rect: PageRect,
        outcome: Result<Transcription, AiError>,
    ) {
        let mut state = self.lock();
        // Gone: cancelled, or the page or its set removed.
        let Some(job) = Self::improving_job(&state, cancel) else { return };
        state.improving.remove(&job);
        let number = state.set(&job.set).ok().and_then(|s| s.list_number(job.page));
        let same =
            state.page(&job.set, job.page).is_ok_and(|(_, p)| p.image_version == version && p.page_rect() == rect);
        match outcome {
            Err(AiError::Cancelled) => {}
            Err(e) => self.emit(Event::Error(AppError::from(e).on_page(number))),
            // Turned, rescanned or its area changed meanwhile: the figures' boxes would be off.
            Ok(_) if !same => {
                self.emit(Event::Error(
                    AppError::new(ErrorCode::AiPageChanged, "the page changed while Claude read it").on_page(number),
                ));
            }
            Ok(transcription) => {
                let found: Vec<FoundFigure> = transcription
                    .figures
                    .into_iter()
                    .map(|f| FoundFigure {
                        number: f.number,
                        description: f.description,
                        rect: Rect::new(f.rect[0], f.rect[1], f.rect[2], f.rect[3]),
                    })
                    .collect();
                let set = state.set_mut(&job.set).expect("the page was found above");
                if let Err(e) = set.set_ai_text(job.page, &transcription.text, &found) {
                    self.emit(Event::Error(AppError::from(e)));
                }
            }
        }
        drop(state);
        self.emit(Event::Page { set: job.set.clone(), page: job.page });
        self.emit(Event::Set { set: job.set });
    }

    /// Stops Claude reading a page; nothing is kept.
    pub fn cancel_ai(&self, set: &str, page: Uuid) {
        let mut state = self.lock();
        let Some(improving) = state.improving.remove(&Job { set: set.to_owned(), page }) else { return };
        improving.cancel();
        drop(state);
        self.emit(Event::Page { set: set.to_owned(), page });
        self.emit(Event::Set { set: set.to_owned() });
    }

    /// Makes Claude's text the page's text, in place of any typing not yet saved. It can be
    /// edited after; the AI text stays for comparing.
    pub fn use_ai_text(&self, set: &str, page: Uuid) -> AppResult<()> {
        let mut state = self.lock();
        state.drafts.remove(&Job { set: set.to_owned(), page });
        state.set_mut(set)?.use_ai_text(page)?;
        drop(state);
        self.emit(Event::Page { set: set.to_owned(), page });
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }
}
