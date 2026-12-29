use std::collections::{BTreeSet, HashMap, VecDeque};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::{Duration, Instant};

use jiff::{SignedDuration, Timestamp};
use scanman_core::autosave::Autosave;
use scanman_core::bin::Bin;
use scanman_core::geometry::{PageRect, Rect};
use scanman_core::model::{Edge, FitMethod, FittedRect, Severity};
use scanman_core::set::Transfer;
use scanman_core::{DocumentSet, Library, Page, TextLanguage, page_check};
use scanman_image::ThumbnailCache;
use scanman_ocr::languages::{LANGUAGES, OcrLanguage, for_code};
use scanman_ocr::{ModelStore, Ocr, OcrError, Reading};
use scanman_scan::{
    CancelToken, ColorMode, DeviceEvent, DeviceId, DeviceInfo, ScanError, ScanOptions, ScanSession, ScannedImage,
    ScannerBackend,
};
use uuid::Uuid;

use scanman_ai::{Claude, KeyStore};
use scanman_text::{Spelling, WordList};

use crate::events::{AppError, AppResult, ErrorCode, Event};
use crate::settings::Settings;
use crate::views::*;

pub use export::{ExportFolder, ExportInfo, ExportWarning};
pub use import_document::{IfThere, ImportedDocument};

mod ai;
mod areas;
mod details;
mod document;
mod export;
mod gaps;
mod history;
mod import;
mod import_document;
mod spelling;

/// Where events go (the UI adapter forwards them).
pub type Sink = Arc<dyn Fn(Event) + Send + Sync>;

/// The language models on this machine: downloaded ones and how to get more.
pub trait Models: Send + Sync {
    /// The language can be read and detected.
    fn is_downloaded(&self, language: &OcrLanguage) -> bool;
    /// What's left to download for it, in bytes.
    fn download_size(&self, language: &OcrLanguage) -> u64 {
        if self.is_downloaded(language) { 0 } else { language.download_size() }
    }
    fn download(
        &self,
        language: &OcrLanguage,
        progress: &mut dyn FnMut(u64, u64),
        cancel: &AtomicBool,
    ) -> Result<(), String>;
    /// Removes a downloaded language.
    fn remove(&self, language: &OcrLanguage) -> Result<(), String>;
    /// The licence of the spelling dictionary its pack downloads, if it has one.
    fn spelling_licence(&self, _language: &OcrLanguage) -> Option<&'static str> {
        None
    }
}

impl Models for ModelStore {
    fn is_downloaded(&self, language: &OcrLanguage) -> bool {
        // Readable once the model and detection data are there; the spelling may still be
        // missing (it then shows in the pack's size).
        ModelStore::can_read(self, language)
    }
    fn spelling_licence(&self, language: &OcrLanguage) -> Option<&'static str> {
        self.spelling_of(language).map(|d| d.licence)
    }
    fn download_size(&self, language: &OcrLanguage) -> u64 {
        ModelStore::download_size(self, language)
    }
    fn download(
        &self,
        language: &OcrLanguage,
        progress: &mut dyn FnMut(u64, u64),
        cancel: &AtomicBool,
    ) -> Result<(), String> {
        ModelStore::download(self, language, progress, cancel).map_err(|e| e.to_string())
    }
    fn remove(&self, language: &OcrLanguage) -> Result<(), String> {
        ModelStore::remove(self, language).map_err(|e| e.to_string())
    }
}

pub struct AppConfig {
    pub library: PathBuf,
    pub settings: PathBuf,
    pub bin: Arc<dyn Bin>,
    pub scanner: Arc<dyn ScannerBackend>,
    pub ocr: Arc<dyn Ocr>,
    pub models: Arc<dyn Models>,
    /// Pages read at the same time.
    pub readers: usize,
    /// How long to wait for scanners to show up before saying there's none.
    pub look_for_scanners: Duration,
    /// Anthropic's Claude API (or a test server).
    pub claude: Arc<Claude>,
    /// Where the API key is kept.
    pub keys: Arc<dyn KeyStore>,
    /// Spelling (the spelling helper and the downloaded dictionaries).
    pub spelling: Arc<dyn Spelling>,
    /// The folder of the words the user taught each language.
    pub words: PathBuf,
}

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Job {
    set: SetId,
    page: Uuid,
}

struct Draft {
    text: String,
    autosave: Autosave,
}

struct State {
    library: Library,
    settings: Settings,
    queue: VecDeque<Job>,
    running: BTreeSet<Job>,
    waiting: Vec<(&'static OcrLanguage, Job)>,
    downloading: HashMap<&'static str, f64>,
    /// Each download's cancel flag (Cancel in Manage Languages, quitting).
    download_cancels: HashMap<&'static str, Arc<AtomicBool>>,
    /// Downloads that failed, with the reason: not started again by themselves until retried.
    failed: HashMap<&'static str, String>,
    /// Pages read since the queue was last empty.
    done: usize,
    drafts: HashMap<Job, Draft>,
    devices: Vec<DeviceInfo>,
    scanner: ScannerStatus,
    looked_long_enough: bool,
    scan_cancel: Option<CancelToken>,
    stopping: bool,
    /// Pages Claude is reading.
    improving: HashMap<Job, ai::Improving>,
    /// Pages waiting for Claude, and how each set's run is going.
    ai: ai::AiQueue,
    /// Rows of writing found on pages, for Fill Gaps: by page, for its image version and area.
    rows: HashMap<Uuid, (u32, PageRect, Arc<Vec<Rect>>)>,
    /// Asking Claude for details: its cancel flag.
    suggesting: Option<Arc<AtomicBool>>,
    /// The changes that can be undone and redone, by set.
    history: HashMap<SetId, history::History>,
    spelling: Arc<dyn Spelling>,
    words_dir: PathBuf,
    /// The learned word lists read so far, by language.
    learned: HashMap<String, WordList>,
}

enum ScanMsg {
    Scan { set: SetId, replace: Option<Uuid>, cancel: CancelToken },
    Device(DeviceEvent),
    LookedLongEnough,
    Stop,
}

struct Shared {
    state: Mutex<State>,
    work: Condvar,
    sink: Sink,
    settings_path: PathBuf,
    scanner: Arc<dyn ScannerBackend>,
    ocr: Arc<dyn Ocr>,
    models: Arc<dyn Models>,
    thumbnails: ThumbnailCache,
    /// Image areas' pictures for the preview: most recently used first.
    figure_images: Mutex<VecDeque<(String, Arc<Vec<u8>>)>>,
    scan_tx: Mutex<Sender<ScanMsg>>,
    epoch: Instant,
    claude: Arc<Claude>,
    keys: Arc<dyn KeyStore>,
    /// The key once read, so the keyring is asked once (`None`: not read yet).
    key: Mutex<Option<Option<String>>>,
    /// Held while a page is turned, so a second click waits and turns it once more.
    turning: Mutex<()>,
}

/// The application. Cheap to clone; all clones are the same application.
#[derive(Clone)]
pub struct App {
    shared: Arc<Shared>,
}

fn not_found_set(id: &str) -> AppError {
    AppError::new(ErrorCode::NoSet, id)
}

impl State {
    fn set(&self, id: &str) -> AppResult<&DocumentSet> {
        Uuid::parse_str(id).ok().and_then(|uuid| self.library.set_by_id(uuid)).ok_or_else(|| not_found_set(id))
    }

    fn set_mut(&mut self, id: &str) -> AppResult<&mut DocumentSet> {
        Uuid::parse_str(id).ok().and_then(|uuid| self.library.set_by_id_mut(uuid)).ok_or_else(|| not_found_set(id))
    }

    fn page(&self, set: &str, page: Uuid) -> AppResult<(&DocumentSet, &Page)> {
        let s = self.set(set)?;
        let p = s.page(page).ok_or_else(|| AppError::new(ErrorCode::NoPage, page))?;
        Ok((s, p))
    }

    fn is_reading(&self, job: &Job) -> bool {
        self.queue.contains(job) || self.running.contains(job)
    }

    fn waiting_for(&self, job: &Job) -> Option<&'static OcrLanguage> {
        self.waiting.iter().find(|(_, j)| j == job).map(|(l, _)| *l)
    }

    /// Queues page reading unless it's queued or being read already.
    fn enqueue(&mut self, job: Job) -> bool {
        self.waiting.retain(|(_, j)| *j != job);
        if self.is_reading(&job) {
            return false;
        }
        if self.queue.is_empty() && self.running.is_empty() {
            self.done = 0;
        }
        self.queue.push_back(job);
        true
    }

    fn forget(&mut self, job: &Job) {
        self.queue.retain(|j| j != job);
        self.waiting.retain(|(_, j)| j != job);
        self.drafts.remove(job);
    }

    fn status(&self, set: &DocumentSet, id: &SetId, page: &Page) -> PageStatus {
        let job = Job { set: id.clone(), page: page.id };
        if set.is_image_missing(page.id) {
            PageStatus::ImageMissing
        } else if self.is_reading(&job) {
            PageStatus::Reading
        } else if let Some(language) = self.waiting_for(&job) {
            PageStatus::Waiting { model: language.code.to_owned() }
        } else {
            match page.check.as_ref().map(|c| c.worst()) {
                None => PageStatus::NotRead,
                Some(Severity::Ok) => PageStatus::Ok,
                Some(Severity::Warning) => PageStatus::Warning,
                Some(Severity::Error) => PageStatus::Error,
            }
        }
    }

    fn reading_view(&self, models: &dyn Models) -> ReadingView {
        let mut waiting: Vec<WaitingView> = Vec::new();
        for (language, _) in &self.waiting {
            match waiting.iter_mut().find(|w| w.model == language.code) {
                Some(w) => w.pages += 1,
                None => waiting.push(WaitingView {
                    model: language.code.to_owned(),
                    language: language.tag.to_owned(),
                    pages: 1,
                    size: models.download_size(language),
                    downloading: self.downloading.get(language.code).copied(),
                    failed: self.failed.get(language.code).cloned(),
                }),
            }
        }
        // A download started from elsewhere (choosing a language) shows too.
        for (code, progress) in &self.downloading {
            if !waiting.iter().any(|w| w.model == *code)
                && let Some(language) = for_code(code)
                && !models.is_downloaded(language)
            {
                waiting.push(WaitingView {
                    model: language.code.to_owned(),
                    language: language.tag.to_owned(),
                    pages: 0,
                    size: models.download_size(language),
                    downloading: Some(*progress),
                    failed: None,
                });
            }
        }
        // A failed download shows too, to retry it.
        for (code, error) in &self.failed {
            if !waiting.iter().any(|w| w.model == *code)
                && let Some(language) = for_code(code)
            {
                waiting.push(WaitingView {
                    model: language.code.to_owned(),
                    language: language.tag.to_owned(),
                    pages: 0,
                    size: models.download_size(language),
                    downloading: None,
                    failed: Some(error.clone()),
                });
            }
        }
        ReadingView { active: self.queue.len() + self.running.len(), done: self.done, waiting }
    }

    fn scanner_view(&self) -> ScannerView {
        let chosen = self.chosen_device().map(|d| d.id.0.clone());
        ScannerView {
            status: self.scanner.clone(),
            scanners: self
                .devices
                .iter()
                .map(|d| ScannerChoice {
                    id: d.id.0.clone(),
                    name: d.name.clone(),
                    selected: Some(&d.id.0) == chosen.as_ref(),
                })
                .collect(),
            dpi: self.settings.dpi,
            color: self.settings.color,
        }
    }

    /// The scanner chosen in the settings if it's there, else the first one found.
    fn chosen_device(&self) -> Option<&DeviceInfo> {
        self.devices.iter().find(|d| Some(&d.id.0) == self.settings.scanner.as_ref()).or_else(|| self.devices.first())
    }

    /// The scanner's status when it isn't busy.
    fn idle_scanner(&self) -> ScannerStatus {
        match self.chosen_device() {
            Some(d) => ScannerStatus::Ready { name: d.name.clone() },
            None if self.looked_long_enough => ScannerStatus::NoScanner,
            None => ScannerStatus::Looking,
        }
    }

    fn scanner_busy(&self) -> bool {
        matches!(self.scanner, ScannerStatus::Connecting { .. } | ScannerStatus::Scanning { .. })
    }
}

impl App {
    /// Opens the library and starts the readers and the scanner thread.
    pub fn start(config: AppConfig, sink: Sink) -> AppResult<Self> {
        let library =
            Library::open(&config.library, config.bin.clone()).map_err(|e| AppError::new(ErrorCode::Library, e))?;
        let settings = Settings::load(&config.settings);
        let (scan_tx, scan_rx) = channel();
        let shared = Arc::new(Shared {
            state: Mutex::new(State {
                library,
                settings,
                queue: VecDeque::new(),
                running: BTreeSet::new(),
                waiting: Vec::new(),
                downloading: HashMap::new(),
                download_cancels: HashMap::new(),
                failed: HashMap::new(),
                done: 0,
                drafts: HashMap::new(),
                history: HashMap::new(),
                spelling: config.spelling,
                words_dir: config.words,
                learned: HashMap::new(),
                devices: config.scanner.devices(),
                scanner: ScannerStatus::Looking,
                looked_long_enough: false,
                scan_cancel: None,
                stopping: false,
                improving: HashMap::new(),
                ai: ai::AiQueue::default(),
                rows: HashMap::new(),
                suggesting: None,
            }),
            work: Condvar::new(),
            sink,
            settings_path: config.settings,
            scanner: config.scanner,
            ocr: config.ocr,
            models: config.models,
            thumbnails: ThumbnailCache::default(),
            figure_images: Mutex::new(VecDeque::new()),
            scan_tx: Mutex::new(scan_tx.clone()),
            epoch: Instant::now(),
            claude: config.claude,
            keys: config.keys,
            key: Mutex::new(None),
            turning: Mutex::new(()),
        });
        let app = App { shared };
        {
            let mut state = app.lock();
            state.scanner = state.idle_scanner();
        }
        for _ in 0..config.readers.max(1) {
            let app = app.clone();
            std::thread::Builder::new().name("scanman-reader".into()).spawn(move || app.read_loop()).unwrap();
        }
        // Scanners coming and going, and the end of the first look, go to the scanner thread.
        let (device_tx, device_rx) = channel();
        app.shared.scanner.watch(device_tx);
        let forward = scan_tx.clone();
        std::thread::spawn(move || {
            for event in device_rx {
                if forward.send(ScanMsg::Device(event)).is_err() {
                    break;
                }
            }
        });
        let look = config.look_for_scanners;
        std::thread::spawn(move || {
            std::thread::sleep(look);
            _ = scan_tx.send(ScanMsg::LookedLongEnough);
        });
        let scanning = app.clone();
        std::thread::Builder::new().name("scanman-scanner".into()).spawn(move || scanning.scan_loop(scan_rx)).unwrap();
        // Autosave: typed text is saved shortly after typing stops.
        let ticking = app.clone();
        std::thread::spawn(move || {
            while !ticking.lock().stopping {
                ticking.tick();
                std::thread::sleep(Duration::from_millis(200));
            }
        });
        Ok(app)
    }

    /// Saves typed text and stops the threads.
    pub fn stop(&self) {
        self.flush_drafts();
        let mut state = self.lock();
        state.stopping = true;
        state.download_cancels.values().for_each(|c| c.store(true, Ordering::Relaxed));
        drop(state);
        self.shared.work.notify_all();
        _ = self.shared.scan_tx.lock().unwrap().send(ScanMsg::Stop);
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        self.shared.state.lock().unwrap()
    }

    fn emit(&self, event: Event) {
        (self.shared.sink)(event);
    }

    fn emit_reading(&self, state: &State) {
        self.emit(Event::Reading(state.reading_view(self.shared.models.as_ref())));
    }

    fn save_settings(&self, settings: &Settings) {
        if let Err(e) = settings.save(&self.shared.settings_path) {
            self.emit(Event::Error(AppError::new(ErrorCode::Save, e)));
        }
    }

    // MARK: Library and sets

    pub fn sets(&self) -> Vec<SetRow> {
        let state = self.lock();
        state
            .library
            .sets()
            .iter()
            .map(|s| SetRow {
                id: set_id(s),
                name: s.name().to_owned(),
                language: s.text_language().to_string(),
                pages: s.pages().len(),
            })
            .collect()
    }

    /// The languages a set can be read in: "detect" first, then the models offered.
    pub fn languages(&self) -> Vec<LanguageChoice> {
        let mut choices = vec![LanguageChoice {
            tag: TextLanguage::detect().to_string(),
            model: None,
            downloaded: true,
            size: 0,
            spelling: None,
        }];
        choices.extend(LANGUAGES.iter().map(|l| LanguageChoice {
            tag: l.tag.to_owned(),
            model: Some(l.code.to_owned()),
            downloaded: self.shared.models.is_downloaded(l),
            size: self.shared.models.download_size(l),
            spelling: self.shared.models.spelling_licence(l).map(str::to_owned),
        }));
        choices
    }

    pub fn last_language(&self) -> String {
        self.lock().settings.last_language.to_string()
    }

    /// The UI's language chosen in Settings; none to follow the system's.
    pub fn ui_language(&self) -> Option<String> {
        self.lock().settings.ui_language.clone()
    }

    pub fn set_ui_language(&self, language: Option<String>) {
        let mut state = self.lock();
        state.settings.ui_language = language.filter(|l| !l.is_empty());
        self.save_settings(&state.settings);
    }

    /// Light, dark or the system's, as chosen in Settings.
    pub fn appearance(&self) -> crate::settings::Appearance {
        self.lock().settings.appearance
    }

    pub fn set_appearance(&self, appearance: crate::settings::Appearance) {
        let mut state = self.lock();
        state.settings.appearance = appearance;
        self.save_settings(&state.settings);
    }

    // MARK: Updates (the window's part looks for them and installs them)

    /// Whether a new version is looked for without asking.
    pub fn check_updates(&self) -> bool {
        self.lock().settings.check_updates
    }

    pub fn set_check_updates(&self, check: bool) {
        let mut state = self.lock();
        state.settings.check_updates = check;
        self.save_settings(&state.settings);
    }

    /// Whether to look for a new version now, without being asked: it's allowed and a day has
    /// gone since the last time (or the clock was set back).
    pub fn update_check_due(&self, now: Timestamp) -> bool {
        let state = self.lock();
        let day = SignedDuration::from_hours(24);
        state.settings.check_updates
            && state.settings.updates_checked.is_none_or(|last| last > now || now.duration_since(last) >= day)
    }

    /// The server answered at `now` whether there's a new version.
    pub fn updates_checked(&self, now: Timestamp) {
        let mut state = self.lock();
        state.settings.updates_checked = Some(now);
        self.save_settings(&state.settings);
    }

    /// Whether something is under way that closing the application would cut short and that
    /// wouldn't go on by itself at the next start: a scan, or pages Claude reads.
    pub fn is_busy(&self) -> bool {
        let state = self.lock();
        state.scanner_busy() || !state.improving.is_empty()
    }

    /// The scan pane's share of the page view's width.
    pub fn split(&self) -> f64 {
        self.lock().settings.split
    }

    /// Keeps the scan pane's share (within 0.1…0.9) for the next launch.
    pub fn set_split(&self, split: f64) {
        let split = if split.is_finite() { split.clamp(0.1, 0.9) } else { 0.5 };
        let mut state = self.lock();
        if state.settings.split != split {
            state.settings.split = split;
            self.save_settings(&state.settings);
        }
    }

    /// Makes a new set; an empty name becomes `untitled` (in the UI's language).
    pub fn create_set(&self, name: &str, language: &str, untitled: &str) -> AppResult<SetId> {
        let language = parse_language(language)?;
        let mut state = self.lock();
        let id = set_id(state.library.create_set(name, language.clone(), untitled)?);
        state.settings.last_language = language;
        self.save_settings(&state.settings);
        drop(state);
        self.emit(Event::Library);
        Ok(id)
    }

    /// Renames a set and its folder. Its id stays, so work under way (reading, scanning,
    /// Claude) carries on; returns the id.
    pub fn rename_set(&self, id: &str, name: &str) -> AppResult<SetId> {
        self.flush_drafts();
        let mut state = self.lock();
        let folder = state.set(id)?.folder().to_owned();
        state.library.rename_set(&folder, name)?;
        drop(state);
        self.emit(Event::Library);
        self.emit(Event::Set { set: id.to_owned() });
        Ok(id.to_owned())
    }

    /// Moves a set's folder to the Trash.
    pub fn delete_set(&self, id: &str) -> AppResult<()> {
        let mut state = self.lock();
        let folder = state.set(id)?.folder().to_owned();
        state.library.discard_set(&folder)?;
        self.forget_set(&mut state, id);
        drop(state);
        self.emit(Event::Library);
        Ok(())
    }

    /// Forgets the work waiting or under way for set `id`, what was typed in it and its undo:
    /// the set is gone, or another version took its place.
    fn forget_set(&self, state: &mut State, id: &str) {
        let gone = |j: &Job| j.set == id;
        state.queue.retain(|j| !gone(j));
        state.waiting.retain(|(_, j)| !gone(j));
        state.drafts.retain(|j, _| !gone(j));
        state.history.remove(id);
        self.drop_ai_jobs(state, gone);
        state.ai.close(id);
        self.emit_reading(state);
    }

    /// Changes the language a set's pages are read in. Pages already read keep their text
    /// until read again.
    pub fn set_language(&self, id: &str, language: &str) -> AppResult<()> {
        let language = parse_language(language)?;
        let mut state = self.lock();
        state.set_mut(id)?.set_text_language(language.clone())?;
        state.settings.last_language = language;
        self.save_settings(&state.settings);
        drop(state);
        self.emit(Event::Library);
        self.emit(Event::Set { set: id.to_owned() });
        Ok(())
    }

    /// The set as the page list shows it. Opening a set looks for its images again and
    /// queues its pages that haven't been read.
    pub fn open_set(&self, id: &str) -> AppResult<SetView> {
        let mut state = self.lock();
        state.set_mut(id)?.check_images();
        let set = state.set(id)?;
        let unread: Vec<Job> = set
            .pages()
            .iter()
            .filter(|p| !p.has_been_read() && !set.is_image_missing(p.id))
            .map(|p| Job { set: id.to_owned(), page: p.id })
            .collect();
        let mut queued = false;
        for job in unread {
            if state.waiting_for(&job).is_none() {
                queued |= state.enqueue(job);
            }
        }
        if queued {
            self.shared.work.notify_all();
            self.emit_reading(&state);
        }
        self.set_view_locked(&state, id)
    }

    pub fn set_view(&self, id: &str) -> AppResult<SetView> {
        self.set_view_locked(&self.lock(), id)
    }

    fn set_view_locked(&self, state: &State, id: &str) -> AppResult<SetView> {
        let set = state.set(id)?;
        let breaks = set.page_breaks(&state.page_texts(id)?);
        let id = id.to_owned();
        let ai_waiting = state.ai.waiting_pages(&id);
        Ok(SetView {
            id: id.clone(),
            name: set.name().to_owned(),
            language: set.text_language().to_string(),
            pages: set
                .pages()
                .iter()
                .enumerate()
                .map(|(i, p)| PageRow {
                    id: p.id,
                    number: i + 1,
                    version: p.image_version,
                    rect: p.page_rect(),
                    status: state.status(set, &id, p),
                    typed: p.typed,
                    detected_language: p.detected_language.as_ref().map(|l| l.to_string()),
                    improved: p.improved,
                    improving: state.improving.contains_key(&Job { set: id.clone(), page: p.id }),
                    ai_waiting: ai_waiting.contains(&p.id),
                    continues: i > 0 && breaks[i - 1].continues,
                })
                .collect(),
            undo: state.history.get(&id).and_then(|h| h.names().0),
            redo: state.history.get(&id).and_then(|h| h.names().1),
            ai: state.ai_run(&id),
        })
    }

    // MARK: Pages

    pub fn page(&self, set: &str, page: Uuid) -> AppResult<PageDetail> {
        let state = self.lock();
        let (s, p) = state.page(set, page)?;
        let job = Job { set: set.to_owned(), page };
        let check = p.check.clone().unwrap_or_default();
        let mut edges = EdgeMarks::default();
        for issue in check.active_issues() {
            let mark = match issue.edge {
                Some(Edge::Top) => &mut edges.top,
                Some(Edge::Bottom) => &mut edges.bottom,
                Some(Edge::Left) => &mut edges.left,
                Some(Edge::Right) => &mut edges.right,
                None => continue,
            };
            *mark = (*mark).max(Some(issue.severity));
        }
        Ok(PageDetail {
            set: set.to_owned(),
            id: page,
            number: s.list_number(page).unwrap_or(0),
            version: p.image_version,
            rect: p.page_rect(),
            dpi: scanman_image::dpi(&s.image_path(p)).filter(|d| *d > 0.0),
            fit: match (p.crop, p.fitted) {
                (Some(_), _) => PageFit::Hand,
                (None, Some(f)) => match f.method {
                    FitMethod::Paper => PageFit::Paper,
                    FitMethod::Text => PageFit::Text,
                    FitMethod::Whole => PageFit::Whole,
                },
                (None, None) => PageFit::NotYet,
            },
            detected: p.fitted.map(|f| f.rect),
            status: state.status(s, &set.to_owned(), p),
            issues: check
                .issues
                .iter()
                .enumerate()
                .map(|(index, i)| IssueView {
                    index,
                    kind: i.kind,
                    severity: i.severity,
                    edge: i.edge,
                    degrees: i.degrees,
                    dismissed: i.dismissed,
                })
                .collect(),
            edges,
            text: state.drafts.get(&job).map(|d| d.text.clone()).unwrap_or_else(|| p.text()),
            typed: state.drafts.get(&job).map_or(p.typed, |d| d.text != p.text() || p.typed),
            improving: state.improving.get(&job).map(|i| i.chars),
            ai_waiting: state.ai.is_waiting(&job),
            detected_language: p.detected_language.as_ref().map(|l| l.to_string()),
            areas: p
                .figures
                .iter()
                .map(|f| AreaView { id: f.id.clone(), quad: f.quad, source: f.source, caption: f.caption.clone() })
                .collect(),
        })
    }

    /// The page's image file, for showing it.
    pub fn page_image(&self, set: &str, page: Uuid) -> AppResult<PathBuf> {
        let state = self.lock();
        let (s, p) = state.page(set, page)?;
        Ok(s.image_path(p))
    }

    /// A JPEG thumbnail at most `size` pixels on its longest side, cached.
    pub fn thumbnail(&self, set: &str, page: Uuid, size: u32) -> AppResult<Arc<Vec<u8>>> {
        let (path, version, rect) = {
            let state = self.lock();
            let (s, p) = state.page(set, page)?;
            (s.image_path(p), p.image_version, p.page_rect())
        };
        self.shared
            .thumbnails
            .get(page, version, rect, size, &path)
            .map_err(|e| AppError::new(ErrorCode::ImageFailed, e))
    }

    /// Reads a page again: its own text (typed, or from Claude) goes, the recognized text
    /// is its text again (the UI asks first when it was typed).
    pub fn read_page(&self, set: &str, page: Uuid) -> AppResult<()> {
        self.flush_drafts();
        let mut state = self.lock();
        let job = Job { set: set.to_owned(), page };
        state.page(set, page)?;
        state.drafts.remove(&job);
        state.set_mut(set)?.use_recognized_text(page)?;
        if state.enqueue(Job { set: set.to_owned(), page }) {
            self.shared.work.notify_one();
            self.emit_reading(&state);
        }
        drop(state);
        self.emit(Event::Page { set: set.to_owned(), page });
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }

    /// Text typed in the editor. Saved shortly after typing stops (`tick`), or when the
    /// page is left (`flush_drafts`).
    pub fn edit_page_text(&self, set: &str, page: Uuid, text: String) -> AppResult<()> {
        let now = self.shared.epoch.elapsed();
        let mut state = self.lock();
        state.page(set, page)?;
        let draft = state
            .drafts
            .entry(Job { set: set.to_owned(), page })
            .or_insert_with(|| Draft { text: String::new(), autosave: Autosave::default() });
        draft.text = text;
        draft.autosave.changed(now);
        Ok(())
    }

    /// Saves typed text whose time has come; the autosave thread calls this.
    pub fn tick(&self) {
        self.save_drafts(Some(self.shared.epoch.elapsed()));
    }

    /// Saves all typed text now (leaving a page or set, quitting).
    pub fn flush_drafts(&self) {
        self.save_drafts(None);
    }

    fn save_drafts(&self, now: Option<Duration>) {
        let mut state = self.lock();
        let due: Vec<Job> = state
            .drafts
            .iter()
            .filter(|(_, d)| now.is_none_or(|now| d.autosave.is_due(now)))
            .map(|(j, _)| j.clone())
            .collect();
        let mut changed = Vec::new();
        for job in due {
            let Some(draft) = state.drafts.remove(&job) else { continue };
            let Ok(set) = state.set_mut(&job.set) else { continue };
            let Some(page) = set.page(job.page) else { continue };
            let edited = page.edited_text_for_draft(&draft.text);
            if edited == page.edited_text && page.typed == edited.is_some() {
                continue;
            }
            match set.set_typed_text(job.page, &draft.text) {
                Ok(()) => changed.push(job),
                Err(e) => self.emit(Event::Error(AppError::from(e))),
            }
        }
        drop(state);
        for job in changed {
            self.emit(Event::Page { set: job.set.clone(), page: job.page });
            self.emit(Event::Set { set: job.set });
        }
    }

    /// The page's text with its gaps filled: saved now, and not counted as typed (a typed
    /// text stays typed).
    pub fn fill_page_gaps(&self, set: &str, page: Uuid, text: &str) -> AppResult<()> {
        let mut state = self.lock();
        state.drafts.remove(&Job { set: set.to_owned(), page });
        let s = state.set_mut(set)?;
        let edited = s.page(page).ok_or_else(|| AppError::new(ErrorCode::NoPage, page))?.edited_text_for_draft(text);
        s.set_edited_text(page, edited)?;
        drop(state);
        self.emit(Event::Page { set: set.to_owned(), page });
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }

    /// Dismisses or restores a page-check issue.
    pub fn set_issue_dismissed(&self, set: &str, page: Uuid, issue: usize, dismissed: bool) -> AppResult<()> {
        self.lock().set_mut(set)?.set_issue_dismissed(page, issue, dismissed)?;
        self.emit(Event::Page { set: set.to_owned(), page });
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }

    /// Sets the page's rectangle on its scan (kept inside it) and reads the page again if it
    /// changed. Hand-edited text stays.
    pub fn set_page_rect(&self, set: &str, page: Uuid, rect: PageRect) -> AppResult<()> {
        self.set_page_rects(set, &[page], rect, page)
    }

    /// Gives pages `pages` the area `rect` has on page `like`'s scan (as Page Area of several
    /// pages, their scans on top of each other, sets it), and reads those that changed again.
    /// A scan of another size gets it at the same place and size in millimetres when both
    /// images say their resolution, else at the same shares of the scan (`ScanView` shows
    /// the scans on top of each other the same way). All of them or none: when a page can't
    /// be measured, or was turned or rescanned meanwhile, none changes.
    pub fn set_page_rects(&self, set: &str, pages: &[Uuid], rect: PageRect, like: Uuid) -> AppResult<()> {
        let from = self.measure_page(set, like)?;
        let measured =
            pages.iter().map(|&page| Ok((page, self.measure_page(set, page)?))).collect::<AppResult<Vec<_>>>()?;
        let mut state = self.lock();
        check_unchanged(&state, set, &measured)?;
        let mut changed = Vec::new();
        for (page, m) in &measured {
            if state.set_mut(set)?.set_crop(*page, scaled_rect(rect, &from, m), m.size)? {
                changed.push(*page);
            }
        }
        self.read_pages_again(state, set, &changed);
        Ok(())
    }

    /// "Reset to detected" for several pages.
    pub fn reset_page_rects(&self, set: &str, pages: &[Uuid]) -> AppResult<()> {
        let measured =
            pages.iter().map(|&page| Ok((page, self.measure_page(set, page)?))).collect::<AppResult<Vec<_>>>()?;
        let mut state = self.lock();
        check_unchanged(&state, set, &measured)?;
        for (page, m) in &measured {
            state.set_mut(set)?.reset_crop(*page, m.size)?;
        }
        self.read_pages_again(state, set, pages);
        Ok(())
    }

    /// "Reset to detected": forgets the page's rectangle and reads the page again, which fits
    /// it anew.
    pub fn reset_page_rect(&self, set: &str, page: Uuid) -> AppResult<()> {
        self.reset_page_rects(set, &[page])
    }

    /// Page `page`'s scan measured without the lock: its size, resolution and version.
    fn measure_page(&self, set: &str, page: Uuid) -> AppResult<MeasuredScan> {
        let (source, version) = {
            let state = self.lock();
            let (s, p) = state.page(set, page)?;
            (s.image_path(p), p.image_version)
        };
        let size = scanman_image::dimensions(&source).map_err(|e| AppError::new(ErrorCode::ImageFailed, e))?;
        Ok(MeasuredScan { size, dpi: scanman_image::dpi(&source).filter(|d| *d > 0.0), version })
    }

    /// Pages whose area changed: their area changes can no longer be undone, and they're
    /// read again.
    fn read_pages_again(&self, mut state: MutexGuard<'_, State>, set: &str, pages: &[Uuid]) {
        let mut queued = false;
        for &page in pages {
            state.forget_area_steps(set, page);
            queued |= state.enqueue(Job { set: set.to_owned(), page });
        }
        if queued {
            self.shared.work.notify_all();
        }
        self.emit_reading(&state);
        drop(state);
        for &page in pages {
            self.emit(Event::Page { set: set.to_owned(), page });
        }
        if !pages.is_empty() {
            self.emit(Event::Set { set: set.to_owned() });
        }
    }

    /// Turns a page a quarter turn and reads it again; hand-edited text stays.
    pub fn rotate_page(&self, set: &str, page: Uuid, clockwise: bool) -> AppResult<()> {
        self.flush_drafts();
        let _turning = self.shared.turning.lock().unwrap_or_else(|e| e.into_inner());
        let (source, version, temporary) = {
            let state = self.lock();
            let (s, p) = state.page(set, page)?;
            (s.image_path(p), p.image_version, s.pages_folder().join(format!(".turning-{}.png", Uuid::new_v4())))
        };
        // The slow part, outside the lock.
        let size = scanman_image::dimensions(&source).map_err(|e| AppError::new(ErrorCode::ImageFailed, e))?;
        scanman_image::rotate_file(&source, &temporary, clockwise)
            .map_err(|e| AppError::new(ErrorCode::ImageFailed, e))?;
        let mut state = self.lock();
        let result = (|| {
            let s = state.set_mut(set)?;
            if s.page(page).map(|p| p.image_version) != Some(version) {
                return Err(AppError::new(ErrorCode::ImageFailed, "the page changed while it was turned"));
            }
            s.rotate(page, clockwise, size, |_, to| std::fs::rename(&temporary, to))?;
            Ok(())
        })();
        if result.is_err() {
            _ = std::fs::remove_file(&temporary);
            return result;
        }
        self.read_pages_again(state, set, &[page]);
        Ok(())
    }

    /// Turns pages a quarter turn each (`rotate_page`), stopping at the first that can't be.
    pub fn rotate_pages(&self, set: &str, pages: &[Uuid], clockwise: bool) -> AppResult<()> {
        pages.iter().try_for_each(|&page| self.rotate_page(set, page, clockwise))
    }

    /// Removes pages; their images go to the Trash. Not undoable. A break set before a page
    /// after a removed one is guessed again, as it's no longer after the same page.
    pub fn remove_pages(&self, set: &str, pages: &[Uuid]) -> AppResult<()> {
        let mut state = self.lock();
        let mut result = Ok(());
        for &page in pages {
            let job = Job { set: set.to_owned(), page };
            state.forget(&job);
            self.drop_ai_jobs(&mut state, |j| *j == job);
            // The rest are removed even if one can't be (its image couldn't go to the Trash).
            if let Err(e) = state.set_mut(set).and_then(|s| Ok(s.remove_page(page)?)) {
                result = result.and(Err(e));
            }
        }
        self.emit_reading(&state);
        drop(state);
        self.emit(Event::Set { set: set.to_owned() });
        result
    }

    /// Moves the pages at `from` (list indices) to before index `to`, as a drag does.
    pub fn move_pages(&self, set: &str, from: &[usize], to: usize) -> AppResult<()> {
        let from: BTreeSet<usize> = from.iter().copied().collect();
        self.lock().set_mut(set)?.move_pages(&from, to)?;
        self.emit(Event::Set { set: set.to_owned() });
        Ok(())
    }

    // MARK: Reading

    pub fn reading(&self) -> ReadingView {
        self.lock().reading_view(self.shared.models.as_ref())
    }

    /// Downloads a language model; pages waiting for it are read when it's there.
    pub fn download_model(&self, code: &str) -> AppResult<()> {
        let language = for_code(code).ok_or_else(|| AppError::new(ErrorCode::UnsupportedLanguage, code))?;
        let cancel = Arc::new(AtomicBool::new(false));
        {
            let mut state = self.lock();
            if state.downloading.contains_key(language.code) {
                return Ok(());
            }
            state.downloading.insert(language.code, 0.0);
            state.download_cancels.insert(language.code, cancel.clone());
            state.failed.remove(language.code);
            self.emit_reading(&state);
        }
        let app = self.clone();
        std::thread::spawn(move || {
            let mut last = 0.0;
            let result = app.shared.models.download(
                language,
                &mut |done, total| {
                    let progress = if total > 0 { done as f64 / total as f64 } else { 0.0 };
                    if progress - last >= 0.01 || progress >= 1.0 {
                        last = progress;
                        let mut state = app.lock();
                        state.downloading.insert(language.code, progress);
                        app.emit_reading(&state);
                    }
                },
                &cancel,
            );
            let mut state = app.lock();
            state.downloading.remove(language.code);
            state.download_cancels.remove(language.code);
            let cancelled = cancel.load(Ordering::Relaxed);
            // Readable even if the spelling part failed: the waiting pages go ahead.
            if result.is_ok() || app.shared.models.is_downloaded(language) {
                let ready: Vec<Job> =
                    state.waiting.iter().filter(|(l, _)| l.code == language.code).map(|(_, j)| j.clone()).collect();
                for job in ready {
                    state.enqueue(job);
                }
                app.shared.work.notify_all();
            }
            // A cancelled download isn't a failure: it can simply be started again (and goes
            // on from where it stopped).
            if let Err(e) = result
                && !cancelled
            {
                state.failed.insert(language.code, e);
            }
            app.emit_reading(&state);
            let sets: BTreeSet<SetId> = state.queue.iter().map(|j| j.set.clone()).collect();
            drop(state);
            for set in sets {
                app.emit(Event::Set { set });
            }
        });
        Ok(())
    }

    /// Stops a language download; what's downloaded so far is kept for the next try.
    pub fn cancel_download(&self, code: &str) {
        if let Some(cancel) = self.lock().download_cancels.get(code) {
            cancel.store(true, Ordering::Relaxed);
        }
    }

    /// Removes a downloaded language. Pages that need it again download it again.
    pub fn remove_model(&self, code: &str) -> AppResult<()> {
        let language = for_code(code).ok_or_else(|| AppError::new(ErrorCode::UnsupportedLanguage, code))?;
        let state = self.lock();
        if state.downloading.contains_key(language.code) {
            return Ok(());
        }
        self.shared.models.remove(language).map_err(|e| AppError::new(ErrorCode::Library, e))?;
        self.emit_reading(&state);
        Ok(())
    }

    fn read_loop(&self) {
        loop {
            let (job, path, version, rect, language) = {
                let mut state = self.lock();
                let job = loop {
                    if state.stopping {
                        return;
                    }
                    if let Some(job) = state.queue.pop_front() {
                        break job;
                    }
                    state = self.shared.work.wait(state).unwrap();
                };
                let found = state
                    .page(&job.set, job.page)
                    .ok()
                    .filter(|(s, _)| !s.is_image_missing(job.page))
                    .map(|(s, p)| (s.image_path(p), p.image_version, Placed::of(p), s.text_language().clone()));
                let Some((path, version, rect, language)) = found else { continue };
                state.running.insert(job.clone());
                (job, path, version, rect, language)
            };
            self.emit(Event::Set { set: job.set.clone() });
            let outcome = read_and_check(self.shared.ocr.as_ref(), &path, rect, &language);
            self.finish_reading(job, version, rect, outcome);
        }
    }

    fn finish_reading(&self, job: Job, version: u32, placed: Placed, outcome: Result<ReadPage, ReadError>) {
        let mut state = self.lock();
        state.running.remove(&job);
        let number = state.set(&job.set).ok().and_then(|s| s.list_number(job.page));
        match state.page(&job.set, job.page).map(|(_, p)| (p.image_version, Placed::of(p))) {
            // Removed meanwhile: the result is of no use.
            Err(_) => {}
            // Turned, rescanned or its rectangle changed while being read: read it again.
            Ok((v, now)) if v != version || now != placed => {
                state.enqueue(job.clone());
                self.shared.work.notify_one();
            }
            Ok(_) => match outcome {
                Ok(ReadPage { reading, measurements, fitted, figures, rows }) => {
                    let check = page_check::evaluate(&measurements);
                    let set = state.set_mut(&job.set).expect("found above");
                    let before = set.page(job.page).map(scanman_core::model::Page::page_rect);
                    // Image areas are found on a scan's first reading only: a new page area,
                    // a turn or Read Again doesn't bring back ones that were removed or moved.
                    let first = set.page(job.page).is_some_and(|p| p.ocr_lines.is_none());
                    _ = set.update_page(job.page, |p| {
                        p.set_check(check);
                        p.ocr_lines = Some(reading.lines);
                        p.detected_language = reading.detected;
                        if fitted.is_some() {
                            p.fitted = fitted;
                        }
                    });
                    // Fitted anew: the image areas stay where they are on the scan, and their
                    // changes made on the old area can no longer be undone.
                    let refitted = before.is_some_and(|b| set.page(job.page).is_some_and(|p| p.page_rect() != b));
                    if refitted
                        && let Some(before) = before
                        && let Some(path) = set.page(job.page).map(|p| set.image_path(p))
                        && let Ok(size) = scanman_image::dimensions(&path)
                    {
                        _ = set.keep_figures_on_scan(job.page, before, size);
                    }
                    if first
                        && !figures.is_empty()
                        && let Err(e) = set.add_detected_figures(job.page, &figures, &rows)
                    {
                        self.emit(Event::Error(AppError::from(e)));
                    }
                    if let Err(e) = set.save() {
                        self.emit(Event::Error(AppError::from(e)));
                    }
                    if refitted {
                        state.forget_area_steps(&job.set, job.page);
                    }
                    state.done += 1;
                }
                Err(ReadError::Ocr(OcrError::ModelMissing(language))) => {
                    // Read once the language pack is downloaded (it's never fetched unasked).
                    state.waiting.push((language, job.clone()));
                }
                // Detecting with no language yet: the page waits for one being downloaded.
                Err(ReadError::Ocr(OcrError::NoDetectionLanguages))
                    if let Some(language) = state.downloading.keys().find_map(|c| for_code(c)) =>
                {
                    state.waiting.push((language, job.clone()));
                }
                Err(e) => self.emit(Event::Error(e.into_app_error().on_page(number))),
            },
        }
        self.emit_reading(&state);
        drop(state);
        self.emit(Event::Page { set: job.set.clone(), page: job.page });
        self.emit(Event::Set { set: job.set });
    }

    // MARK: Scanning

    pub fn scanner(&self) -> ScannerView {
        self.lock().scanner_view()
    }

    /// Changes the scan settings (resolution, colour) and the scanner used.
    pub fn set_scan_settings(&self, dpi: u32, color: bool, scanner: Option<String>) {
        let mut state = self.lock();
        state.settings.dpi = dpi;
        state.settings.color = color;
        if scanner.is_some() {
            state.settings.scanner = scanner;
        }
        if !state.scanner_busy() {
            state.scanner = state.idle_scanner();
        }
        self.save_settings(&state.settings);
        self.emit(Event::Scanner(state.scanner_view()));
    }

    /// Scans a new page to the end of `set`, or with `replace`, a new image for that page
    /// (a rescan: what was read from the old one, and its edited text, go). Returns at once;
    /// the scan's progress and result come as events.
    pub fn scan(&self, set: &str, replace: Option<Uuid>) -> AppResult<()> {
        let mut state = self.lock();
        match replace {
            Some(page) => _ = state.page(set, page)?,
            None => _ = state.set(set)?,
        }
        if state.scanner_busy() {
            return Err(AppError::new(ErrorCode::ScannerBusy, "a scan is in progress"));
        }
        let Some(device) = state.chosen_device() else {
            return Err(AppError::new(ErrorCode::NoScanner, "no scanner found"));
        };
        state.scanner = ScannerStatus::Connecting { name: device.name.clone() };
        let cancel = CancelToken::new();
        state.scan_cancel = Some(cancel.clone());
        self.emit(Event::Scanner(state.scanner_view()));
        drop(state);
        _ = self.shared.scan_tx.lock().unwrap().send(ScanMsg::Scan { set: set.to_owned(), replace, cancel });
        Ok(())
    }

    pub fn cancel_scan(&self) {
        if let Some(cancel) = &self.lock().scan_cancel {
            cancel.cancel();
        }
    }

    fn scan_loop(&self, rx: Receiver<ScanMsg>) {
        let mut session: Option<Box<dyn ScanSession>> = None;
        for message in rx {
            match message {
                ScanMsg::Stop => return,
                ScanMsg::LookedLongEnough => {
                    let mut state = self.lock();
                    state.looked_long_enough = true;
                    if !state.scanner_busy() {
                        state.scanner = state.idle_scanner();
                    }
                    self.emit(Event::Scanner(state.scanner_view()));
                }
                ScanMsg::Device(event) => {
                    let mut state = self.lock();
                    match event {
                        DeviceEvent::Added(device) => {
                            if !state.devices.iter().any(|d| d.id == device.id) {
                                state.devices.push(device);
                            }
                        }
                        DeviceEvent::Removed(id) => {
                            state.devices.retain(|d| d.id != id);
                            if session.as_ref().is_some_and(|s| s.device().id == id) {
                                session = None;
                            }
                        }
                    }
                    if !state.scanner_busy() {
                        state.scanner = state.idle_scanner();
                    }
                    self.emit(Event::Scanner(state.scanner_view()));
                }
                ScanMsg::Scan { set, replace, cancel } => {
                    let result = self.scan_once(&mut session, &set, &cancel);
                    if result.as_ref().is_err_and(|e| *e != ScanError::Cancelled) {
                        // Open a fresh session next time.
                        session = None;
                    }
                    self.finish_scan(&set, replace, result);
                }
            }
        }
    }

    fn scan_once(
        &self,
        session: &mut Option<Box<dyn ScanSession>>,
        set: &SetId,
        cancel: &CancelToken,
    ) -> Result<ScannedImage, ScanError> {
        let (device, options) = {
            let state = self.lock();
            let device = state.chosen_device().cloned().ok_or(ScanError::NoScanner)?;
            let color = if state.settings.color { ColorMode::Color } else { ColorMode::Gray };
            (device, ScanOptions { dpi: state.settings.dpi, color })
        };
        if session.as_ref().is_none_or(|s| s.device().id != device.id) {
            *session = None;
            *session = Some(self.shared.scanner.open(&DeviceId(device.id.0.clone()))?);
        }
        if cancel.is_cancelled() {
            return Err(ScanError::Cancelled);
        }
        let mut shown = -1.0;
        let mut progress = |p: f64| {
            if p - shown >= 0.02 || p >= 1.0 {
                shown = p;
                let mut state = self.lock();
                state.scanner = ScannerStatus::Scanning { name: device.name.clone(), progress: p, set: set.clone() };
                self.emit(Event::Scanner(state.scanner_view()));
            }
        };
        progress(0.0);
        session.as_mut().expect("opened above").scan(&options, &mut progress, cancel)
    }

    fn finish_scan(&self, set: &SetId, replace: Option<Uuid>, result: Result<ScannedImage, ScanError>) {
        let mut state = self.lock();
        state.scan_cancel = None;
        state.scanner = state.idle_scanner();
        let added = match result {
            Ok(scanned) => {
                let stored = match state.set_mut(set) {
                    Ok(s) => match replace {
                        Some(page) => s.replace_image(page, &scanned.path, Transfer::Move).map(|()| (page, false)),
                        None => s.add_page(&scanned.path, Transfer::Move).map(|page| (page, s.pages().len() == 1)),
                    }
                    .map_err(AppError::from),
                    Err(e) => Err(e),
                };
                // A scan for a set deleted meanwhile goes; any other failure (a full disk, …)
                // leaves the file where the scanner put it, so the page isn't lost.
                if stored.as_ref().is_err_and(|e| e.code == ErrorCode::NoSet) {
                    _ = std::fs::remove_file(&scanned.path);
                }
                match stored {
                    Ok((page, first)) => {
                        let job = Job { set: set.clone(), page };
                        if replace.is_some() {
                            state.drafts.remove(&job);
                            state.forget_area_steps(set, page);
                        }
                        state.enqueue(job);
                        self.shared.work.notify_one();
                        self.emit_reading(&state);
                        Some((page, first))
                    }
                    Err(e) => {
                        self.emit(Event::Error(e));
                        None
                    }
                }
            }
            Err(ScanError::Cancelled) => None,
            Err(e) => {
                let code = match e {
                    ScanError::NoScanner => ErrorCode::NoScanner,
                    ScanError::Disconnected => ErrorCode::ScannerDisconnected,
                    ScanError::Timeout(_) => ErrorCode::ScannerNoAnswer,
                    _ => ErrorCode::ScanFailed,
                };
                self.emit(Event::Error(AppError::new(code, e)));
                None
            }
        };
        self.emit(Event::Scanner(state.scanner_view()));
        drop(state);
        if let Some((page, first)) = added {
            self.emit(Event::Set { set: set.clone() });
            self.emit(Event::Page { set: set.clone(), page });
            self.emit(Event::Scanned { set: set.clone(), page, select: first || replace.is_some() });
        }
    }
}

/// A page's scan as measured for a page area: its size in pixels, its resolution if it says
/// it, and the page's image version then.
struct MeasuredScan {
    size: (u32, u32),
    dpi: Option<f64>,
    version: u32,
}

/// `rect` on scan `from` moved to scan `to`: at the same place and size in millimetres when
/// the sizes differ and both say their resolution, else at the same shares of the scan.
fn scaled_rect(rect: PageRect, from: &MeasuredScan, to: &MeasuredScan) -> PageRect {
    let (Some(a), Some(b)) = (from.dpi, to.dpi) else { return rect };
    if from.size == to.size {
        return rect;
    }
    let sx = b / a * f64::from(from.size.0) / f64::from(to.size.0);
    let sy = b / a * f64::from(from.size.1) / f64::from(to.size.1);
    PageRect { x: rect.x * sx, y: rect.y * sy, width: rect.width * sx, height: rect.height * sy, ..rect }
}

/// An error unless every page measured is still there with the image it had then.
fn check_unchanged(state: &State, set: &str, measured: &[(Uuid, MeasuredScan)]) -> AppResult<()> {
    for (page, m) in measured {
        if state.page(set, *page)?.1.image_version != m.version {
            return Err(AppError::new(ErrorCode::ImageFailed, "the page was turned or rescanned meanwhile"));
        }
    }
    Ok(())
}

fn set_id(set: &DocumentSet) -> SetId {
    set.id().to_string()
}

fn parse_language(tag: &str) -> AppResult<TextLanguage> {
    TextLanguage::parse(tag).map_err(|e| AppError::new(ErrorCode::UnsupportedLanguage, e))
}

enum ReadError {
    Image(scanman_image::Error),
    Ocr(OcrError),
}

impl ReadError {
    fn into_app_error(self) -> AppError {
        match self {
            ReadError::Image(e) => AppError::new(ErrorCode::ImageFailed, e),
            ReadError::Ocr(e) => {
                let code = match &e {
                    OcrError::UnsupportedLanguage(_) | OcrError::ModelMissing(_) => ErrorCode::UnsupportedLanguage,
                    OcrError::UnsupportedScript(_) => ErrorCode::UnsupportedScript,
                    OcrError::NoDetectionModels => ErrorCode::NoDetectionModels,
                    OcrError::NoDetectionLanguages => ErrorCode::NoDetectionLanguages,
                    OcrError::Engine(_) => ErrorCode::ReadFailed,
                };
                AppError::new(code, e)
            }
        }
    }
}

/// Where a page is on its scan when its reading starts: set by hand, fitted, or not yet
/// fitted (then reading fits it first).
#[derive(Debug, Clone, Copy, PartialEq)]
struct Placed {
    crop: Option<PageRect>,
    fitted: Option<FittedRect>,
}

impl Placed {
    fn of(page: &Page) -> Self {
        Self { crop: page.crop, fitted: page.fitted }
    }
}

struct ReadPage {
    reading: Reading,
    measurements: page_check::Measurements,
    /// The rectangle fitted on the way, when the page had none.
    fitted: Option<FittedRect>,
    /// Blocks of ink that look like pictures: new image areas.
    figures: Vec<Rect>,
    /// The page's rows of writing, for placing their tags.
    rows: Vec<Rect>,
}

/// Fits the page's rectangle if it has none yet, then reads its straightened inside and
/// measures it for the page check. Runs without the lock.
fn read_and_check(ocr: &dyn Ocr, path: &Path, placed: Placed, language: &TextLanguage) -> Result<ReadPage, ReadError> {
    let image = scanman_image::load(path).map_err(ReadError::Image)?;
    let dpi = scanman_image::dpi(path);
    let fitted = match (placed.crop, placed.fitted) {
        (None, None) => Some(scanman_image::fit_page(&image)),
        _ => None,
    };
    let rect = placed.crop.or(placed.fitted.or(fitted).map(|f| f.rect)).unwrap_or(PageRect::FULL);
    let page = scanman_image::straighten(&image, rect);
    let size = (image.width(), image.height());
    drop(image);
    let reading = ocr.read(&page.to_luma8(), dpi, language).map_err(ReadError::Ocr)?;
    let small = scanman_image::grayscale(&page, scanman_image::measure::MEASURE_SIDE);
    let open = page_check::open_edges(&rect, f64::from(size.0), f64::from(size.1));
    let measurements = scanman_image::measurements(&small, &reading.lines, open);
    let figures = scanman_image::detect_figures(&page, &reading.lines);
    let rows = if figures.is_empty() {
        Vec::new()
    } else {
        let gray = scanman_image::grayscale(&page, gaps::ROWS_SIDE);
        scanman_core::scan_rows::detect(gray.as_raw(), gray.width() as usize, gray.height() as usize)
    };
    Ok(ReadPage { reading, measurements, fitted, figures, rows })
}
