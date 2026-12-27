//! AI assist: the API key (kept in the keyring, read once) and its test. Nothing is sent to
//! the API unless the user presses a button that says so.

use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use scanman_ai::{AiError, Transcription, transcribe};
use scanman_core::geometry::{PageRect, Rect};
use scanman_core::set::FoundFigure;
use uuid::Uuid;

use super::{App, Job, State};
use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::views::{AiFailure, AiKeyView, AiRunView, SetId, TextAction, Undoable};

impl App {
    /// Whether a key is saved, and whether the Swift version's can be taken over. Reads no
    /// secret, so the system asks no permission.
    pub fn ai_key(&self) -> AiKeyView {
        let saved = self.shared.key.lock().unwrap().as_ref().map_or_else(|| self.shared.keys.exists(), Option::is_some);
        AiKeyView { saved }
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

/// Pages Claude reads at the same time: a burst of requests gets the API to limit them
/// (its ramp limits).
const AT_ONCE: usize = 4;
/// Times a page is tried when Claude limits usage, is busy or can't be reached; a page
/// improved alone gives up sooner, as someone is waiting for it.
const TRIES: u32 = 8;
const TRIES_ALONE: u32 = 3;
/// The longest pause, whatever the server says.
const LONGEST_PAUSE: Duration = Duration::from_secs(600);
/// Progress is told to the UI at most this often.
const PROGRESS_EVERY: Duration = Duration::from_millis(250);

/// A page waiting for its turn to be read by Claude.
#[derive(Clone)]
struct Waiting {
    job: Job,
    /// Its text when it was asked for: typed on since, it isn't replaced.
    text: String,
    /// Times it was tried so far.
    tries: u32,
}

/// A page Claude is reading.
pub(super) struct Improving {
    /// Characters written so far.
    pub chars: usize,
    cancel: Arc<AtomicBool>,
    from: Waiting,
}

/// How Improve with AI of a set's pages is going.
#[derive(Default)]
struct Run {
    /// Pages asked for.
    total: usize,
    /// Pages Claude's text was put in.
    done: usize,
    /// Pages that couldn't be read, also of the runs before until they're tried again.
    failed: Vec<(Uuid, AppError)>,
}

impl Improving {
    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }
}

struct Pause {
    until: Instant,
    why: ErrorCode,
}

/// The pages waiting for Claude, in all sets, read `AT_ONCE` at a time.
#[derive(Default)]
pub(super) struct AiQueue {
    waiting: VecDeque<Waiting>,
    runs: HashMap<SetId, Run>,
    /// Nothing is sent until then: Claude limits usage, is busy or can't be reached.
    pause: Option<Pause>,
    /// Pauses since a page was last read.
    pauses: u32,
}

impl AiQueue {
    pub(super) fn is_waiting(&self, job: &Job) -> bool {
        self.waiting.iter().any(|w| w.job == *job)
    }

    pub(super) fn waiting_pages(&self, set: &str) -> HashSet<Uuid> {
        self.waiting.iter().filter(|w| w.job.set == set).map(|w| w.job.page).collect()
    }

    /// Forgets how set `set`'s run went.
    pub(super) fn close(&mut self, set: &str) {
        self.runs.remove(set);
    }
}

impl State {
    /// Set `set`'s pages waiting for Claude or being read.
    fn ai_left(&self, set: &str) -> usize {
        self.ai.waiting.iter().map(|w| &w.job).chain(self.improving.keys()).filter(|j| j.set == set).count()
    }

    /// Set `set`'s run for the UI.
    pub(super) fn ai_run(&self, set: &str) -> Option<AiRunView> {
        let run = self.ai.runs.get(set)?;
        let s = self.set(set).ok()?;
        let left = self.ai_left(set);
        let mut failed: Vec<AiFailure> = run
            .failed
            .iter()
            // Removed since: nothing to tell.
            .filter_map(|(page, e)| {
                let number = s.list_number(*page)?;
                Some(AiFailure { page: *page, error: e.clone().on_page(Some(number)) })
            })
            .collect();
        failed.sort_by_key(|f| f.error.page);
        let paused = self.ai.pause.as_ref().filter(|_| left > 0).map(|p| p.why);
        Some(AiRunView { total: run.total, left, done: run.done, failed, paused })
    }
}

impl App {
    /// Improve with AI: sends each page's image (its straightened page area) and its current
    /// text to Claude to be read again, a few pages at a time; Claude's text then takes the
    /// page text's place, one step to undo. Only ever called from a button press. Returns
    /// once the pages are waiting; how it goes is in the set's view (`AiRunView`).
    pub fn improve_with_ai(&self, set: &str, pages: &[Uuid]) -> AppResult<()> {
        self.key()?;
        let mut state = self.lock();
        let mut asked = Vec::new();
        for &page in pages {
            let job = Job { set: set.to_owned(), page };
            let (s, p) = state.page(set, page)?;
            if s.is_image_missing(page) {
                return Err(AppError::new(ErrorCode::ImageFailed, "the page's image is missing"));
            }
            if state.improving.contains_key(&job) || state.ai.is_waiting(&job) {
                continue;
            }
            let text = state.drafts.get(&job).map_or_else(|| p.text(), |d| d.text.clone());
            asked.push(Waiting { job, text, tries: 0 });
        }
        if asked.is_empty() {
            return Ok(());
        }
        let under_way = state.ai_left(set) > 0;
        let run = state.ai.runs.entry(set.to_owned()).or_default();
        if !under_way {
            (run.total, run.done) = (0, 0);
        }
        run.total += asked.len();
        run.failed.retain(|(page, _)| !asked.iter().any(|w| w.job.page == *page));
        let asked_pages: Vec<Uuid> = asked.iter().map(|w| w.job.page).collect();
        state.ai.waiting.extend(asked);
        self.send_waiting(&mut state);
        drop(state);
        for page in asked_pages {
            self.emit(Event::Page { set: set.to_owned(), page });
        }
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }

    /// Has Claude read the next pages waiting, up to `AT_ONCE`, unless there's a pause.
    fn send_waiting(&self, state: &mut State) {
        while state.improving.len() < AT_ONCE && state.ai.pause.is_none() {
            let Some(next) = state.ai.waiting.pop_front() else { return };
            let job = next.job.clone();
            if let Err(e) = self.begin_improving(state, next) {
                self.page_failed(state, &job, e);
                self.emit(Event::Page { set: job.set.clone(), page: job.page });
                self.emit(Event::Set { set: job.set });
            }
        }
    }

    /// Starts Claude reading page `from` on a thread of its own.
    fn begin_improving(&self, state: &mut State, from: Waiting) -> AppResult<()> {
        let key = self.key()?;
        let job = from.job.clone();
        let (s, p) = state.page(&job.set, job.page)?;
        if s.is_image_missing(job.page) {
            return Err(AppError::new(ErrorCode::ImageFailed, "the page's image is missing"));
        }
        let path = s.image_path(p);
        let version = p.image_version;
        let rect = p.page_rect();
        let language = match (s.text_language(), &p.detected_language) {
            (language, Some(detected)) if language.is_detect() => detected.to_string(),
            (language, _) => language.to_string(),
        };
        let typed = state.drafts.get(&job);
        let draft = typed.map(|d| d.text.clone()).unwrap_or_else(|| p.text());
        // The wait can be long: what was typed on the page during it isn't thrown away.
        if (typed.is_some() || p.typed) && draft != from.text {
            return Err(AppError::new(ErrorCode::AiPageChanged, "typed on while it waited for Claude"));
        }
        let cancel = Arc::new(AtomicBool::new(false));
        state.improving.insert(job, Improving { chars: 0, cancel: cancel.clone(), from });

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

    /// Page `job` couldn't be read, and isn't tried again unasked.
    fn page_failed(&self, state: &mut State, job: &Job, error: AppError) {
        if let Some(run) = state.ai.runs.get_mut(&job.set) {
            run.failed.push((job.page, error));
        }
        self.finish_run(state, &job.set);
    }

    /// When nothing is left of set `set`'s run: one with nothing to tell goes, and a page
    /// improved alone tells its error as any other.
    fn finish_run(&self, state: &mut State, set: &str) {
        if state.ai_left(set) > 0 {
            return;
        }
        let Some(run) = state.ai.runs.get(set) else { return };
        let nothing_read = run.done == 0 && run.failed.is_empty();
        let alone = run.total == 1 && run.done + run.failed.len() == 1;
        if !nothing_read && !alone {
            return;
        }
        let run = state.ai.runs.remove(set).expect("found above");
        for (page, error) in run.failed {
            let number = state.set(set).ok().and_then(|s| s.list_number(page));
            self.emit(Event::Error(error.on_page(number)));
        }
    }

    /// No page can be read now: those waiting fail with the same error, unsent.
    fn fail_waiting(&self, state: &mut State, error: &AppError) {
        for Waiting { job, .. } in std::mem::take(&mut state.ai.waiting) {
            self.page_failed(state, &job, error.clone());
            self.emit(Event::Set { set: job.set });
        }
    }

    /// Page `from` failed with `error`, which passes with time: it's first in line again,
    /// and nothing is sent for a while. False when it was tried often enough.
    fn try_later(&self, state: &mut State, mut from: Waiting, error: &AiError) -> bool {
        let alone = state.ai.runs.get(&from.job.set).is_some_and(|r| r.total == 1);
        from.tries += 1;
        if from.tries >= if alone { TRIES_ALONE } else { TRIES } {
            return false;
        }
        state.ai.waiting.push_front(from);
        // Those sent along with it fail too: one pause for them all.
        if state.ai.pause.is_none() {
            state.ai.pauses += 1;
        }
        let said = match error {
            AiError::RateLimited { retry_after, .. } => *retry_after,
            _ => None,
        };
        let wait = said.unwrap_or_else(|| self.shared.claude.backoff(state.ai.pauses)).min(LONGEST_PAUSE);
        let until = Instant::now() + wait;
        if state.ai.pause.as_ref().is_some_and(|p| p.until >= until) {
            return true;
        }
        state.ai.pause = Some(Pause { until, why: AppError::from(error.clone()).code });
        let app = self.clone();
        std::thread::spawn(move || {
            std::thread::sleep(wait);
            let mut state = app.lock();
            // Made longer meanwhile: that one's thread goes on.
            if state.ai.pause.as_ref().is_none_or(|p| p.until != until) {
                return;
            }
            state.ai.pause = None;
            app.send_waiting(&mut state);
            let sets: Vec<SetId> = state.ai.runs.keys().cloned().collect();
            drop(state);
            for set in sets {
                app.emit(Event::Set { set });
            }
        });
        true
    }

    /// The job whose cancel flag is `cancel`.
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
        // Typing not saved yet is saved first, so Undo brings it back.
        self.flush_drafts();
        let mut state = self.lock();
        // Gone: cancelled, or the page or its set removed.
        let Some(job) = Self::improving_job(&state, cancel) else { return };
        let from = state.improving.remove(&job).expect("found above").from;
        let same =
            state.page(&job.set, job.page).is_ok_and(|(_, p)| p.image_version == version && p.page_rect() == rect);
        let mut text_changed = false;
        let failure = match outcome {
            Err(AiError::Cancelled) => None,
            Err(e) if (e.is_retryable() || matches!(e, AiError::Connection(_))) => {
                if self.try_later(&mut state, from, &e) {
                    None
                } else {
                    let error = AppError::from(e);
                    // Nothing read all this time: the rest wouldn't be either.
                    if state.ai.pauses + 1 >= TRIES {
                        self.fail_waiting(&mut state, &error);
                    }
                    Some(error)
                }
            }
            Err(e) => {
                let stops_all = e.stops_all();
                let error = AppError::from(e);
                if stops_all {
                    self.fail_waiting(&mut state, &error);
                }
                Some(error)
            }
            // Turned, rescanned or its area changed meanwhile: the figures' boxes would be off.
            Ok(_) if !same => Some(AppError::new(ErrorCode::AiPageChanged, "the page changed while Claude read it")),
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
                let replaced = (|| -> AppResult<bool> {
                    let before = state.areas(&job.set, job.page)?;
                    // Typed meanwhile: Claude's text takes its place too.
                    state.drafts.remove(&job);
                    state.set_mut(&job.set)?.use_transcription(job.page, &transcription.text, &found)?;
                    state.record_page_change(&job.set, job.page, Undoable::Text(TextAction::Improve), before)
                })();
                match replaced {
                    Ok(changed) => {
                        text_changed = changed;
                        state.ai.pauses = 0;
                        if let Some(run) = state.ai.runs.get_mut(&job.set) {
                            run.done += 1;
                        }
                        self.finish_run(&mut state, &job.set);
                        None
                    }
                    Err(e) => Some(e),
                }
            }
        };
        if let Some(error) = failure {
            self.page_failed(&mut state, &job, error);
        }
        self.send_waiting(&mut state);
        drop(state);
        self.emit(Event::Page { set: job.set.clone(), page: job.page });
        if text_changed {
            self.emit(Event::Document { set: job.set.clone() });
        }
        self.emit(Event::Set { set: job.set });
    }

    /// Stops Claude reading a page, or takes it off the waiting ones; nothing is kept.
    pub fn cancel_ai(&self, set: &str, page: Uuid) {
        self.cancel_ai_jobs(set, |j| j.page == page);
    }

    /// Stops the set's run: pages read already keep Claude's text.
    pub fn stop_ai_run(&self, set: &str) {
        self.cancel_ai_jobs(set, |_| true);
    }

    fn cancel_ai_jobs(&self, set: &str, which: impl Fn(&Job) -> bool) {
        let dropped = self.drop_ai_jobs(&mut self.lock(), |j| j.set == set && which(j));
        for job in &dropped {
            self.emit(Event::Page { set: set.to_owned(), page: job.page });
        }
        if !dropped.is_empty() {
            self.emit(Event::Set { set: set.to_owned() });
        }
    }

    /// Takes the pages `which` says from those waiting for Claude or being read, and has the
    /// next ones read.
    pub(super) fn drop_ai_jobs(&self, state: &mut State, which: impl Fn(&Job) -> bool) -> Vec<Job> {
        let jobs = state.ai.waiting.iter().map(|w| &w.job).chain(state.improving.keys());
        let dropped: Vec<Job> = jobs.filter(|j| which(j)).cloned().collect();
        state.ai.waiting.retain(|w| !which(&w.job));
        for job in &dropped {
            if let Some(improving) = state.improving.remove(job) {
                improving.cancel();
            }
            if let Some(run) = state.ai.runs.get_mut(&job.set) {
                run.total = run.total.saturating_sub(1);
            }
        }
        for job in &dropped {
            self.finish_run(state, &job.set);
        }
        self.send_waiting(state);
        dropped
    }

    /// Closes the summary of set `set`'s finished run.
    pub fn close_ai_run(&self, set: &str) {
        let mut state = self.lock();
        if state.ai_left(set) == 0 {
            state.ai.close(set);
        }
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
    }
}
