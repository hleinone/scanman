//! Scanman's text recognition: the `Ocr` trait, its Tesseract implementation, the language
//! models (downloaded on demand, detection models bundled) and language detection.
//!
//! BCP 47 tags (`scanman_core::TextLanguage`) are mapped to Tesseract's codes only here.

use image::GrayImage;
use scanman_core::TextLanguage;
use scanman_core::model::{TextLine, Word};

pub mod detect;
pub mod languages;
pub mod models;
pub mod spelling;
pub mod tesseract;

pub use languages::{LANGUAGES, OcrLanguage};
pub use models::ModelStore;
pub use tesseract::Tesseract;

/// What reading a page gives.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Reading {
    /// In reading order; boxes normalized with the origin at the top-left.
    pub lines: Vec<TextLine>,
    /// The language found when reading with `und`.
    pub detected: Option<TextLanguage>,
    /// Each line's words with their boxes, line by line (empty when not known).
    pub words: Vec<Vec<Word>>,
}

#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum OcrError {
    #[error("{0} isn't a language Scanman can read")]
    UnsupportedLanguage(TextLanguage),
    /// The page waits until the model is downloaded.
    #[error("the model for {} isn't downloaded", .0.code)]
    ModelMissing(&'static OcrLanguage),
    #[error("the models for detecting the language are missing")]
    NoDetectionModels,
    /// "Detect automatically" chooses among the downloaded languages, and there are none.
    #[error("no language is downloaded to detect")]
    NoDetectionLanguages,
    #[error("text in {0} script can't be read yet")]
    UnsupportedScript(String),
    #[error("Tesseract: {0}")]
    Engine(String),
}

/// Reads the text on a page image.
pub trait Ocr: Send + Sync {
    /// Reads `image` (grey, upright) in `language`; `und` detects the language first.
    /// `dpi` is the scan's resolution, when known.
    fn read(&self, image: &GrayImage, dpi: Option<f64>, language: &TextLanguage) -> Result<Reading, OcrError>;

    /// `text`'s language when it's clear, among the downloaded languages.
    fn clear_language(&self, _text: &str) -> Option<&'static languages::OcrLanguage> {
        None
    }
}
