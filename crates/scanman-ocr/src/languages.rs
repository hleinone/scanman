//! The text languages Scanman reads: BCP 47 tags mapped to Tesseract's model names, the
//! `tessdata_best` file of each (pinned and checked) and its `lingua` language for detection.

use lingua::Language;
use scanman_core::TextLanguage;

/// The `tessdata_best` release the models come from. Its files are the same as at the
/// repository's head (checked against GitHub's blob ids in December 2026).
pub const TESSDATA_BEST_TAG: &str = "4.1.0";
pub const TESSDATA_BEST_URL: &str = "https://raw.githubusercontent.com/tesseract-ocr/tessdata_best";

/// One language Scanman offers for reading.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct OcrLanguage {
    /// The primary BCP 47 subtag sets are stored with (`fi`).
    pub tag: &'static str,
    /// Tesseract's model name (`fin`).
    pub code: &'static str,
    /// SHA-256 of `<code>.traineddata` in `tessdata_best` at `TESSDATA_BEST_TAG`.
    pub sha256: &'static str,
    /// Its size in bytes, shown when offering the download.
    pub size: u64,
    pub lingua: Language,
}

/// Latin-script languages only for now: the bundled detection model reads Latin script, and
/// these are the ones `lingua` is built with.
pub const LANGUAGES: &[OcrLanguage] = &[
    lang("en", "eng", "8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba", 15400601, Language::English),
    lang("fi", "fin", "96745dd0900fe997541516863d859616df6120430db546424feae72923828423", 14369979, Language::Finnish),
    lang("sv", "swe", "360303308aa5d4a912ac3b3637691152b7532d9bd6e960639db1affb83db7ea9", 14325549, Language::Swedish),
    lang("de", "deu", "8407331d6aa0229dc927685c01a7938fc5a641d1a9524f74838cdac599f0d06e", 8628461, Language::German),
    lang("fr", "fra", "907743d98915c91a3906dfbf6e48b97598346698fe53aaa797e1a064ffcac913", 3972885, Language::French),
    lang("es", "spa", "e2c1ffdad8b30f26c45d4017a9183d3a7f9aa69e59918be4f88b126fac99ab2c", 13570187, Language::Spanish),
    lang("it", "ita", "8df9c89176fb93f56bf4b2d4ede04c01c1f31d4b7697fbd76cc336df700f3f38", 8863635, Language::Italian),
    lang("nl", "nld", "92e7a1ad4bf8082e268de57c7823316ec024935702c6ed2a1e473b3a071aa733", 8903736, Language::Dutch),
    lang("da", "dan", "28901bf4b58a657b511fddafce4ce245a1f21c5ee075734b479d01ab8d4cb6a5", 9758142, Language::Danish),
    lang("no", "nor", "451d52ba1559aa1aecf163ccbfdeced2b9605fbd49480f5e8a53ace29b9eb0e7", 14312333, Language::Bokmal),
    lang("et", "est", "d7bfea95a53c302b378655314adc366e294a5a95d7d611911fce5e66318d3ccd", 15833749, Language::Estonian),
    lang(
        "pt",
        "por",
        "711de9dbb8052067bd42f16b9119967f30bada80d57e2ef24f65d09f531adb04",
        8159939,
        Language::Portuguese,
    ),
    lang("pl", "pol", "e80cc4cefbdface06e9223f43f089556b9dcf104020fbc0a200f6863c57d4405", 11978867, Language::Polish),
];

const fn lang(tag: &'static str, code: &'static str, sha256: &'static str, size: u64, lingua: Language) -> OcrLanguage {
    OcrLanguage { tag, code, sha256, size, lingua }
}

impl OcrLanguage {
    pub fn text_language(&self) -> TextLanguage {
        TextLanguage::parse(self.tag).expect("the table's tags are valid")
    }

    pub fn file_name(&self) -> String {
        format!("{}.traineddata", self.code)
    }

    pub fn url(&self) -> String {
        format!("{TESSDATA_BEST_URL}/{TESSDATA_BEST_TAG}/{}", self.file_name())
    }
}

/// The language for a set's text language, by its primary subtag (`fi-FI` reads as `fi`;
/// Norwegian Bokmål and Nynorsk share Tesseract's `nor`). `None` for `und` and for
/// languages not offered.
pub fn for_text_language(language: &TextLanguage) -> Option<&'static OcrLanguage> {
    let primary = match language.primary() {
        "nb" | "nn" => "no",
        other => other,
    };
    LANGUAGES.iter().find(|l| l.tag == primary)
}

pub fn for_code(code: &str) -> Option<&'static OcrLanguage> {
    LANGUAGES.iter().find(|l| l.code == code)
}

pub fn for_lingua(language: Language) -> Option<&'static OcrLanguage> {
    LANGUAGES.iter().find(|l| l.lingua == language)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tag(s: &str) -> TextLanguage {
        TextLanguage::parse(s).unwrap()
    }

    #[test]
    fn bcp47_tags_map_to_tesseract_codes() {
        assert_eq!(for_text_language(&tag("fi-FI")).unwrap().code, "fin");
        assert_eq!(for_text_language(&tag("sv")).unwrap().code, "swe");
        assert_eq!(for_text_language(&tag("en-GB")).unwrap().code, "eng");
        assert_eq!(for_text_language(&tag("nb")).unwrap().code, "nor");
        assert_eq!(for_text_language(&tag("nn-NO")).unwrap().code, "nor");
        assert!(for_text_language(&tag("und")).is_none());
        assert!(for_text_language(&tag("ja")).is_none());
        assert_eq!(for_code("fin").unwrap().text_language(), tag("fi"));
        assert_eq!(for_lingua(Language::Finnish).unwrap().tag, "fi");
    }

    #[test]
    fn the_table_is_consistent() {
        for l in LANGUAGES {
            assert_eq!(l.sha256.len(), 64, "{}", l.code);
            assert!(l.sha256.bytes().all(|b| b.is_ascii_hexdigit()), "{}", l.code);
            assert!(l.size > 1_000_000, "{}", l.code);
            assert_eq!(LANGUAGES.iter().filter(|o| o.code == l.code).count(), 1);
        }
        assert!(for_code("fin").unwrap().url().ends_with("/4.1.0/fin.traineddata"));
    }
}
