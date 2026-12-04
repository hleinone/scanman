//! The text languages Scanman reads: BCP 47 tags mapped to Tesseract's model names, the
//! `tessdata_best` file of each (pinned and checked) and its `lingua` language and detection
//! data.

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

/// The version of lingua's language model crates the detection data comes from.
pub const LINGUA_MODELS_VERSION: &str = "1.3.0";
pub const CRATES_URL: &str = "https://static.crates.io/crates";

/// A language's detection data for `lingua`: the `models` folder of its
/// `lingua-<name>-language-model` crate on crates.io, downloaded with the language's
/// Tesseract model. The SHA-256 is the crate file's, as crates.io and `Cargo.lock` record it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DetectionData {
    pub lingua: Language,
    /// The crate's language name (`finnish`).
    pub name: &'static str,
    pub sha256: &'static str,
    /// The crate file's size in bytes.
    pub size: u64,
}

impl DetectionData {
    pub fn crate_name(&self) -> String {
        format!("lingua-{}-language-model", self.name)
    }

    pub fn url(&self) -> String {
        let name = self.crate_name();
        format!("{CRATES_URL}/{name}/{name}-{LINGUA_MODELS_VERSION}.crate")
    }

    /// The folder name in the models directory lingua reads (`fi`).
    pub fn folder(&self) -> String {
        self.lingua.iso_code_639_1().to_string()
    }
}

const DETECTION: &[DetectionData] = &[
    DetectionData {
        lingua: Language::Bokmal,
        name: "bokmal",
        sha256: "b443b1ec0498bcf43594f9bf65ae8f5660b5bf21eb769950a245ced8e376ac23",
        size: 2954632,
    },
    DetectionData {
        lingua: Language::Danish,
        name: "danish",
        sha256: "363953413132601a06fe0cae1fffb5d519d0cfb378049cc78b3893edd03a194f",
        size: 3283961,
    },
    DetectionData {
        lingua: Language::Dutch,
        name: "dutch",
        sha256: "fe0da523f4726c05ed557b5a309315c1c161a5ec9ca6036c6c1c799ce492b698",
        size: 3238585,
    },
    DetectionData {
        lingua: Language::English,
        name: "english",
        sha256: "97102de08b134a49f1cce05a1b6f5bf08ef21fe858074ae2b794e7892c43dd4b",
        size: 2589587,
    },
    DetectionData {
        lingua: Language::Estonian,
        name: "estonian",
        sha256: "7095f107a6e89147a9066db6a3f9e1b0a4706323d59a4bb58fa8218d74c1fde8",
        size: 3343172,
    },
    DetectionData {
        lingua: Language::Finnish,
        name: "finnish",
        sha256: "f5b3c44089812704148c89dbe77fb34122c2f6e8182bbf0f72ea69c92e948e9e",
        size: 3239332,
    },
    DetectionData {
        lingua: Language::French,
        name: "french",
        sha256: "45508227e42c9cc5eb202e17c4c40e38ea7b9be9421faeb3ab0fb7ac37d9c681",
        size: 2558887,
    },
    DetectionData {
        lingua: Language::German,
        name: "german",
        sha256: "f584da803e8c135ea22dd3ed321a6b3e2ff3465559606be0a597924ecd465cb2",
        size: 3463282,
    },
    DetectionData {
        lingua: Language::Italian,
        name: "italian",
        sha256: "83a87385ee42f6a0306df81066d4f77c225a337137fc15978a4b319c6bcf4bfe",
        size: 2190758,
    },
    DetectionData {
        lingua: Language::Polish,
        name: "polish",
        sha256: "72eb03e7940b3178c152138a16976e374ed0a3ddc80dc6f0b56984ab1189cb67",
        size: 3761854,
    },
    DetectionData {
        lingua: Language::Portuguese,
        name: "portuguese",
        sha256: "432eda7984456055033ffa168037be9afe0f5c9ecd891bf5f27435247d496b47",
        size: 2297653,
    },
    DetectionData {
        lingua: Language::Spanish,
        name: "spanish",
        sha256: "56395a8d96c892130a9efb433c5f042977fb75ae5fb6e0058c8814a947459137",
        size: 2505036,
    },
    DetectionData {
        lingua: Language::Swedish,
        name: "swedish",
        sha256: "77c965c5b11d6e1e619a98e393d16f73a0754cb05b5b067b537fd25e9b74bec0",
        size: 3552321,
    },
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

    /// Its detection data for `lingua`.
    pub fn detection(&self) -> &'static DetectionData {
        DETECTION.iter().find(|d| d.lingua == self.lingua).expect("every language has detection data")
    }

    /// Both downloads together, in bytes.
    pub fn download_size(&self) -> u64 {
        self.size + self.detection().size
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
        assert_eq!(DETECTION.len(), LANGUAGES.len());
        for l in LANGUAGES {
            let d = l.detection();
            assert_eq!(d.sha256.len(), 64, "{}", d.name);
            assert!(d.size > 1_000_000, "{}", d.name);
        }
        let fi = for_code("fin").unwrap().detection();
        assert_eq!(
            fi.url(),
            "https://static.crates.io/crates/lingua-finnish-language-model/lingua-finnish-language-model-1.3.0.crate"
        );
        assert_eq!(fi.folder(), "fi");
        assert_eq!(for_code("nor").unwrap().detection().folder(), "nb");
    }
}
