//! `Ocr` with Tesseract (built statically by `tesseract-rs`), `tessdata_best` models, LSTM
//! engine, automatic page segmentation.

use std::sync::{Arc, Mutex};

use image::GrayImage;
use scanman_core::TextLanguage;
use scanman_core::geometry::Rect;
use scanman_core::model::{TextLine, Word};
use tesseract_rs::{TessPageIteratorLevel, TessPageSegMode, TesseractAPI};

use crate::detect::{Detector, tesseract_languages};
use crate::languages::{LANGUAGES, OcrLanguage, for_text_language};
use crate::models::{LATIN, ModelStore, OSD};
use crate::{Ocr, OcrError, Reading};

/// Tesseract's LSTM engine (the only one `tessdata_best` models have).
const OEM_LSTM_ONLY: i32 = 1;
/// The legacy engine, which orientation and script detection uses.
const OEM_TESSERACT_ONLY: i32 = 0;
/// The resolution assumed for an image that doesn't say.
const DEFAULT_DPI: f64 = 300.0;
/// Engines kept initialized for reuse (loading a model takes a moment).
const POOL_SIZE: usize = 6;

type Key = (String, String, i32);

pub struct Tesseract {
    store: ModelStore,
    pool: Mutex<Vec<(Key, TesseractAPI)>>,
    /// Built for the languages with detection data, again when that changes.
    detector: Mutex<Option<Arc<Detector>>>,
}

fn engine(e: impl std::fmt::Display) -> OcrError {
    OcrError::Engine(e.to_string())
}

impl Tesseract {
    pub fn new(store: ModelStore) -> Self {
        Self { store, pool: Mutex::new(Vec::new()), detector: Mutex::new(None) }
    }

    pub fn store(&self) -> &ModelStore {
        &self.store
    }

    pub fn version() -> String {
        TesseractAPI::version()
    }

    /// Runs `f` with an engine initialized for `languages` from `datapath`, reusing one when
    /// there is one free. Several pages can be read at once, each with its own engine.
    fn with_engine<R>(
        &self,
        datapath: &str,
        languages: &str,
        mode: TessPageSegMode,
        f: impl FnOnce(&TesseractAPI) -> Result<R, OcrError>,
    ) -> Result<R, OcrError> {
        let key: Key = (datapath.to_owned(), languages.to_owned(), mode as i32);
        let oem = if mode == TessPageSegMode::PSM_OSD_ONLY { OEM_TESSERACT_ONLY } else { OEM_LSTM_ONLY };
        let free = {
            let mut pool = self.pool.lock().unwrap();
            pool.iter().position(|(k, _)| *k == key).map(|i| pool.remove(i).1)
        };
        let api = match free {
            Some(api) => api,
            None => {
                let api = TesseractAPI::new();
                api.init_2(datapath, languages, oem).map_err(engine)?;
                api.set_page_seg_mode(mode).map_err(engine)?;
                // Tesseract's own messages go nowhere instead of standard error.
                _ = api.set_variable("debug_file", "/dev/null");
                api
            }
        };
        let result = f(&api);
        _ = api.clear();
        let mut pool = self.pool.lock().unwrap();
        pool.insert(0, (key, api));
        pool.truncate(POOL_SIZE);
        result
    }

    fn set_image(api: &TesseractAPI, image: &GrayImage, dpi: Option<f64>) -> Result<(), OcrError> {
        let (w, h) = (image.width() as i32, image.height() as i32);
        api.set_image(image.as_raw(), w, h, 1, w).map_err(engine)?;
        api.set_source_resolution(dpi.unwrap_or(DEFAULT_DPI).round() as i32).map_err(engine)
    }

    /// The recognized lines and their words, boxes normalized with the origin at the top-left.
    fn lines(
        &self,
        datapath: &str,
        languages: &str,
        image: &GrayImage,
        dpi: Option<f64>,
    ) -> Result<(Vec<TextLine>, Vec<Vec<Word>>), OcrError> {
        self.with_engine(datapath, languages, TessPageSegMode::PSM_AUTO, |api| {
            Self::set_image(api, image, dpi)?;
            api.recognize().map_err(engine)?;
            // No iterator: nothing was found on the page.
            let Ok(it) = api.get_iterator() else { return Ok((Vec::new(), Vec::new())) };
            let (w, h) = (image.width() as f64, image.height() as f64);
            let normalized = |(left, top, right, bottom): (i32, i32, i32, i32)| {
                Rect::new(left as f64 / w, top as f64 / h, (right - left) as f64 / w, (bottom - top) as f64 / h)
            };
            let level = TessPageIteratorLevel::RIL_TEXTLINE;
            let mut lines = Vec::new();
            // Each kept line by its box in pixels, to put the words in.
            let mut line_at = std::collections::HashMap::new();
            loop {
                if let (Ok(text), Ok(confidence), Ok(pixels)) =
                    (it.get_utf8_text(level), it.confidence(level), it.get_bounding_box(level))
                {
                    let text = text.trim();
                    if is_text(text) {
                        line_at.insert(pixels, lines.len());
                        let confidence = (confidence as f64 / 100.0).clamp(0.0, 1.0);
                        lines.push(TextLine::new(text, normalized(pixels), confidence));
                    }
                }
                if !it.next(level).map_err(engine)? {
                    break;
                }
            }
            let mut words = vec![Vec::new(); lines.len()];
            if let Ok(it) = api.get_iterator() {
                let level = TessPageIteratorLevel::RIL_WORD;
                loop {
                    if let (Ok(text), Ok(pixels), Ok(line)) = (
                        it.get_utf8_text(level),
                        it.get_bounding_box(level),
                        it.get_bounding_box(TessPageIteratorLevel::RIL_TEXTLINE),
                    ) && let Some(&i) = line_at.get(&line)
                        && !text.trim().is_empty()
                    {
                        words[i].push(Word { text: text.trim().to_owned(), bbox: normalized(pixels) });
                    }
                    if !it.next(level).map_err(engine)? {
                        break;
                    }
                }
            }
            Ok((lines, words))
        })
    }

    /// The page's script from Tesseract's orientation and script detection, if it can tell.
    fn script(&self, bundled: &str, image: &GrayImage, dpi: Option<f64>) -> Option<(String, f32)> {
        self.with_engine(bundled, OSD.name, TessPageSegMode::PSM_OSD_ONLY, |api| {
            Self::set_image(api, image, dpi)?;
            let (_orientation, _orientation_confidence, script, script_confidence) = api.detect_os().map_err(engine)?;
            Ok((script, script_confidence))
        })
        .ok()
    }

    /// A detector for the downloaded languages, or `None` when there are none.
    fn detector(&self) -> Option<Arc<Detector>> {
        let languages: Vec<&'static OcrLanguage> = LANGUAGES.iter().filter(|l| self.store.can_read(l)).collect();
        let mut cached = self.detector.lock().unwrap();
        if let Some(d) = cached.as_ref()
            && d.languages() == languages.as_slice()
        {
            return Some(d.clone());
        }
        lingua::set_models_directory(self.store.detection_dir());
        *cached = Detector::new(languages).map(Arc::new);
        cached.clone()
    }

    /// Detects the language, then reads with it (`und`): Tesseract's script detection, a quick
    /// pass with the Latin-script model, `lingua` on its text, then the real pass.
    fn read_detecting(&self, image: &GrayImage, dpi: Option<f64>) -> Result<Reading, OcrError> {
        if !self.store.can_detect() {
            return Err(OcrError::NoDetectionModels);
        }
        let bundled = self.store.bundled_dir().unwrap().to_string_lossy().into_owned();
        // Too little text for OSD gives no answer; the quick pass then decides.
        if let Some((script, confidence)) = self.script(&bundled, image, dpi)
            && script != LATIN.name
            && !script.is_empty()
            && confidence >= SCRIPT_CONFIDENCE
        {
            return Err(OcrError::UnsupportedScript(script));
        }
        let (rough, rough_words) = self.lines(&bundled, LATIN.name, image, dpi)?;
        let text = rough.iter().map(|l| l.text.as_str()).collect::<Vec<_>>().join("\n");
        let Some(detector) = self.detector() else {
            return Err(OcrError::NoDetectionLanguages);
        };
        let Some(chosen) = detector.choose(&text) else {
            // Hardly any text: what the quick pass found will do.
            return Ok(Reading { lines: rough, detected: None, words: rough_words });
        };
        let first = chosen[0];
        if !self.store.has_text_model(first) {
            return Err(OcrError::ModelMissing(first));
        }
        let (lines, words) = self.read_with(&chosen, image, dpi)?;
        Ok(Reading { lines, detected: Some(first.text_language()), words })
    }

    fn read_with(
        &self,
        languages: &[&OcrLanguage],
        image: &GrayImage,
        dpi: Option<f64>,
    ) -> Result<(Vec<TextLine>, Vec<Vec<Word>>), OcrError> {
        let downloads = self.store.downloads_dir().to_string_lossy().into_owned();
        self.lines(&downloads, &tesseract_languages(languages), image, dpi)
    }
}

/// Script confidence from OSD above which a non-Latin answer is believed.
const SCRIPT_CONFIDENCE: f32 = 2.0;

/// A line worth keeping: it has a letter or a digit. Lines of only rules, bars and dots are
/// Tesseract reading the scan's edges, shadows or lines on the paper.
pub fn is_text(text: &str) -> bool {
    text.chars().any(char::is_alphanumeric)
}

impl Ocr for Tesseract {
    fn clear_language(&self, text: &str) -> Option<&'static OcrLanguage> {
        self.detector()?.clear(text)
    }

    fn read(&self, image: &GrayImage, dpi: Option<f64>, language: &TextLanguage) -> Result<Reading, OcrError> {
        if language.is_detect() {
            return self.read_detecting(image, dpi);
        }
        let ocr = for_text_language(language).ok_or_else(|| OcrError::UnsupportedLanguage(language.clone()))?;
        if !self.store.has_text_model(ocr) {
            return Err(OcrError::ModelMissing(ocr));
        }
        let (lines, words) = self.read_with(&[ocr], image, dpi)?;
        Ok(Reading { lines, detected: None, words })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lines_without_letters_or_digits_are_dropped() {
        assert!(is_text("Kokous 12.3."));
        assert!(is_text("7"));
        assert!(!is_text("| — ."));
        assert!(!is_text(""));
    }

    #[test]
    fn missing_models_are_reported() {
        let dir = tempfile::tempdir().unwrap();
        let ocr = Tesseract::new(ModelStore::new(dir.path().join("dl"), None));
        let page = GrayImage::from_pixel(100, 100, image::Luma([255]));
        let fi = TextLanguage::parse("fi").unwrap();
        assert!(matches!(ocr.read(&page, None, &fi), Err(OcrError::ModelMissing(l)) if l.code == "fin"));
        assert_eq!(ocr.read(&page, None, &TextLanguage::detect()), Err(OcrError::NoDetectionModels));
        let ja = TextLanguage::parse("ja").unwrap();
        assert_eq!(ocr.read(&page, None, &ja), Err(OcrError::UnsupportedLanguage(ja)));
    }
}
