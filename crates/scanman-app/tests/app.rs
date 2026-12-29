//! The application with the fake scanner, a fake reader and fake models: no window, no
//! hardware, no Tesseract.

use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, channel};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use image::GrayImage;
use scanman_ai::mock::{MockReply, MockServer};
use scanman_ai::{Claude, KeyStore, MemoryKeys, Retry};
use scanman_app::views::{PageFit, PageStatus, ScannerStatus, Undoable};
use scanman_app::{App, AppConfig, ErrorCode, Event, IfThere, ImportedShared, Models};
use scanman_core::TextLanguage;
use scanman_core::bin::FolderBin;
use scanman_core::geometry::{PageRect, Rect};
use scanman_core::model::{Severity, TextLine};
use scanman_ocr::languages::{OcrLanguage, for_text_language};
use scanman_ocr::{Ocr, OcrError, Reading};
use scanman_scan::ScanError;
use scanman_scan::fake::FakeBackend;
use scanman_text::FakeSpelling;
use uuid::Uuid;

/// Models "downloaded" unless listed as missing; a download takes them off the list, unless
/// `offline`.
#[derive(Default)]
struct FakeModels {
    missing: Mutex<HashSet<&'static str>>,
    offline: AtomicBool,
}

impl Models for FakeModels {
    fn is_downloaded(&self, language: &OcrLanguage) -> bool {
        !self.missing.lock().unwrap().contains(language.code)
    }
    fn download(
        &self,
        language: &OcrLanguage,
        progress: &mut dyn FnMut(u64, u64),
        _: &AtomicBool,
    ) -> Result<(), String> {
        if self.offline.load(Ordering::SeqCst) {
            return Err("offline".into());
        }
        progress(language.size / 2, language.size);
        progress(language.size, language.size);
        self.missing.lock().unwrap().remove(language.code);
        Ok(())
    }
    fn remove(&self, language: &OcrLanguage) -> Result<(), String> {
        self.missing.lock().unwrap().insert(language.code);
        Ok(())
    }
}

/// Reads every page as the same made-up lines; `gate` closed holds reading back.
struct FakeOcr {
    models: Arc<FakeModels>,
    gate: Arc<(Mutex<bool>, Condvar)>,
    /// Put the first line at the top edge of the page.
    at_edge: Mutex<bool>,
    /// Be unsure of what it reads, as of handwriting.
    unsure: AtomicBool,
    reads: Mutex<usize>,
    /// The size of each image read.
    sizes: Mutex<Vec<(u32, u32)>>,
}

impl Ocr for FakeOcr {
    fn read(&self, image: &GrayImage, _dpi: Option<f64>, language: &TextLanguage) -> Result<Reading, OcrError> {
        let (open, cv) = &*self.gate;
        let mut open = open.lock().unwrap();
        while !*open {
            open = cv.wait(open).unwrap();
        }
        drop(open);
        let ocr = for_text_language(language).ok_or_else(|| OcrError::UnsupportedLanguage(language.clone()))?;
        if !self.models.is_downloaded(ocr) {
            return Err(OcrError::ModelMissing(ocr));
        }
        self.sizes.lock().unwrap().push(image.dimensions());
        *self.reads.lock().unwrap() += 1;
        let top = if *self.at_edge.lock().unwrap() { 0.0 } else { 0.4 };
        if self.unsure.load(Ordering::SeqCst) {
            let line = |text: &str, y| TextLine::new(text, Rect::new(0.1, y, 0.6, 0.02), 0.4);
            return Ok(Reading { lines: vec![line("Hyv", 0.4), line("yst", 0.45), line("terv", 0.5)], detected: None });
        }
        Ok(Reading {
            lines: vec![
                TextLine::new("Ensimmäinen rivi", Rect::new(0.1, top, 0.6, 0.02), 0.95),
                TextLine::new("Toinen rivi", Rect::new(0.1, 0.45, 0.6, 0.02), 0.95),
            ],
            detected: None,
        })
    }
}

struct Harness {
    app: App,
    events: Mutex<Receiver<Event>>,
    dir: tempfile::TempDir,
    _scanner: FakeBackend,
    ocr: Arc<FakeOcr>,
    models: Arc<FakeModels>,
    /// Answers the application's requests to the Claude API with canned replies.
    api: MockServer,
    keys: Arc<MemoryKeys>,
}

impl Harness {
    fn new() -> Self {
        Self::with_scanner(FakeBackend::instant())
    }

    fn with_scanner(scanner: FakeBackend) -> Self {
        let dir = tempfile::tempdir().unwrap();
        let api = MockServer::start(Vec::new());
        let keys = Arc::new(MemoryKeys::default());
        let models = Arc::new(FakeModels::default());
        let ocr = Arc::new(FakeOcr {
            models: models.clone(),
            gate: Arc::new((Mutex::new(true), Condvar::new())),
            at_edge: Mutex::new(false),
            unsure: AtomicBool::new(false),
            reads: Mutex::new(0),
            sizes: Mutex::new(Vec::new()),
        });
        let (tx, rx) = channel();
        let tx = Mutex::new(tx);
        let app = App::start(
            AppConfig {
                library: dir.path().join("library"),
                settings: dir.path().join("config/settings.json"),
                bin: Arc::new(FolderBin(dir.path().join("bin"))),
                scanner: Arc::new(scanner.clone()),
                ocr: ocr.clone(),
                models: models.clone(),
                readers: 2,
                look_for_scanners: Duration::from_millis(50),
                claude: Arc::new(Claude::new(&api.url).with_retry(Retry {
                    max: 2,
                    base: Duration::from_millis(5),
                    max_wait: Duration::from_millis(20),
                })),
                keys: keys.clone(),
                spelling: Arc::new(FakeSpelling::new("fi", SPELLED)),
                words: dir.path().join("config/learned-words"),
            },
            Arc::new(move |event| _ = tx.lock().unwrap().send(event)),
        )
        .unwrap();
        Self { app, events: Mutex::new(rx), dir, _scanner: scanner, ocr, models, api, keys }
    }

    fn set(&self, name: &str) -> String {
        self.app.create_set(name, "fi", "Nimetön").unwrap()
    }

    fn hold_reading(&self, hold: bool) {
        let (open, cv) = &*self.ocr.gate;
        *open.lock().unwrap() = !hold;
        cv.notify_all();
    }

    fn statuses(&self, set: &str) -> Vec<PageStatus> {
        self.app.set_view(set).unwrap().pages.into_iter().map(|p| p.status).collect()
    }

    fn pages(&self, set: &str) -> Vec<Uuid> {
        self.app.set_view(set).unwrap().pages.into_iter().map(|p| p.id).collect()
    }

    /// Waits for `ok`, for long enough that a slow machine gets there (GitHub's Windows runner
    /// takes five times as long as a Mac).
    fn wait(&self, what: &str, ok: impl Fn() -> bool) {
        let deadline = Instant::now() + Duration::from_secs(30);
        while !ok() {
            assert!(Instant::now() < deadline, "timed out waiting for {what}");
            std::thread::sleep(Duration::from_millis(10));
        }
    }

    fn scan(&self, set: &str) -> Uuid {
        let before = self.pages(set).len();
        self.wait("the scanner to be free", || matches!(self.app.scanner().status, ScannerStatus::Ready { .. }));
        self.app.scan(set, None).unwrap();
        self.wait("the scanned page", || self.pages(set).len() == before + 1);
        *self.pages(set).last().unwrap()
    }

    fn events(&self) -> Vec<Event> {
        self.events.lock().unwrap().try_iter().collect()
    }
}

#[test]
fn a_scanned_page_is_added_read_and_checked() {
    let h = Harness::new();
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!(detail.text, "Ensimmäinen rivi\nToinen rivi");
    assert!(!detail.typed);
    assert!(detail.issues.is_empty());
    let events = h.events();
    assert!(events.contains(&Event::Scanned { set: set.clone(), page, select: true }), "the first page is selected");
    let second = h.scan(&set);
    h.wait("the second page", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    assert!(h.events().contains(&Event::Scanned { set: set.clone(), page: second, select: false }));
    // The thumbnail is a JPEG, and the image file is in the set's pages folder.
    let thumb = h.app.thumbnail(&set, page, 160).unwrap();
    assert_eq!(&thumb[..2], &[0xff, 0xd8]);
    assert!(h.app.page_image(&set, page).unwrap().starts_with(h.dir.path().join("library/Kirjeet/pages")));
}

#[test]
fn scanning_goes_on_while_pages_are_read() {
    let h = Harness::new();
    let set = h.set("Pino");
    h.hold_reading(true);
    h.scan(&set);
    h.scan(&set);
    h.scan(&set);
    assert_eq!(h.statuses(&set), [PageStatus::Reading, PageStatus::Reading, PageStatus::Reading]);
    assert_eq!(h.app.reading().active, 3);
    h.hold_reading(false);
    h.wait("all pages read", || h.statuses(&set).iter().all(|s| *s == PageStatus::Ok));
    assert_eq!(h.app.reading().active, 0);
    assert_eq!(h.app.reading().done, 3);
}

#[test]
fn a_page_waits_for_its_language_pack() {
    let h = Harness::new();
    h.models.missing.lock().unwrap().insert("fin");
    let set = h.set("Odottaa");
    let page = h.scan(&set);
    h.wait("the page to wait", || h.statuses(&set) == [PageStatus::Waiting { model: "fin".into() }]);
    let reading = h.app.reading();
    assert_eq!((reading.waiting[0].language.as_str(), reading.waiting[0].pages), ("fi", 1));
    assert_eq!(reading.waiting[0].downloading, None, "not downloaded unasked");
    assert!(!h.app.languages().iter().find(|l| l.tag == "fi").unwrap().downloaded);
    h.app.download_model("fin").unwrap();
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    assert!(h.app.reading().waiting.is_empty());
    assert_eq!(h.app.page(&set, page).unwrap().status, PageStatus::Ok);
}

#[test]
fn a_failed_download_waits_for_retry() {
    let h = Harness::new();
    h.models.offline.store(true, Ordering::SeqCst);
    h.models.missing.lock().unwrap().insert("fin");
    let set = h.set("Odottaa");
    let page = h.scan(&set);
    h.wait("the page to wait", || h.statuses(&set) == [PageStatus::Waiting { model: "fin".into() }]);
    h.app.download_model("fin").unwrap();
    h.wait("the failure", || h.app.reading().waiting.first().is_some_and(|w| w.failed.is_some()));
    assert_eq!(h.statuses(&set), [PageStatus::Waiting { model: "fin".into() }]);
    let reading = h.app.reading();
    assert_eq!((reading.waiting[0].language.as_str(), reading.waiting[0].pages), ("fi", 1));
    assert_eq!(reading.waiting[0].failed.as_deref(), Some("offline"));
    // Scanning still works meanwhile, and the download isn't tried again unasked.
    h.scan(&set);
    h.wait("two pages waiting", || h.app.reading().waiting[0].pages == 2);
    assert!(h.app.reading().waiting[0].failed.is_some());
    // Retry.
    h.models.offline.store(false, Ordering::SeqCst);
    h.app.download_model("fin").unwrap();
    h.wait("the pages to be read", || h.statuses(&set).iter().all(|s| *s == PageStatus::Ok));
    assert!(h.app.reading().waiting.is_empty());
    assert_eq!(h.app.page(&set, page).unwrap().status, PageStatus::Ok);
}

#[test]
fn languages_are_downloaded_and_removed() {
    let h = Harness::new();
    h.models.missing.lock().unwrap().insert("swe");
    let downloaded = |tag: &str| h.app.languages().iter().find(|l| l.tag == tag).unwrap().downloaded;
    h.app.download_model("swe").unwrap();
    h.wait("the download", || downloaded("sv"));
    h.app.remove_model("swe").unwrap();
    assert!(!downloaded("sv"));
    assert!(h.app.remove_model("xxx").is_err());
}

#[test]
fn typed_text_is_saved_shortly_after_typing_stops() {
    let h = Harness::new();
    let set = h.set("Teksti");
    let page = h.scan(&set);
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.edit_page_text(&set, page, "Korjattu rivi".into()).unwrap();
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!((detail.text.as_str(), detail.typed), ("Korjattu rivi", true), "shown before it's saved");
    let manifest = h.dir.path().join("library/Teksti/scanman.json");
    h.wait("the autosave", || std::fs::read_to_string(&manifest).unwrap().contains("Korjattu rivi"));
    // Typing the recognized text back clears the edit.
    h.app.edit_page_text(&set, page, "Ensimmäinen rivi\nToinen rivi".into()).unwrap();
    h.app.flush_drafts();
    assert!(!std::fs::read_to_string(&manifest).unwrap().contains("Korjattu rivi"));
    assert!(!h.app.page(&set, page).unwrap().typed);
}

#[test]
fn turning_keeps_edited_text_and_reads_again() {
    let h = Harness::new();
    let set = h.set("Kääntö");
    let page = h.scan(&set);
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.edit_page_text(&set, page, "Oma teksti".into()).unwrap();
    let before = scanman_image::load(&h.app.page_image(&set, page).unwrap()).unwrap();
    let reads = *h.ocr.reads.lock().unwrap();
    h.app.rotate_page(&set, page, true).unwrap();
    let after = scanman_image::load(&h.app.page_image(&set, page).unwrap()).unwrap();
    assert_eq!((after.width(), after.height()), (before.height(), before.width()));
    h.wait("reading again", || *h.ocr.reads.lock().unwrap() == reads + 1 && h.statuses(&set) == [PageStatus::Ok]);
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!((detail.version, detail.text.as_str()), (1, "Oma teksti"));
    assert_eq!(std::fs::read_dir(h.dir.path().join("bin")).unwrap().count(), 1, "the old image is in the bin");
}

#[test]
fn the_page_rectangle_is_fitted_set_by_hand_and_reset() {
    let h = Harness::new();
    let set = h.set("Rajaus");
    let page = h.scan(&set);
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    assert_ne!(h.app.page(&set, page).unwrap().fit, PageFit::NotYet, "fitted when first read");
    let (w, h_px) = scanman_image::dimensions(&h.app.page_image(&set, page).unwrap()).unwrap();
    h.app.edit_page_text(&set, page, "Oma teksti".into()).unwrap();
    h.app.flush_drafts();
    let reads = *h.ocr.reads.lock().unwrap();
    let wanted = PageRect { x: 0.5, y: 0.5, width: 0.5, height: 0.5, angle: 2.0 };
    h.app.set_page_rect(&set, page, wanted).unwrap();
    // Cut through the made-up text, so the check may warn about its edges.
    let read = || !matches!(h.statuses(&set)[0], PageStatus::Reading);
    h.wait("reading again", || *h.ocr.reads.lock().unwrap() == reads + 1 && read());
    let (rw, rh) = *h.ocr.sizes.lock().unwrap().last().unwrap();
    assert_eq!(
        (rw, rh),
        ((w as f64 * 0.5).round() as u32, (h_px as f64 * 0.5).round() as u32),
        "only the page is read"
    );
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!((detail.fit, detail.text.as_str()), (PageFit::Hand, "Oma teksti"));
    assert!((detail.rect.width - 0.5).abs() < 1e-9 && (detail.rect.angle - 2.0).abs() < 1e-9, "{:?}", detail.rect);
    assert!(!h.app.thumbnail(&set, page, 120).unwrap().is_empty());
    // The same again changes nothing; reset fits it anew.
    h.app.set_page_rect(&set, page, wanted).unwrap();
    h.app.reset_page_rect(&set, page).unwrap();
    h.wait("fitted again", || h.app.page(&set, page).unwrap().fit != PageFit::Hand && read());
    assert_ne!(h.app.page(&set, page).unwrap().fit, PageFit::NotYet);
}

#[test]
fn several_pages_get_the_same_page_area() {
    let h = Harness::new();
    let set = h.set("Pino");
    let pages = [h.scan(&set), h.scan(&set), h.scan(&set)];
    h.wait("reading", || h.statuses(&set).iter().all(|s| *s == PageStatus::Ok));
    let wanted = PageRect { x: 0.45, y: 0.5, width: 0.6, height: 0.7, angle: 1.5 };
    h.app.set_page_rects(&set, &pages, wanted, pages[0]).unwrap();
    let read = || h.statuses(&set).iter().all(|s| !matches!(s, PageStatus::Reading));
    h.wait("read again", read);
    for page in pages {
        let detail = h.app.page(&set, page).unwrap();
        assert_eq!(detail.fit, PageFit::Hand);
        assert!((detail.rect.width - 0.6).abs() < 1e-9 && (detail.rect.x - 0.45).abs() < 1e-9, "{:?}", detail.rect);
    }
    h.app.reset_page_rects(&set, &pages[1..]).unwrap();
    h.wait("fitted again", || read() && pages[1..].iter().all(|&p| h.app.page(&set, p).unwrap().fit != PageFit::Hand));
    assert_eq!(h.app.page(&set, pages[0]).unwrap().fit, PageFit::Hand);
}

#[test]
fn a_rescan_replaces_the_image_and_its_text() {
    let h = Harness::new();
    let set = h.set("Uudelleen");
    let page = h.scan(&set);
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.edit_page_text(&set, page, "Oma teksti".into()).unwrap();
    h.app.flush_drafts();
    assert!(h.app.page(&set, page).unwrap().typed);
    h.app.scan(&set, Some(page)).unwrap();
    h.wait("the new image", || h.app.page(&set, page).unwrap().version == 1);
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!(detail.text, "Ensimmäinen rivi\nToinen rivi");
    assert!(!detail.typed);
    assert_eq!(h.pages(&set), [page]);
}

#[test]
fn issues_mark_edges_and_can_be_dismissed() {
    let h = Harness::new();
    *h.ocr.at_edge.lock().unwrap() = true;
    let set = h.set("Reuna");
    let page = h.scan(&set);
    // Text at the top of an area inside the scan is no warning: nothing is cut off there.
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    // The area reaching the scan's border, text right at it is.
    h.app.set_page_rect(&set, page, PageRect::FULL).unwrap();
    h.wait("reading again", || h.statuses(&set) == [PageStatus::Error]);
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!(detail.edges.top, Some(Severity::Error));
    assert_eq!(detail.issues.len(), 1);
    h.app.set_issue_dismissed(&set, page, 0, true).unwrap();
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!((detail.status, detail.edges.top), (PageStatus::Ok, None));
    assert!(detail.issues[0].dismissed);
    h.app.set_issue_dismissed(&set, page, 0, false).unwrap();
    assert_eq!(h.app.page(&set, page).unwrap().status, PageStatus::Error);
}

#[test]
fn pages_move_and_are_removed() {
    let h = Harness::new();
    let set = h.set("Järjestys");
    let (a, b, c) = (h.scan(&set), h.scan(&set), h.scan(&set));
    h.app.move_pages(&set, &[2], 0).unwrap();
    assert_eq!(h.pages(&set), [c, a, b]);
    h.app.remove_pages(&set, &[a]).unwrap();
    assert_eq!(h.pages(&set), [c, b]);
    assert_eq!(h.app.page(&set, a).unwrap_err().code, ErrorCode::NoPage);
    assert_eq!(h.app.set_view(&set).unwrap().pages[1].number, 2);
    // Several at once; a break set before a page after a removed one is guessed again.
    let (d, e) = (h.scan(&set), h.scan(&set));
    h.app.set_page_break(&set, e, true).unwrap();
    h.app.remove_pages(&set, &[b, d]).unwrap();
    assert_eq!(h.pages(&set), [c, e]);
    assert!(h.app.document(&set).unwrap().breaks.iter().all(|b| !b.set));
}

#[test]
fn a_page_removed_while_read_is_left_alone() {
    let h = Harness::new();
    let set = h.set("Poisto");
    h.hold_reading(true);
    let page = h.scan(&set);
    h.wait("reading to start", || h.app.reading().active == 1);
    h.app.remove_pages(&set, &[page]).unwrap();
    h.hold_reading(false);
    h.wait("the reader to finish", || h.app.reading().active == 0);
    assert!(h.pages(&set).is_empty());
}

#[test]
fn sets_are_made_renamed_and_deleted() {
    let h = Harness::new();
    let a = h.set("Kirjeet");
    let b = h.set("Kirjeet");
    assert_ne!(a, b);
    assert_eq!(h.app.set_view(&a).unwrap().name, "Kirjeet");
    assert_eq!(h.app.set_view(&b).unwrap().name, "Kirjeet 2");
    let untitled = h.app.create_set("", "und", "Nimetön").unwrap();
    assert_eq!(h.app.set_view(&untitled).unwrap().name, "Nimetön");
    assert_eq!(h.app.last_language(), "und", "new sets start in the last language chosen");
    let page = h.scan(&a);
    let renamed = h.app.rename_set(&a, "Kirjeet: 1950").unwrap();
    assert_eq!(renamed, a, "the id stays");
    assert!(h.dir.path().join("library/Kirjeet- 1950/scanman.json").is_file());
    assert_eq!(h.app.set_view(&renamed).unwrap().name, "Kirjeet: 1950");
    assert_eq!(h.pages(&renamed), [page]);
    h.wait("reading after the rename", || h.statuses(&renamed) == [PageStatus::Ok]);
    assert_eq!(h.app.rename_set(&b, "Kirjeet: 1950").unwrap_err().code, ErrorCode::SetExists);
    h.app.delete_set(&renamed).unwrap();
    let names: Vec<String> = h.app.sets().into_iter().map(|s| s.name).collect();
    assert_eq!(names, ["Kirjeet 2", "Nimetön"]);
    h.app.set_language(&b, "sv-SE").unwrap();
    assert_eq!(h.app.set_view(&b).unwrap().language, "sv-SE");
    assert_eq!(h.app.create_set("X", "not a tag", "").unwrap_err().code, ErrorCode::UnsupportedLanguage);
}

#[test]
fn renaming_a_set_back_while_a_page_is_read_carries_on() {
    let h = Harness::new();
    let set = h.set("Kirjeet");
    h.hold_reading(true);
    let page = h.scan(&set);
    h.wait("the reading to start", || h.statuses(&set) == [PageStatus::Reading]);
    h.app.rename_set(&set, "Kirjeet 1950").unwrap();
    h.app.rename_set(&set, "Kirjeet").unwrap();
    assert_eq!(h.statuses(&set), [PageStatus::Reading], "no hang, still reading");
    h.hold_reading(false);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    assert_eq!(h.pages(&set), [page]);
}

#[test]
fn a_scan_lands_in_its_set_even_if_the_set_is_renamed_meanwhile() {
    let mut scanner = FakeBackend::default();
    scanner.duration = Duration::from_millis(400);
    let h = Harness::with_scanner(scanner);
    let set = h.set("Kirjeet");
    h.wait("the scanner", || matches!(h.app.scanner().status, ScannerStatus::Ready { .. }));
    h.app.scan(&set, None).unwrap();
    h.app.rename_set(&set, "Kirjeet 1950").unwrap();
    h.wait("the scanned page", || h.pages(&set).len() == 1);
    assert_eq!(h.app.set_view(&set).unwrap().name, "Kirjeet 1950");
}

#[test]
fn two_quick_turns_both_happen() {
    let h = Harness::new();
    let set = h.set("Kääntö");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    let version = h.app.page(&set, page).unwrap().version;
    std::thread::scope(|s| {
        let turns: Vec<_> = (0..2).map(|_| s.spawn(|| h.app.rotate_page(&set, page, true))).collect();
        for turn in turns {
            turn.join().unwrap().unwrap();
        }
    });
    assert_eq!(h.app.page(&set, page).unwrap().version, version + 2);
}

#[test]
fn without_a_scanner_it_says_so_until_one_appears() {
    let scanner = FakeBackend::without_devices();
    let h = Harness::with_scanner(scanner.clone());
    let set = h.set("Ei skanneria");
    h.wait("no scanner", || h.app.scanner().status == ScannerStatus::NoScanner);
    assert_eq!(h.app.scan(&set, None).unwrap_err().code, ErrorCode::NoScanner);
    scanner.add_device(FakeBackend::device());
    h.wait("the scanner", || matches!(h.app.scanner().status, ScannerStatus::Ready { .. }));
    assert_eq!(h.app.scanner().scanners.len(), 1);
    h.scan(&set);
    scanner.remove_device(&FakeBackend::device().id);
    h.wait("no scanner again", || h.app.scanner().status == ScannerStatus::NoScanner);
}

#[test]
fn a_failed_or_cancelled_scan_adds_nothing() {
    let mut scanner = FakeBackend::default();
    scanner.duration = Duration::from_millis(600);
    let h = Harness::with_scanner(scanner.clone());
    let set = h.set("Virhe");
    scanner.fail_next(ScanError::Failed("paperitukos".into()));
    h.app.scan(&set, None).unwrap();
    assert_eq!(h.app.scan(&set, None).unwrap_err().code, ErrorCode::ScannerBusy);
    h.wait("the failure", || {
        h.events().iter().any(|e| matches!(e, Event::Error(err) if err.code == ErrorCode::ScanFailed))
    });
    h.wait("the scanner to be free", || matches!(h.app.scanner().status, ScannerStatus::Ready { .. }));
    h.app.scan(&set, None).unwrap();
    h.wait("scanning", || matches!(h.app.scanner().status, ScannerStatus::Scanning { .. }));
    h.app.cancel_scan();
    h.wait("the scanner to be free", || matches!(h.app.scanner().status, ScannerStatus::Ready { .. }));
    assert!(h.pages(&set).is_empty());
    h.app.set_scan_settings(600, true, None);
    let settings = std::fs::read_to_string(h.dir.path().join("config/settings.json")).unwrap();
    assert!(settings.contains("600"));
    assert_eq!((h.app.scanner().dpi, h.app.scanner().color), (600, true));
}

#[test]
fn opening_a_set_reads_its_unread_pages() {
    let h = Harness::new();
    let set = h.set("Avaus");
    h.models.offline.store(true, Ordering::SeqCst);
    h.models.missing.lock().unwrap().insert("fin");
    h.scan(&set);
    h.wait("waiting", || matches!(h.statuses(&set)[..], [PageStatus::Waiting { .. }]));
    // Still waiting after opening the set again: not queued twice.
    h.app.open_set(&set).unwrap();
    assert_eq!(h.app.reading().waiting[0].pages, 1);
    assert_eq!(h.app.reading().active, 0);
}

// MARK: AI assist

#[test]
fn the_api_key_is_saved_tested_and_removed() {
    let h = Harness::new();
    assert!(!h.app.ai_key().saved);
    assert_eq!(h.app.test_ai_key(None).unwrap_err().code, ErrorCode::AiNoKey);
    assert!(h.api.requests().is_empty(), "nothing sent without a key");

    h.api.push(MockReply::error(401, "invalid x-api-key"));
    let error = h.app.test_ai_key(Some("  sk-ant-typed  ")).unwrap_err();
    assert_eq!((error.code, error.detail.as_str()), (ErrorCode::AiInvalidKey, "invalid x-api-key"));
    assert_eq!(h.api.requests()[0].header("x-api-key"), Some("sk-ant-typed"), "a typed key is tested as typed");

    h.app.save_ai_key(" sk-ant-saved\n").unwrap();
    assert_eq!(h.keys.get().unwrap().as_deref(), Some("sk-ant-saved"));
    assert!(h.app.ai_key().saved);
    h.api.push(MockReply::json(200, serde_json::json!({"id": "claude-opus-5-5"})));
    h.app.test_ai_key(None).unwrap();
    assert_eq!(h.api.requests()[1].header("x-api-key"), Some("sk-ant-saved"));

    h.app.remove_ai_key().unwrap();
    assert!(!h.app.ai_key().saved && h.keys.get().unwrap().is_none());
    assert_eq!(h.app.save_ai_key("   ").unwrap_err().code, ErrorCode::AiNoKey);
}

/// Claude's streamed answer with `text` and `figures` as the structured reply.
fn ai_reply(text: &str, figures: serde_json::Value) -> MockReply {
    let reply = serde_json::json!({"transcription": text, "figures": figures}).to_string();
    let event = |kind: &str, body: serde_json::Value| (kind.to_owned(), body);
    let mut events = vec![
        event("message_start", serde_json::json!({"type": "message_start", "message": {"id": "msg_1"}})),
        event(
            "content_block_start",
            serde_json::json!({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}),
        ),
    ];
    for piece in reply.as_bytes().chunks(9) {
        let piece = String::from_utf8_lossy(piece);
        events.push(event("content_block_delta", serde_json::json!({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": piece}})));
    }
    events.push(event("content_block_stop", serde_json::json!({"type": "content_block_stop", "index": 0})));
    events.push(event(
        "message_delta",
        serde_json::json!({"type": "message_delta", "delta": {"stop_reason": "end_turn"}}),
    ));
    events.push(event("message_stop", serde_json::json!({"type": "message_stop"})));
    let events: Vec<(&str, serde_json::Value)> = events.iter().map(|(k, v)| (k.as_str(), v.clone())).collect();
    MockReply::events(&events)
}

#[test]
fn improving_with_ai_puts_claudes_text_in_place_and_undo_brings_the_old_back() {
    use scanman_app::views::TextAction;

    let h = Harness::new();
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    assert!(h.api.requests().is_empty(), "nothing is sent unasked");
    assert_eq!(h.app.improve_with_ai(&set, &[page]).unwrap_err().code, ErrorCode::AiNoKey);
    let read = h.app.page(&set, page).unwrap().text;

    h.app.save_ai_key("sk-ant-made-up").unwrap();
    h.api.push(ai_reply(
        "Hyvä ystävä,\n![Leima](figure:1)\nTerveisin [?]",
        serde_json::json!([{"number": 1, "description": "Leima", "x": 0.6, "y": 0.8, "width": 0.3, "height": 0.1}]),
    ));
    h.events();
    h.app.improve_with_ai(&set, &[page]).unwrap();
    h.wait("Claude's text", || h.app.page(&set, page).unwrap().improving.is_none());
    let detail = h.app.page(&set, page).unwrap();
    assert!(
        detail.text.starts_with("Hyvä ystävä,\n![Leima](figure:") && !detail.text.contains("figure:1)"),
        "{}",
        detail.text
    );
    assert!(!detail.typed, "Claude's text isn't typed");
    assert_eq!(detail.areas.len(), 1, "the picture Claude found");
    let events = h.events();
    assert!(events.iter().any(|e| matches!(e, Event::Improving { .. })), "progress is told");
    assert!(events.iter().any(|e| matches!(e, Event::Document { .. })), "the document follows");
    assert!(h.app.document(&set).unwrap().text.starts_with("Hyvä ystävä,"));

    let request = h.api.requests()[0].json();
    let user = &request["messages"][0]["content"];
    assert_eq!(user[0]["source"]["media_type"], "image/jpeg");
    assert!(user[1]["text"].as_str().unwrap().contains("Ensimmäinen rivi\nToinen rivi"), "the text goes as a hint");

    // One step to undo: the text read before, and no area of Claude's.
    assert_eq!(h.app.set_view(&set).unwrap().undo, Some(Undoable::Text(TextAction::Improve)));
    h.app.undo(&set).unwrap();
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!(detail.text, read);
    assert!(detail.areas.is_empty());
    h.app.redo(&set).unwrap();
    let improved = h.app.page(&set, page).unwrap().text;
    assert!(improved.starts_with("Hyvä ystävä,"));

    // A refusal leaves the text as it is.
    h.api.push(MockReply::events(&[
        ("message_start", serde_json::json!({"type": "message_start", "message": {}})),
        ("message_delta", serde_json::json!({"type": "message_delta", "delta": {"stop_reason": "refusal", "stop_details": {"type": "refusal", "category": "cyber"}}})),
        ("message_stop", serde_json::json!({"type": "message_stop"})),
    ]));
    h.events();
    h.app.improve_with_ai(&set, &[page]).unwrap();
    h.wait("the refusal", || {
        h.events().iter().any(|e| matches!(e, Event::Error(e) if e.code == ErrorCode::AiRefused && e.page == Some(1)))
    });
    assert_eq!(h.app.page(&set, page).unwrap().text, improved, "the text stays");
}

#[test]
fn an_improved_page_is_marked_and_not_warned_of_as_hard_to_read() {
    let h = Harness::new();
    h.ocr.unsure.store(true, Ordering::SeqCst);
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    let other = h.scan(&set);
    h.wait("the pages to be read", || h.statuses(&set) == [PageStatus::Warning, PageStatus::Warning]);
    let improved = || h.app.set_view(&set).unwrap().pages.iter().map(|p| p.improved).collect::<Vec<_>>();
    assert_eq!(improved(), [false, false]);

    // One succeeds, one fails: only the first is marked, and only its warning goes.
    h.app.save_ai_key("sk-ant-made-up").unwrap();
    h.api.push(ai_reply("Hyvä ystävä,", serde_json::json!([])));
    h.app.improve_with_ai(&set, &[page]).unwrap();
    h.wait("Claude's text", || improved()[0]);
    h.api.push(MockReply::error(400, "no"));
    h.app.improve_with_ai(&set, &[other]).unwrap();
    h.wait("the failure", || h.app.page(&set, other).unwrap().improving.is_none());
    assert_eq!(improved(), [true, false]);
    assert_eq!(h.statuses(&set), [PageStatus::Ok, PageStatus::Warning]);
    assert!(h.app.page(&set, page).unwrap().issues[0].dismissed, "dismissed, so it can be restored");

    // Undo takes the mark and the dismissal back too, Redo brings them again.
    h.app.undo(&set).unwrap();
    assert_eq!((improved()[0], &h.statuses(&set)[0]), (false, &PageStatus::Warning));
    h.app.redo(&set).unwrap();
    assert_eq!((improved()[0], &h.statuses(&set)[0]), (true, &PageStatus::Ok));

    // Corrected by hand, it's still Claude's; turned, its text stays, so the warning stays away.
    h.app.edit_page_text(&set, page, "Hyvä ystäväni,".into()).unwrap();
    h.app.flush_drafts();
    assert!(improved()[0]);
    let reads = *h.ocr.reads.lock().unwrap();
    h.app.rotate_page(&set, page, true).unwrap();
    h.wait("the turned page to be read", || {
        *h.ocr.reads.lock().unwrap() > reads && h.statuses(&set)[0] == PageStatus::Ok
    });
    assert_eq!(h.app.page(&set, page).unwrap().issues.len(), 1, "found again, and dismissed");
    assert!(improved()[0]);

    // Read Again: the recognized text is back, and so is the warning.
    h.app.read_page(&set, page).unwrap();
    assert!(!improved()[0]);
    h.wait("the page to be read again", || h.statuses(&set)[0] == PageStatus::Warning);
}

/// A set of `n` pages read, and a key saved.
fn pages_to_improve(h: &Harness, n: usize) -> (String, Vec<Uuid>) {
    let set = h.set("Kirjeet");
    let pages: Vec<Uuid> = (0..n).map(|_| h.scan(&set)).collect();
    h.wait("the pages to be read", || h.statuses(&set).iter().all(|s| *s == PageStatus::Ok));
    h.app.save_ai_key("sk-ant-made-up").unwrap();
    (set, pages)
}

#[test]
fn a_limited_run_waits_and_reads_every_page() {
    let h = Harness::new();
    let (set, pages) = pages_to_improve(&h, 7);
    // The first ones sent are limited; each is sent again after the pause.
    for _ in 0..4 {
        h.api.push(MockReply::error(429, "slow down").header("retry-after", "0.2"));
    }
    for _ in 0..7 {
        h.api.push(ai_reply("Hyvä ystävä,", serde_json::json!([])));
    }
    h.events();
    h.app.improve_with_ai(&set, &pages).unwrap();
    let view = h.app.set_view(&set).unwrap();
    assert_eq!(view.pages.iter().filter(|p| p.ai_waiting).count(), 3, "four at a time");
    let run = || h.app.set_view(&set).unwrap().ai.unwrap();
    h.wait("the pause", || run().paused == Some(ErrorCode::AiRateLimited));
    h.wait("the run", || run().left == 0);
    let run = run();
    assert_eq!((run.total, run.done, run.failed.len(), run.paused), (7, 7, 0, None));
    assert!(h.app.set_view(&set).unwrap().pages.iter().all(|p| p.improved));
    assert_eq!(h.api.requests().len(), 11);
    assert!(!h.events().iter().any(|e| matches!(e, Event::Error(_))), "nothing to tell");
    h.app.close_ai_run(&set);
    assert!(h.app.set_view(&set).unwrap().ai.is_none());
}

#[test]
fn failed_pages_are_listed_until_they_are_tried_again() {
    let h = Harness::new();
    let (set, pages) = pages_to_improve(&h, 3);
    for _ in 0..3 {
        h.api.push(MockReply::error(400, "no"));
    }
    h.app.improve_with_ai(&set, &pages).unwrap();
    let run = || h.app.set_view(&set).unwrap().ai.unwrap();
    h.wait("the run", || run().left == 0);
    assert_eq!(run().failed.iter().map(|f| f.error.page).collect::<Vec<_>>(), [Some(1), Some(2), Some(3)]);
    assert!(h.app.set_view(&set).unwrap().pages.iter().all(|p| !p.improved));

    // Two tried again: the third is still listed.
    h.api.push(ai_reply("Hyvä ystävä,", serde_json::json!([])));
    h.api.push(ai_reply("Hyvä ystävä,", serde_json::json!([])));
    h.app.improve_with_ai(&set, &pages[..2]).unwrap();
    h.wait("the retry", || run().left == 0);
    assert_eq!((run().total, run().done), (2, 2));
    assert_eq!(run().failed.iter().map(|f| f.page).collect::<Vec<_>>(), [pages[2]]);
}

#[test]
fn a_spend_limit_ends_the_run_without_sending_the_rest() {
    let h = Harness::new();
    let (set, pages) = pages_to_improve(&h, 7);
    for _ in 0..7 {
        h.api.push(MockReply::error(402, "billing"));
    }
    h.app.improve_with_ai(&set, &pages).unwrap();
    let run = || h.app.set_view(&set).unwrap().ai.unwrap();
    h.wait("the run", || run().left == 0);
    assert_eq!(run().failed.len(), 7);
    assert!(run().failed.iter().all(|f| f.error.code == ErrorCode::AiSpendLimit));
    assert!(h.api.requests().len() <= 4, "those waiting aren't sent");
}

#[test]
fn a_run_that_gets_nowhere_gives_up() {
    let h = Harness::new();
    let (set, pages) = pages_to_improve(&h, 6);
    for _ in 0..60 {
        h.api.push(MockReply::error(529, "busy"));
    }
    h.app.improve_with_ai(&set, &pages).unwrap();
    let run = || h.app.set_view(&set).unwrap().ai.unwrap();
    h.wait("the run", || run().left == 0);
    assert_eq!((run().done, run().failed.len()), (0, 6));
    assert!(run().failed.iter().all(|f| f.error.code == ErrorCode::AiOverloaded));
}

#[test]
fn a_run_is_stopped_and_text_typed_while_waiting_stays() {
    let h = Harness::new();
    let (set, pages) = pages_to_improve(&h, 6);
    for _ in 0..4 {
        h.api.push(MockReply::error(429, "slow down").header("retry-after", "0.3"));
    }
    for _ in 0..5 {
        h.api.push(ai_reply("Hyvä ystävä,", serde_json::json!([])));
    }
    h.app.improve_with_ai(&set, &pages).unwrap();
    let run = || h.app.set_view(&set).unwrap().ai;
    h.wait("the pause", || run().unwrap().paused.is_some());
    h.app.edit_page_text(&set, pages[5], "Oma teksti".into()).unwrap();
    h.wait("the run", || run().unwrap().left == 0);
    assert_eq!(h.app.page(&set, pages[5]).unwrap().text, "Oma teksti");
    let failed = run().unwrap().failed;
    assert_eq!((failed.len(), failed[0].page, failed[0].error.code), (1, pages[5], ErrorCode::AiPageChanged));

    // Stopped in a pause: nothing more is sent, and nothing is told.
    h.app.close_ai_run(&set);
    for _ in 0..2 {
        h.api.push(MockReply::error(429, "slow down").header("retry-after", "0.3"));
    }
    h.app.improve_with_ai(&set, &pages[..2]).unwrap();
    h.wait("the pause", || run().unwrap().paused.is_some());
    h.wait("both to wait", || h.app.set_view(&set).unwrap().pages.iter().filter(|p| p.ai_waiting).count() == 2);
    let sent = h.api.requests().len();
    h.app.stop_ai_run(&set);
    assert!(run().is_none());
    std::thread::sleep(Duration::from_millis(500));
    assert_eq!(h.api.requests().len(), sent);
}

#[test]
fn a_gap_is_located_on_the_page() {
    let h = Harness::new();
    let set = h.set("Aukot");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    // The fake scan's rows of writing are wherever its made-up pixels make them: this checks
    // only that a place is found on its row (`gaps::locate` itself is tested in the core).
    let text = "Ensimmäinen rivi\nToinen [?]";
    let at = h.app.locate_gap(&set, page, text, 1, 7).unwrap();
    assert!(
        at.focus.x > at.row.x && at.focus.x < at.row.max_x() && (at.focus.y - at.row.mid_y()).abs() < 1e-9,
        "{at:?}"
    );
    assert_eq!(h.app.locate_gap(&set, page, text, 1, 7).unwrap(), at, "the rows are kept");
}

#[test]
fn suggested_details_fill_the_empty_ones_and_the_rest_is_shown() {
    let h = Harness::new();
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    h.app
        .edit_page_text(
            &set,
            page,
            "# Kirje\n\nHämeenlinna 14.3.1987\n\nHyvä Liisa, kiitos.\n\nTerveisin Aino Esimerkki".into(),
        )
        .unwrap();
    h.app.flush_drafts();
    assert_eq!(h.app.suggest_details(&set).unwrap_err().code, ErrorCode::AiNoKey);
    assert!(h.api.requests().is_empty(), "nothing is sent unasked");

    h.app.save_ai_key("sk-ant-made-up").unwrap();
    let mut details = h.app.details(&set).unwrap();
    details.description = "Oma kuvaus".into();
    h.app.set_details(&set, details).unwrap();
    let reply = serde_json::json!({
        "description": "Kirje ystävälle.",
        "keywords": ["kirje", "Hämeenlinna"],
        "author": {"value": "Aino Esimerkki", "evidence": "Terveisin Aino Esimerkki", "basis": "signature"},
        "date": {"value": "14.3.1987", "evidence": "Hämeenlinna 14.3.1987", "basis": "dateline"}
    });
    h.api.push(MockReply::text_stream(&reply.to_string()));
    let got = h.app.suggest_details(&set).unwrap();
    assert_eq!((got.details.author.as_str(), got.details.date.as_str()), ("Aino Esimerkki", "1987-03-14"));
    assert_eq!(got.details.keywords, "kirje, Hämeenlinna");
    assert_eq!(got.details.description, "Oma kuvaus", "written details stay");
    let leftover = got.leftover.unwrap();
    assert_eq!(leftover.description, "Kirje ystävälle.");
    assert_eq!(h.app.details(&set).unwrap(), got.details, "saved");
    let sent = h.api.requests()[0].json();
    let user = sent["messages"][0]["content"].as_str().unwrap();
    assert!(user.contains("<document>\nKirje\n\nHämeenlinna 14.3.1987"), "plain text, no heading marks: {user}");
    assert_eq!(h.app.accept_details_suggestion(&set, leftover).unwrap().description, "Kirje ystävälle.");
}

/// The Finnish words the fake spelling knows.
const SPELLED: &[&str] =
    &["hyvä", "liisa", "kiitos", "kirjeestä", "menimme", "linja-autolla", "kaupunkiin", "terveiset", "aino"];

#[test]
fn spelling_marks_unknown_words_learns_ignores_and_joins_lines() {
    let h = Harness::new();
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    let words = |list: &[&str]| list.iter().map(|w| (*w).to_owned()).collect::<Vec<_>>();
    let checked = h
        .app
        .check_spelling(&set, Some(page), words(&["Hyvä", "Liisa", "Virtasalo", "kirjeesta", "Virtasalo"]))
        .unwrap();
    assert_eq!(checked.language.as_deref(), Some("fi"));
    assert_eq!(checked.unknown, ["Virtasalo", "kirjeesta"], "each unknown word once");
    assert_eq!(h.app.spelling_suggestions(&set, Some(page), "kirjeesta").unwrap(), ["kirjeestä"]);

    // Learn Word: in every set of the language. Ignore: in this set only.
    h.app.learn_word(&set, Some(page), "Virtasalo").unwrap();
    h.app.ignore_word(&set, "kirjeesta").unwrap();
    let other = h.set("Muut");
    let ask = |set: &str| h.app.check_spelling(set, None, words(&["Virtasalo", "kirjeesta"])).unwrap().unknown;
    assert!(ask(&set).is_empty());
    assert_eq!(ask(&other), ["kirjeesta"]);
    let learned = h.dir.path().join("config/learned-words/fi.txt");
    assert_eq!(std::fs::read_to_string(learned).unwrap(), "Virtasalo\n");

    // No dictionary for the language: nothing is marked.
    h.app.set_language(&other, "sv").unwrap();
    let none = h.app.check_spelling(&other, None, words(&["kirjeesta"])).unwrap();
    assert_eq!((none.language, none.unknown.len()), (None, 0));

    // Joining (the preview, the exports) asks the dictionary about words broken over two lines.
    h.app.edit_page_text(&set, page, "Menimme linja-\nautolla kau-\npunkiin.".into()).unwrap();
    assert!(h.app.preview(&set).unwrap().contains("Menimme linja-autolla kaupunkiin."));
    assert_eq!(h.app.document(&set).unwrap().text, "Menimme linja-\nautolla kau-\npunkiin.", "kept as read");
}

#[test]
fn the_document_is_the_pages_texts_and_each_break_continues_or_not() {
    use scanman_app::views::BreakAction;
    use scanman_core::page_breaks::PageBreak;

    let h = Harness::new();
    let set = h.set("Kirjeet");
    let first = h.scan(&set);
    let second = h.scan(&set);
    h.wait("the pages to be read", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    h.app.edit_page_text(&set, first, "Hyvä Liisa,\n\nkiitos kirjees-".into()).unwrap();
    h.app.edit_page_text(&set, second, "tä. Terveisin\nAino".into()).unwrap();
    let doc = h.app.document(&set).unwrap();
    assert_eq!(doc.pages, vec![first, second]);
    assert_eq!(doc.text, "Hyvä Liisa,\n\nkiitos kirjees-\n\u{E000}2\ntä. Terveisin\nAino", "as read");
    assert_eq!(doc.breaks, [PageBreak { continues: true, set: false }], "guessed");
    assert!(h.app.set_view(&set).unwrap().pages[1].continues);

    // Typing in the document goes to the page it's typed in.
    h.app.edit_document_text(&set, &doc.text.replace("Aino", "Aino Esimerkki"), &doc.pages).unwrap();
    h.app.flush_drafts();
    assert_eq!(h.app.page(&set, second).unwrap().text, "tä. Terveisin\nAino Esimerkki");
    assert_eq!(h.app.page(&set, first).unwrap().text, "Hyvä Liisa,\n\nkiitos kirjees-");
    assert!(h.app.preview(&set).unwrap().contains("kiitos kirjeestä. Terveisin Aino Esimerkki"));

    // A break kept on the marker, undone and redone.
    h.app.set_page_break(&set, second, false).unwrap();
    assert_eq!(h.app.document(&set).unwrap().breaks, [PageBreak { continues: false, set: true }]);
    assert!(h.app.preview(&set).unwrap().contains("kiitos kirjees-"));
    assert_eq!(h.app.set_view(&set).unwrap().undo, Some(Undoable::Breaks(BreakAction::Keep)));
    h.app.undo(&set).unwrap();
    assert_eq!(h.app.document(&set).unwrap().breaks, [PageBreak { continues: true, set: false }]);
    h.app.redo(&set).unwrap();
    assert!(!h.app.document(&set).unwrap().breaks[0].continues);

    // Join Paragraphs Across Pages for the selected pages.
    h.app.set_page_breaks(&set, &[first, second], true).unwrap();
    assert_eq!(h.app.document(&set).unwrap().breaks, [PageBreak { continues: true, set: true }]);
    assert_eq!(h.app.set_view(&set).unwrap().undo, Some(Undoable::Breaks(BreakAction::Join)));
}

#[test]
fn the_preview_renders_the_text_with_the_sets_image_areas() {
    let h = Harness::new();
    let set = h.set("Esikatselu");
    let first = h.scan(&set);
    let second = h.scan(&set);
    h.wait("the pages to be read", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    h.app.edit_page_text(&set, first, "# Otsikko\n\nTeksti.".into()).unwrap();
    h.app.edit_page_text(&set, second, "![Kartta](figure:eiole)".into()).unwrap();
    let html = h.app.preview(&set).unwrap();
    assert!(html.contains("<h1 data-sourcepos=\"1:1-1:9\">Otsikko</h1>"), "{html}");
    assert!(html.contains("class=\"page-marker\" data-page=\"2\""), "{html}");
    assert!(html.contains("<span class=\"missing-figure\" data-figure=\"eiole\">Kartta</span>"), "{html}");
    assert_eq!(h.app.preview("ei-ole").unwrap_err().code, ErrorCode::NoSet);
}

#[test]
fn read_again_goes_back_to_the_recognized_text_and_filling_gaps_isnt_typing() {
    let h = Harness::new();
    let set = h.set("Lue uudelleen");
    let page = h.scan(&set);
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.edit_page_text(&set, page, "Oma [?] teksti".into()).unwrap();
    h.app.flush_drafts();
    assert!(h.app.page(&set, page).unwrap().typed);
    h.app.fill_page_gaps(&set, page, "Oma hyvä teksti").unwrap();
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!((detail.text.as_str(), detail.typed), ("Oma hyvä teksti", true), "typed stays typed");
    h.app.read_page(&set, page).unwrap();
    h.wait("reading", || h.statuses(&set) == [PageStatus::Ok]);
    let detail = h.app.page(&set, page).unwrap();
    assert_eq!((detail.text.as_str(), detail.typed), ("Ensimmäinen rivi\nToinen rivi", false));
    h.app.fill_page_gaps(&set, page, "Ensimmäinen rivi\nToinen rivi täytetty").unwrap();
    assert!(!h.app.page(&set, page).unwrap().typed, "filling gaps isn't typing");
}

#[test]
fn read_again_replaces_only_that_pages_text_in_the_document() {
    let h = Harness::new();
    let set = h.set("Osuudet");
    let first = h.scan(&set);
    let second = h.scan(&set);
    h.wait("the pages to be read", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    h.app.edit_page_text(&set, first, "# Alku\n\nEnsimmäinen sivu.".into()).unwrap();
    h.app.edit_page_text(&set, second, "# Loppu\n\nToinen sivu.".into()).unwrap();
    let doc = h.app.document(&set).unwrap();
    h.app
        .edit_document_text(&set, &doc.text.replace("Ensimmäinen sivu.", "Ensimmäinen sivu, korjattu."), &doc.pages)
        .unwrap();
    h.app.flush_drafts();

    h.app.read_page(&set, second).unwrap();
    h.wait("the page to be read again", || {
        h.app.document(&set).unwrap().text.ends_with("Ensimmäinen rivi\nToinen rivi")
    });
    let text = h.app.document(&set).unwrap().text;
    assert!(text.contains("korjattu") && !text.contains("# Loppu"), "only page 2's text: {text:?}");
}

#[test]
fn the_scan_follows_the_document_text_by_its_words() {
    let h = Harness::new();
    let set = h.set("Seuranta");
    let first = h.scan(&set);
    let second = h.scan(&set);
    h.wait("the pages to be read", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    h.app.edit_page_text(&set, first, "# Alku\n\nEnsimmäinen rivi".into()).unwrap();
    h.app.edit_page_text(&set, second, "# Loppu\n\nToinen rivi".into()).unwrap();
    let text = h.app.document(&set).unwrap().text;
    let places = h.app.scan_places(&set, &text).unwrap();
    let by_line: Vec<_> = places.iter().map(|p| (p.line, p.page, p.marker)).collect();
    // "# Alku", "Ensimmäinen rivi", page 2's marker, "# Loppu" and "Toinen rivi".
    assert_eq!(by_line, [(0, 1, false), (2, 1, false), (3, 2, true), (4, 2, false), (6, 2, false)], "{text:?}");
    // The heading isn't on the scan: by how far through the page it is (its start).
    assert!(places[0].y < 0.41, "{}", places[0].y);
    // The paragraphs are found by their words on their own pages' scans.
    assert!((places[1].y - 0.4).abs() < 0.03, "{}", places[1].y);
    assert!((places[4].y - 0.45).abs() < 0.03, "{}", places[4].y);
}

#[test]
fn image_areas_are_drawn_changed_removed_and_undone() {
    use scanman_app::views::AreaAction;
    use scanman_core::geometry::Quad;

    let h = Harness::new();
    let set = h.set("Alueet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.edit_page_text(&set, page, "Ensimmäinen rivi\nToinen rivi (korjattu)".into()).unwrap();

    // Between the two lines (0.4 and 0.45 from the top).
    let id = h.app.add_figure(&set, page, Quad::from_rect(Rect::new(0.2, 0.42, 0.4, 0.02)), None, "Kuva").unwrap();
    let text = h.app.page(&set, page).unwrap().text;
    assert_eq!(text, format!("Ensimmäinen rivi\n![Kuva](figure:{id})\nToinen rivi (korjattu)"));
    assert_eq!(h.app.set_view(&set).unwrap().undo, Some(Undoable::Area(AreaAction::Add)));

    let bad = h.app.update_figure(&set, page, &id, Quad::from_rect(Rect::new(0.2, 0.42, 0.001, 0.02)));
    assert_eq!(bad.unwrap_err().code, scanman_app::ErrorCode::NoArea);
    assert!(!h.app.fit_figure(&set, page, &id).unwrap(), "no photo on the page");

    h.app.remove_figure(&set, page, &id).unwrap();
    assert_eq!(h.app.page(&set, page).unwrap().text, "Ensimmäinen rivi\nToinen rivi (korjattu)");
    h.app.undo(&set).unwrap();
    assert_eq!(h.app.page(&set, page).unwrap().text, text, "the area and its tag back");
    h.app.undo(&set).unwrap();
    assert_eq!(h.app.page(&set, page).unwrap().text, "Ensimmäinen rivi\nToinen rivi (korjattu)");
    let view = h.app.set_view(&set).unwrap();
    assert_eq!((view.undo, view.redo), (None, Some(Undoable::Area(AreaAction::Add))));

    // Redo, and typed text kept: the tag comes back only into the text the change left.
    h.app.redo(&set).unwrap();
    assert_eq!(h.app.page(&set, page).unwrap().text, text);
    h.app.redo(&set).unwrap();
    h.app.edit_page_text(&set, page, "Kirjoitettu".into()).unwrap();
    h.app.undo(&set).unwrap();
    assert_eq!(h.app.page(&set, page).unwrap().text, "Kirjoitettu", "typing after isn't lost");
    assert_eq!(h.app.page(&set, page).unwrap().areas.len(), 1, "the removed area itself is back");
}

#[test]
fn area_changes_made_before_a_new_page_area_or_a_turn_are_not_undone_after_it() {
    use scanman_core::geometry::Quad;

    let h = Harness::new();
    let set = h.set("Alueet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    let id = h.app.add_figure(&set, page, Quad::from_rect(Rect::new(0.2, 0.42, 0.4, 0.2)), None, "Kuva").unwrap();
    h.app.remove_figure(&set, page, &id).unwrap();
    h.app.set_page_rect(&set, page, PageRect { x: 0.45, y: 0.5, width: 0.6, height: 0.7, angle: 0.0 }).unwrap();
    assert_eq!(h.app.set_view(&set).unwrap().undo, None, "made for the old page area");
    h.app.undo(&set).unwrap();
    assert!(h.app.page(&set, page).unwrap().areas.is_empty(), "the removed area isn't put back at its old place");

    h.wait("read again", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.add_figure(&set, page, Quad::from_rect(Rect::new(0.2, 0.42, 0.4, 0.2)), None, "Kuva").unwrap();
    h.app.rotate_page(&set, page, true).unwrap();
    assert_eq!(h.app.set_view(&set).unwrap().undo, None, "made for the scan before it was turned");
}

#[test]
fn a_moved_area_gives_the_document_a_new_picture_address() {
    use scanman_core::geometry::Quad;

    let h = Harness::new();
    let set = h.set("Alueet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    let id = h.app.add_figure(&set, page, Quad::from_rect(Rect::new(0.2, 0.42, 0.4, 0.02)), None, "Kuva").unwrap();
    let key = |h: &Harness| h.app.document(&set).unwrap().figures.iter().find(|f| f.id == id).unwrap().key.clone();
    let before = key(&h);
    h.events();
    // Moved: the text stays, so only the page says so; the document's address for the
    // picture changes (the preview loads it again), and Undo changes it back.
    h.app.update_figure(&set, page, &id, Quad::from_rect(Rect::new(0.25, 0.42, 0.4, 0.03))).unwrap();
    let events = h.events();
    assert!(events.iter().any(|e| matches!(e, Event::Page { page: p, .. } if *p == page)), "{events:?}");
    assert_ne!(key(&h), before);
    h.app.undo(&set).unwrap();
    assert_eq!(key(&h), before);
}

#[test]
fn the_details_sheet_reads_dates_and_knows_the_defaults() {
    use scanman_core::document_date::Precision;

    let h = Harness::new();
    let set = h.set("Kirjeet");
    let view = h.app.details_view(&set).unwrap();
    assert_eq!(view.default_title, "Kirjeet");
    assert!(view.details.title.is_empty());
    assert_eq!(App::date_from_typed("14.3.1987").as_deref(), Some("1987-03-14"));
    assert_eq!(App::date_from_typed("eilen"), None);
    assert_eq!(App::date_with_precision("1987-03-14", Precision::Month), "1987-03");
    assert_eq!(App::date_with_precision("1987", Precision::Day), "1987-01-01");
    assert_eq!(App::date_with_precision("1987-03", Precision::None), "");
}

#[test]
fn exports_go_into_one_folder_named_after_the_title() {
    use scanman_app::ExportWarning;
    use scanman_core::geometry::Quad;
    use scanman_core::metadata::DocumentMetadata;
    use scanman_export::{Format, Words};

    let h = Harness::new();
    let set = h.set("Vientiä");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    h.app.edit_page_text(&set, page, "# Kirje\n\nHyvä Liisa,\nkiitos.".into()).unwrap();
    let id = h.app.add_figure(&set, page, Quad::from_rect(Rect::new(0.2, 0.42, 0.4, 0.2)), None, "Kortti").unwrap();
    let details =
        DocumentMetadata { title: "Kirje: Liisalle".into(), author: "Aino".into(), ..DocumentMetadata::default() };
    h.app.set_details(&set, details).unwrap();

    let info = h.app.export_info(&set).unwrap();
    assert_eq!(info.title, "Kirje: Liisalle");
    assert_eq!(info.formats, [Format::TextPdf], "the default");
    assert!(info.destination.ends_with("Vientiä"), "the set's own folder: {}", info.destination);
    assert_eq!(info.warnings, Vec::<ExportWarning>::new());

    let out = tempfile::tempdir().unwrap();
    let words = Words {
        untitled: "Nimetön".into(),
        original: "{name} (alkuperäinen)".into(),
        default_caption: "Kuva".into(),
        ..Words::default()
    };
    use scanman_export::Existing;
    let planned = h.app.export_folder(&set, out.path(), "Nimetön").unwrap();
    assert_eq!((planned.name.as_str(), planned.existing), ("Kirje- Liisalle", Existing::New));
    assert!(planned.parent.ends_with(std::path::MAIN_SEPARATOR), "{}", planned.parent);
    let folder = h.app.export(&set, &[Format::Website, Format::Markdown], out.path(), &words).unwrap();
    assert_eq!(folder, out.path().join("Kirje- Liisalle"));
    assert!(folder.join(".scanman-export").is_file(), "marked as an export");
    assert_eq!(folder.to_string_lossy(), planned.path);
    assert_eq!(h.app.export_folder(&set, out.path(), "Nimetön").unwrap().existing, Existing::Update);
    let md = std::fs::read_to_string(folder.join("Kirje- Liisalle.md")).unwrap();
    assert!(md.starts_with("---\ntitle: \"Kirje: Liisalle\"\nauthor: \"Aino\"\n"), "{md}");
    assert!(md.contains("![Kortti](images/p1-fig1.jpg)") && !md.contains(&id), "{md}");
    assert!(md.contains("Hyvä Liisa, kiitos."), "the lines joined: {md}");
    let html = std::fs::read_to_string(folder.join("index.html")).unwrap();
    assert!(
        html.contains("<img src=\"images/p1-fig1.jpg\" alt=\"Kortti\" /><figcaption>Kortti</figcaption>"),
        "{html}"
    );
    let crop = image::open(folder.join("images/p1-fig1.jpg")).unwrap();
    assert!(crop.width() > 10 && crop.height() > 10);

    // Remembered for the next time.
    let info = h.app.export_info(&set).unwrap();
    assert_eq!(info.formats, [Format::Markdown, Format::Website]);
    assert_eq!(info.destination, out.path().to_string_lossy());

    // The text as a PDF, with its image.
    h.app.export(&set, &[Format::TextPdf], out.path(), &words).unwrap();
    let pdf = std::fs::read(folder.join("Kirje- Liisalle.pdf")).unwrap();
    assert!(pdf.starts_with(b"%PDF-"));
    assert!(pdf.windows(b"/DCTDecode".len()).any(|w| w == b"/DCTDecode"), "the crop is in it");

    // The scans, named as the original.
    h.app.export(&set, &[Format::ScansPdf], out.path(), &words).unwrap();
    let pdf = std::fs::read(folder.join("Kirje- Liisalle (alkuperäinen).pdf")).unwrap();
    assert!(pdf.starts_with(b"%PDF-") && pdf.windows(b"/Count 1".len()).any(|w| w == b"/Count 1"));

    // A folder of the same name with other things in it is left alone.
    let other = tempfile::tempdir().unwrap();
    std::fs::create_dir_all(other.path().join("Kirje- Liisalle/images")).unwrap();
    std::fs::write(other.path().join("Kirje- Liisalle/images/oma.jpg"), b"x").unwrap();
    let numbered = h.app.export_folder(&set, other.path(), "Nimetön").unwrap();
    assert_eq!((numbered.name.as_str(), numbered.existing), ("Kirje- Liisalle 2", Existing::Numbered));
    assert_eq!(numbered.taken.as_deref(), Some("Kirje- Liisalle"));
    let written = h.app.export(&set, &[Format::Website], other.path(), &words).unwrap();
    assert_eq!(written, other.path().join("Kirje- Liisalle 2"));
    assert!(other.path().join("Kirje- Liisalle/images/oma.jpg").exists());
}

#[test]
fn several_documents_export_together_each_into_a_folder_of_its_own() {
    use scanman_core::metadata::DocumentMetadata;
    use scanman_export::{Existing, Format, Words};

    let h = Harness::new();
    let first = h.set("Kirjeet");
    let second = h.set("Muistiot");
    let third = h.set("Kirjeet 2");
    for set in [&first, &second, &third] {
        h.scan(set);
    }
    h.wait("the pages to be read", || [&first, &second, &third].iter().all(|s| h.statuses(s) == [PageStatus::Ok]));
    // Two documents of the same title.
    let titled = DocumentMetadata { title: "Kirje".into(), ..DocumentMetadata::default() };
    h.app.set_details(&first, titled.clone()).unwrap();
    h.app.set_details(&third, titled).unwrap();

    let out = tempfile::tempdir().unwrap();
    let sets = [first.clone(), second.clone(), third.clone()];
    let planned = h.app.export_folders(&sets, out.path(), "Nimetön").unwrap();
    let names: Vec<_> = planned.iter().map(|f| (f.name.as_str(), f.existing)).collect();
    assert_eq!(names, [("Kirje", Existing::New), ("Muistiot", Existing::New), ("Kirje 2", Existing::Numbered)]);

    let words = Words { untitled: "Nimetön".into(), ..Words::default() };
    let jobs: Vec<_> = sets.iter().map(|s| (s.clone(), words.clone())).collect();
    let folders = h.app.export_sets(&jobs, &[Format::Markdown], out.path()).unwrap();
    assert_eq!(folders, [out.path().join("Kirje"), out.path().join("Muistiot"), out.path().join("Kirje 2")]);
    for folder in &folders {
        let name = folder.file_name().unwrap().to_string_lossy().replace(" 2", "");
        assert!(folder.join(format!("{name}.md")).is_file(), "{}", folder.display());
    }

    // Again: each updates its own folder.
    let again = h.app.export_folders(&sets, out.path(), "Nimetön").unwrap();
    let again: Vec<_> = again.iter().map(|f| (f.name.as_str(), f.existing)).collect();
    assert_eq!(again, [("Kirje", Existing::Update), ("Muistiot", Existing::Update), ("Kirje 2", Existing::Numbered)]);
    assert_eq!(h.app.export_sets(&jobs, &[Format::Markdown], out.path()).unwrap(), folders);
    let info = h.app.export_info(&second).unwrap();
    assert_eq!(
        (info.formats.as_slice(), info.destination.as_str()),
        ([Format::Markdown].as_slice(), &*out.path().to_string_lossy())
    );
}

#[test]
fn exports_that_make_new_text_join_across_continuing_breaks() {
    use scanman_export::{Format, Words};

    let h = Harness::new();
    let set = h.set("Jatkuu");
    let first = h.scan(&set);
    let second = h.scan(&set);
    let third = h.scan(&set);
    h.wait("the pages to be read", || {
        h.statuses(&set).len() == 3 && h.statuses(&set).iter().all(|s| *s == PageStatus::Ok)
    });
    h.app.edit_page_text(&set, first, "Hyvä Liisa,\n\nkiitos kirjees-".into()).unwrap();
    h.app.edit_page_text(&set, second, "tä. Terveisin\nAino".into()).unwrap();
    h.app.edit_page_text(&set, third, "Jälkikirjoitus.".into()).unwrap();
    // The second break is kept: a new paragraph.
    h.app.set_page_break(&set, third, false).unwrap();
    let out = tempfile::tempdir().unwrap();
    let words = Words { untitled: "Nimetön".into(), ..Words::default() };
    let folder = h.app.export(&set, &[Format::Markdown], out.path(), &words).unwrap();
    let file = std::fs::read_dir(&folder).unwrap().flatten().find(|e| e.path().extension().is_some_and(|x| x == "md"));
    let md = std::fs::read_to_string(file.unwrap().path()).unwrap();
    assert!(md.contains("Hyvä Liisa,\n\nkiitos kirjeestä. Terveisin Aino\n\nJälkikirjoitus."), "{md}");
    assert!(!md.contains('\u{E000}'), "no markers: {md}");
    // The pages keep their own texts, as read, for the scans' PDF.
    assert_eq!(h.app.page(&set, first).unwrap().text, "Hyvä Liisa,\n\nkiitos kirjees-");
    assert_eq!(h.app.page(&set, second).unwrap().text, "tä. Terveisin\nAino");
}

#[test]
fn image_files_are_imported_as_pages_where_dropped() {
    let h = Harness::new();
    let set = h.set("Tuodut");
    let first = h.scan(&set);
    let second = h.scan(&set);
    h.wait("the scans to be read", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    h.events();
    let files = tempfile::tempdir().unwrap();
    let page = GrayImage::from_fn(200, 280, |x, y| image::Luma([if (x / 20 + y / 20) % 2 == 0 { 255 } else { 30 }]));
    let png = files.path().join("kirje.png");
    page.save(&png).unwrap();
    let jpeg = files.path().join("kortti.JPG");
    page.save_with_format(&jpeg, image::ImageFormat::Jpeg).unwrap();
    let pdf = files.path().join("lasku.pdf");
    std::fs::write(&pdf, b"%PDF-1.4\n").unwrap();
    let broken = files.path().join("rikki.png");
    std::fs::write(&broken, b"not an image").unwrap();

    // Dropped between the two scans, in the order given; what can't be used is named.
    let added = h.app.import_files(&set, &[png, pdf, jpeg, broken], Some(1)).unwrap();
    assert_eq!(added.len(), 2);
    assert_eq!(h.pages(&set), [first, added[0], added[1], second]);
    let events = h.events();
    assert!(events.contains(&Event::Scanned { set: set.clone(), page: added[0], select: true }));
    assert!(
        events.iter().any(|e| matches!(e, Event::Error(err) if err.code == ErrorCode::ImportUnsupported
            && err.detail == "lasku.pdf, rikki.png")),
        "{events:?}"
    );
    // Read like scans; the originals are copied, not moved.
    h.wait("the imported pages to be read", || h.statuses(&set).iter().all(|s| *s == PageStatus::Ok));
    assert!(files.path().join("kirje.png").exists());
    assert!(h.app.page_image(&set, added[1]).unwrap().extension().is_some_and(|e| e == "jpg"));

    // Without a place: at the end.
    let more = h.app.import_files(&set, &[files.path().join("kirje.png")], None).unwrap();
    assert_eq!(h.pages(&set).last(), more.first());
}

/// A PDF's pages come in as pages in its order, between the other files.
#[test]
fn a_pdfs_pages_are_imported_as_pages() {
    use scanman_export::{Format, Words};

    let h = Harness::new();
    // The PDF is Scanman's own, of three pages of different widths.
    let from = h.set("Lähde");
    let files = tempfile::tempdir().unwrap();
    let image = |width: u32| {
        let path = files.path().join(format!("{width}.png"));
        GrayImage::from_fn(width, 280, |x, y| image::Luma([if (x / 20 + y / 20) % 2 == 0 { 255 } else { 30 }]))
            .save(&path)
            .unwrap();
        path
    };
    h.app.import_files(&from, &[image(200), image(220), image(240)], None).unwrap();
    h.wait("the pages to be read", || h.statuses(&from).iter().all(|s| *s == PageStatus::Ok));
    let folder = h.app.export(&from, &[Format::ScansPdf], files.path(), &Words::default()).unwrap();
    let pdf = std::fs::read_dir(&folder).unwrap().flatten().map(|e| e.path());
    let pdf = pdf.into_iter().find(|p| p.extension().is_some_and(|e| e == "pdf")).unwrap();

    let set = h.set("Tuotu PDF");
    h.events();
    let added = h.app.import_files(&set, &[image(200), pdf.clone(), image(260)], None).unwrap();
    assert_eq!(h.pages(&set), added);
    assert_eq!(added.len(), 5);
    let widths: Vec<f64> = added
        .iter()
        .map(|&p| {
            let (w, h) = scanman_image::dimensions(&h.app.page_image(&set, p).unwrap()).unwrap();
            // The export cuts the pages at their areas, a pixel or two in.
            (w as f64 / h as f64 * 28.0).round() * 10.0
        })
        .collect();
    assert_eq!(widths, [200.0, 200.0, 220.0, 240.0, 260.0]);
    let progress: Vec<_> = h
        .events()
        .into_iter()
        .filter_map(|e| if let Event::Importing { done, total } = e { Some((done, total)) } else { None })
        .collect();
    assert!(progress.contains(&(3, 3)), "{progress:?}");
    assert_eq!(progress.last(), Some(&(0, 0)));
    h.wait("the imported pages to be read", || h.statuses(&set).iter().all(|s| *s == PageStatus::Ok));
    assert!(pdf.exists());
}

/// Every format from one made-up document, end to end: each comes out readable, with its
/// headings, emphasis, code, list, table, image and letters intact, and the PDFs' text can be
/// searched.
#[test]
fn every_export_comes_out_right() {
    use scanman_core::geometry::Quad;
    use scanman_core::metadata::DocumentMetadata;
    use scanman_export::{Format, Words};

    let h = Harness::new();
    let set = h.set("Kaikki muodot");
    let first = h.scan(&set);
    let second = h.scan(&set);
    h.wait("the pages to be read", || h.statuses(&set) == [PageStatus::Ok, PageStatus::Ok]);
    h.app
        .edit_page_text(
            &set,
            first,
            "# Vuosikertomus\n\nSeuran **hallitus** kokoontui _kuusi_ kertaa, ja komento `tulosta` toimi.\n\n\
             - ensimmäinen kohta\n- toinen kohta\n\n| Kuukausi | Määrä |\n|:-|-:|\n| Tammikuu | 12 |\n\n\
             Jäsenmaksu ker-"
                .into(),
        )
        .unwrap();
    h.app
        .edit_page_text(
            &set,
            second,
            "rättiin syksyllä.\n\n```\nkoodi { x }\n```\n\n## Lopuksi\n\nÄänestys päättyi.".into(),
        )
        .unwrap();
    h.app.add_figure(&set, first, Quad::from_rect(Rect::new(0.2, 0.6, 0.4, 0.2)), None, "Seuran lippu").unwrap();
    let details = DocumentMetadata {
        title: "Vuosikertomus 1987".into(),
        author: "Kalastusseura".into(),
        ..DocumentMetadata::default()
    };
    h.app.set_details(&set, details).unwrap();

    let out = tempfile::tempdir().unwrap();
    let words = Words {
        untitled: "Nimetön".into(),
        original: "{name} (alkuperäinen)".into(),
        default_caption: "Kuva".into(),
        ..Words::default()
    };
    let all = [Format::ScansPdf, Format::TextPdf, Format::Markdown, Format::Website];
    let folder = h.app.export(&set, &all, out.path(), &words).unwrap();
    let name = "Vuosikertomus 1987";

    // Markdown: the details as front matter, the text joined across the break, the image saved.
    let md = std::fs::read_to_string(folder.join(format!("{name}.md"))).unwrap();
    assert!(md.starts_with("---\ntitle: \"Vuosikertomus 1987\"\nauthor: \"Kalastusseura\"\n"), "{md}");
    for part in [
        "# Vuosikertomus",
        "**hallitus**",
        "_kuusi_",
        "`tulosta`",
        "- ensimmäinen kohta",
        "| Tammikuu | 12 |",
        "Jäsenmaksu kerrättiin syksyllä.",
        "```\nkoodi { x }\n```",
        "## Lopuksi",
        "Äänestys päättyi.",
        "![Seuran lippu](images/p1-fig1.jpg)",
    ] {
        assert!(md.contains(part), "{part:?} in the Markdown: {md}");
    }
    let crop = image::open(folder.join("images/p1-fig1.jpg")).unwrap();
    assert!(crop.width() > 10 && crop.height() > 10);

    // The web page: real HTML elements, the letters as they are, the image beside it.
    let html = std::fs::read_to_string(folder.join("index.html")).unwrap();
    for part in [
        "<title>Vuosikertomus 1987</title>",
        "<h1>Vuosikertomus</h1>",
        "<strong>hallitus</strong>",
        "<em>kuusi</em>",
        "<code>tulosta</code>",
        "<li>ensimmäinen kohta</li>",
        "<th align=\"left\">Kuukausi</th>",
        "<td align=\"right\">12</td>",
        "Jäsenmaksu kerrättiin syksyllä.",
        "<pre><code>koodi { x }\n</code></pre>",
        "<h2>Lopuksi</h2>",
        "<img src=\"images/p1-fig1.jpg\" alt=\"Seuran lippu\" />",
    ] {
        assert!(html.contains(part), "{part:?} in the web page: {html}");
    }

    // The text PDF: searchable text with its letters, set in the bundled fonts, the image in it.
    let path = folder.join(format!("{name}.pdf"));
    let pdf = Pdf::open(&path);
    for part in [
        "Vuosikertomus",
        "hallitus",
        "kuusi",
        "tulosta",
        "ensimmäinen kohta",
        "Tammikuu",
        "kerrättiin",
        "koodi",
        "Lopuksi",
        "Äänestys päättyi.",
    ] {
        assert!(pdf.text.contains(part), "{part:?} in the text PDF: {}", pdf.text);
    }
    assert!(!pdf.text.contains("**") && !pdf.text.contains('`'), "no Markdown marks: {}", pdf.text);
    for font in ["LibertinusSerif-Regular", "LibertinusSerif-Bold", "LibertinusSerif-Italic", "DejaVuSansMono"] {
        assert!(pdf.fonts.iter().any(|f| f.contains(font)), "{font} in {:?}", pdf.fonts);
    }
    assert_eq!(pdf.images, 1, "the image");
    assert_eq!(pdf.title.as_deref(), Some("Vuosikertomus 1987"));

    // The scans' PDF: a page for each scan, each its picture, the text as read behind it.
    let pdf = Pdf::open(&folder.join(format!("{name} (alkuperäinen).pdf")));
    assert_eq!(pdf.pages, 2);
    assert_eq!(pdf.images, 2, "a scan on each page");
    for part in ["Vuosikertomus", "hallitus", "Jäsenmaksu", "rättiin", "Äänestys päättyi."] {
        assert!(pdf.text.contains(part), "{part:?} in the scans' PDF: {}", pdf.text);
    }
    assert_eq!(pdf.title.as_deref(), Some("Vuosikertomus 1987 (alkuperäinen)"));
}

/// What a test needs to know of a PDF.
struct Pdf {
    pages: usize,
    /// Its text, as a PDF reader would copy it.
    text: String,
    /// The embedded fonts' names.
    fonts: Vec<String>,
    /// The images drawn on its pages.
    images: usize,
    title: Option<String>,
}

impl Pdf {
    fn open(path: &std::path::Path) -> Pdf {
        use lopdf::{Document, Object};

        let bytes = std::fs::read(path).unwrap_or_else(|e| panic!("{}: {e}", path.display()));
        let doc = Document::load_mem(&bytes).expect("a PDF that a PDF reader can open");
        let text = pdf_extract::extract_text_from_mem(&bytes).expect("its text can be read");
        let mut fonts = Vec::new();
        let mut images = 0;
        for object in doc.objects.values() {
            let dict = match object {
                Object::Dictionary(d) => d,
                Object::Stream(s) => &s.dict,
                _ => continue,
            };
            let is = |key: &[u8], value: &[u8]| dict.get(key).and_then(Object::as_name).is_ok_and(|n| n == value);
            if is(b"Type", b"FontDescriptor")
                && let Ok(name) = dict.get(b"FontName").and_then(Object::as_name)
            {
                fonts.push(String::from_utf8_lossy(name).into_owned());
            }
            if is(b"Subtype", b"Image") {
                images += 1;
            }
        }
        let title = doc
            .trailer
            .get(b"Info")
            .and_then(|i| doc.dereference(i))
            .and_then(|(_, info)| info.as_dict())
            .and_then(|info| info.get(b"Title"))
            .ok()
            .and_then(|t| match t {
                Object::String(bytes, _) => {
                    Some(lopdf::decode_text_string(t).unwrap_or_else(|_| String::from_utf8_lossy(bytes).into_owned()))
                }
                _ => None,
            });
        Pdf { pages: doc.get_pages().len(), text: normalized(&text), fonts, images, title }
    }
}

/// Text from a PDF with its runs of white space made single spaces, so a phrase can be looked for whatever the line breaks.
fn normalized(text: &str) -> String {
    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Another person's Scanman, and the file of `set` shared from `h`.
fn shared_from(h: &Harness, set: &str) -> (Harness, std::path::PathBuf) {
    let file = h.dir.path().join("Kirjeet.scanman");
    h.app.share_set(set, &file).unwrap();
    (Harness::new(), file)
}

fn imported(result: ImportedShared) -> String {
    match result {
        ImportedShared::Imported { set } => set,
        other => panic!("{other:?}"),
    }
}

#[test]
fn a_document_is_handed_to_someone_and_back() {
    let h = Harness::new();
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    // Typed just before sharing, not saved yet.
    h.app.edit_page_text(&set, page, "Hyvä ystävä".into()).unwrap();
    let (other, file) = shared_from(&h, &set);
    let theirs = imported(other.app.import_shared(&file, None, "Nimetön").unwrap());
    assert!(other.events().contains(&Event::Library));
    assert_eq!(theirs, set, "known as the same document");
    assert_eq!(other.app.sets()[0].name, "Kirjeet");
    assert_eq!(other.app.page(&theirs, page).unwrap().text, "Hyvä ystävä");
    assert_eq!(other.statuses(&theirs), [PageStatus::Ok], "nothing to read again");
    assert_eq!(
        std::fs::read(other.app.page_image(&theirs, page).unwrap()).unwrap(),
        std::fs::read(h.app.page_image(&set, page).unwrap()).unwrap()
    );
    // Opened again, it's just shown.
    assert_eq!(imported(other.app.import_shared(&file, None, "Nimetön").unwrap()), set);
    assert_eq!(other.app.sets().len(), 1);

    // They go on with it and hand it back: here it's asked about first.
    other.app.edit_page_text(&theirs, page, "Hyvä ystävä, kiitos".into()).unwrap();
    other.app.rename_set(&theirs, "Kirjeet 1950").unwrap();
    let back = other.dir.path().join("back.scanman");
    other.app.share_set(&theirs, &back).unwrap();
    let asked = h.app.import_shared(&back, None, "Nimetön").unwrap();
    let sent = serde_json::to_value(&asked).unwrap();
    assert!(sent["changedHere"].is_string() && sent["changedInFile"].is_string(), "the window's names: {sent}");
    let ImportedShared::There { name, changed_here: Some(here), changed_in_file: Some(in_file) } = asked else {
        panic!("{asked:?}")
    };
    assert_eq!(name, "Kirjeet");
    assert!(in_file >= here, "{in_file} {here}");
    assert_eq!(h.app.page(&set, page).unwrap().text, "Hyvä ystävä", "nothing done yet");

    // Kept besides the one here, as a document of its own.
    let copy = imported(h.app.import_shared(&back, Some(IfThere::KeepBoth), "Nimetön").unwrap());
    assert_ne!(copy, set);
    assert_ne!(h.pages(&copy), h.pages(&set));
    assert_eq!(h.app.page(&copy, h.pages(&copy)[0]).unwrap().text, "Hyvä ystävä, kiitos");
    h.app.delete_set(&copy).unwrap();

    // In its place: what was typed here since and its undo don't come after it.
    h.app.edit_page_text(&set, page, "Vanha".into()).unwrap();
    assert_eq!(imported(h.app.import_shared(&back, Some(IfThere::Replace), "Nimetön").unwrap()), set);
    h.app.flush_drafts();
    assert_eq!(h.app.page(&set, page).unwrap().text, "Hyvä ystävä, kiitos");
    let names: Vec<_> = h.app.sets().into_iter().map(|s| s.name).collect();
    assert_eq!(names, ["Kirjeet 1950"]);
    assert!(h.dir.path().join("bin/Kirjeet/scanman.json").exists(), "the old one is in the Trash");
}

#[test]
fn a_file_that_isnt_a_shared_document_changes_nothing() {
    let h = Harness::new();
    let set = h.set("Kirjeet");
    let page = h.scan(&set);
    h.wait("the page to be read", || h.statuses(&set) == [PageStatus::Ok]);
    let (other, file) = shared_from(&h, &set);
    let code = |h: &Harness| h.app.import_shared(&file, Some(IfThere::Replace), "Nimetön").unwrap_err().code;
    let library = |h: &Harness| std::fs::read_dir(h.dir.path().join("library")).unwrap().count();
    // A page that isn't an image.
    std::fs::write(h.app.page_image(&set, page).unwrap(), "not an image").unwrap();
    h.app.share_set(&set, &file).unwrap();
    assert_eq!(code(&other), ErrorCode::SharedDocument);
    assert_eq!(library(&other), 0, "nothing is left in the library");
    std::fs::write(&file, "something else").unwrap();
    assert_eq!(code(&h), ErrorCode::SharedDocument);
    assert_eq!(library(&h), 1);
    assert_eq!(h.app.sets().len(), 1);
    // Nowhere to write.
    let nowhere = h.dir.path().join("no such folder/a.scanman");
    assert_eq!(h.app.share_set(&set, &nowhere).unwrap_err().code, ErrorCode::ShareFailed);
}

#[test]
fn a_new_version_is_looked_for_once_a_day_unless_off() {
    let h = Harness::new();
    let now: jiff::Timestamp = "2026-12-27T18:00:00Z".parse().unwrap();
    let hours = |n| now + jiff::SignedDuration::from_hours(n);
    assert!(h.app.update_check_due(now), "never looked for yet");
    h.app.updates_checked(now);
    assert!(!h.app.update_check_due(hours(23)));
    assert!(h.app.update_check_due(hours(24)));
    assert!(h.app.update_check_due(hours(-1)), "the clock was set back");
    h.app.set_check_updates(false);
    assert!(!h.app.update_check_due(hours(48)));
}
