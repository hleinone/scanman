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

/// Every Latin-script language that both `tessdata_best` and `lingua` have (the bundled
/// detection model reads Latin script only); `lingua` is built with these. Filipino is
/// Tesseract's `fil` with lingua's Tagalog.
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
    lang(
        "af",
        "afr",
        "6f80b369205a51298a2113c662585d52dfc81bb9331c21845538cec959ebe09a",
        12800552,
        Language::Afrikaans,
    ),
    lang("sq", "sqi", "42fa3ff84e1684b8989423d53c9f7d4fb8adaa65a54a3d87f9d259228d01226c", 4631498, Language::Albanian),
    lang(
        "az",
        "aze",
        "6f183760f210177cf8c8eb6bf4821a8e488a4137ad06549ae483266c7cfd455f",
        6281404,
        Language::Azerbaijani,
    ),
    lang("eu", "eus", "cd2d5452b6cc704924e5a0a31667dc5cb9f16d4e5cf7cb0629af3781086af7dd", 7933869, Language::Basque),
    lang("bs", "bos", "009b938969013ce99793a8c90fa06ff2e5ce3fde8036d2790dc2e782829c06eb", 5264248, Language::Bosnian),
    lang("ca", "cat", "dbddfce4cc65e5b127566d85243fe4422ef321f028b74ccf8db5c253f227a61a", 3802329, Language::Catalan),
    lang("hr", "hrv", "a46566f0a1442502028bc0c35f043bc1780cc80e8567ec1b1df13d685c47215e", 11195424, Language::Croatian),
    lang("cs", "ces", "d821773116d3c4e0360ea750066436c60ae45af02c39da3a840a543d761b3f41", 10918912, Language::Czech),
    lang("eo", "epo", "43b6b859a59e26b5787962e100fdd16999b2af918f10ca62bcc3f7d2f9744365", 7402169, Language::Esperanto),
    lang(
        "hu",
        "hun",
        "08786ad5fe25d502d1cfcdf606ba215f320409a1630109582fa1a38d93b3e32d",
        12350405,
        Language::Hungarian,
    ),
    lang("is", "isl", "b4bf195ce73fa9098ccdf7b8b25ffb7cfb1395346bb3fa1355c40d4bc9e6792a", 9486436, Language::Icelandic),
    lang(
        "id",
        "ind",
        "1f6596041ffb4cd5094e5f98764db43cfde04edb8f02b988f90ebc1353ac73b8",
        8253606,
        Language::Indonesian,
    ),
    lang("ga", "gle", "f8e198fb8243be9b167fe49c90794bf5ed3c239e67a79de5e22306e43b0aaa55", 3942458, Language::Irish),
    lang("la", "lat", "60054dd32ac03ebd9b4f87d0665bd491a7ffe0d3ee99ceb91aefaf348b65e94f", 9705145, Language::Latin),
    lang("lv", "lav", "fc5b602bc21987e09468f9ec5baaef1d1a29e26eb334545531294a0af9407c69", 5623473, Language::Latvian),
    lang(
        "lt",
        "lit",
        "7d47a118f60509408e1dae2dd967d7c553a770e57390fedf8e7af07a192fefe3",
        10252680,
        Language::Lithuanian,
    ),
    lang("ms", "msa", "2fa693701d2fb3685cf3e0a64bc1bfb97d66a50f93c07b2ebc0ff360ea62621f", 8230552, Language::Malay),
    lang("mi", "mri", "67d322dcc41ca59929236c85393c6ecc644c29feda149fbe2b95adcb4a1b0494", 3610177, Language::Maori),
    lang("ro", "ron", "93588d7e59a28fad7920db07767345438ee5eeefa3c5f20541dfb9ad083a6d2e", 9595755, Language::Romanian),
    lang("sk", "slk", "3553e335f64408412c8741fec19e443b5fda81d88abe59aa1401cba4e8825bed", 11542252, Language::Slovak),
    lang("sl", "slv", "199c39cc570812db5011ad7e8552c04b0784413043a8e4561d85c8ac364fba5c", 5879151, Language::Slovene),
    lang("sw", "swa", "102ebfc90724b4aebfab5bad0447ab124b7e2e82877b24895b31b0009e6fd0e0", 4914855, Language::Swahili),
    lang("fil", "fil", "04a7d20dcd2e1869375cbf47b59d8ed4ceea98c7f01706269eced3945b763647", 8978743, Language::Tagalog),
    lang("tr", "tur", "e0c3338dc17503dc7d335a507c9ae01b2b46cfd07561171e1e1ac55d85e8e438", 7456265, Language::Turkish),
    lang(
        "vi",
        "vie",
        "b6b49293d95d0b6dbd8780174627e82c75be957b6f4ed9862155540d6b00bb45",
        12435550,
        Language::Vietnamese,
    ),
    lang("cy", "cym", "4f45069e33ef9719dab3417dfbcb9cebb87078bf95a614dcc038cf9d7ae1b580", 8750784, Language::Welsh),
    lang("yo", "yor", "3380579148d53533f0ad740b825248959067f83c3b1903c49d11652054339295", 3736121, Language::Yoruba),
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
    DetectionData {
        lingua: Language::Afrikaans,
        name: "afrikaans",
        sha256: "2810a47263f58358fa22acc425b330a334382f33fcee8f205be672a7ec6d8d4a",
        size: 1727693,
    },
    DetectionData {
        lingua: Language::Albanian,
        name: "albanian",
        sha256: "81be672350a5a37c9aae935dd8520295289cc02d098929484b963b60fb42e174",
        size: 2446767,
    },
    DetectionData {
        lingua: Language::Azerbaijani,
        name: "azerbaijani",
        sha256: "3fdcc775ff75bcc6de0ea5330f65e62644622e29c980a72b437780ba57bba838",
        size: 3073535,
    },
    DetectionData {
        lingua: Language::Basque,
        name: "basque",
        sha256: "5cbea869a4556800f2798c61559fd2e87fd65d7698ce27ad6fba5b1d9ec1fbe9",
        size: 1335307,
    },
    DetectionData {
        lingua: Language::Bosnian,
        name: "bosnian",
        sha256: "04f540ed0441bcdbb0b36c43f306bc2b0892921ceb95e865fe0b8b0c39bb82c4",
        size: 1914390,
    },
    DetectionData {
        lingua: Language::Catalan,
        name: "catalan",
        sha256: "7366ac180de87eb19f32063b8eed1db270ab333f7a450d96250e53b14b0a750f",
        size: 2187366,
    },
    DetectionData {
        lingua: Language::Croatian,
        name: "croatian",
        sha256: "d86b1346b98397e7cf87e8f3fe544fce6514918e6bde253a014eea7ca03c31d8",
        size: 3389508,
    },
    DetectionData {
        lingua: Language::Czech,
        name: "czech",
        sha256: "348f06e4f90e1c2bc597ea3caf52abb9d3dd09ba227fa7cf4f2dc723a9810e98",
        size: 5256761,
    },
    DetectionData {
        lingua: Language::Esperanto,
        name: "esperanto",
        sha256: "13d2a7ae84bfa3ed2a05815ca4a81d34cee7da1a77e830ab933c4debc21d6532",
        size: 2843837,
    },
    DetectionData {
        lingua: Language::Hungarian,
        name: "hungarian",
        sha256: "0d7072b2cdf43438214e82b53c51ad85a16d657e5c07a5a77bef78a4cd39423c",
        size: 6232488,
    },
    DetectionData {
        lingua: Language::Icelandic,
        name: "icelandic",
        sha256: "341fa17414af93a6ccf33c6efda9e65d1476a18785b075a16d53f66c9e19379d",
        size: 3592083,
    },
    DetectionData {
        lingua: Language::Indonesian,
        name: "indonesian",
        sha256: "fe1f2e05145c3fb4172c01c4563f729938c85f77742948444523dfcda2c3e80d",
        size: 2079520,
    },
    DetectionData {
        lingua: Language::Irish,
        name: "irish",
        sha256: "5099708a7fc7081e4171dbc0905691e5e02639d8899558a105720f28522261db",
        size: 1513101,
    },
    DetectionData {
        lingua: Language::Latin,
        name: "latin",
        sha256: "757c1330e893bc532559397d976656a7bb0a42f391f7c946727ffb43a3761e46",
        size: 1442197,
    },
    DetectionData {
        lingua: Language::Latvian,
        name: "latvian",
        sha256: "f1b2f30766e9e1ce10d960ce3eb2da6514fd0ee18c8d617a566b03126140e656",
        size: 3838919,
    },
    DetectionData {
        lingua: Language::Lithuanian,
        name: "lithuanian",
        sha256: "4e4a2a1994e48841c1d2d63099fbd68476615bf0d833fa14a3654f7043e38fc7",
        size: 3972760,
    },
    DetectionData {
        lingua: Language::Malay,
        name: "malay",
        sha256: "10936b2ac22076f9dbb968c71aacbf16c71ed36a92da10f077850d7ec5ded341",
        size: 1221221,
    },
    DetectionData {
        lingua: Language::Maori,
        name: "maori",
        sha256: "d5bbc1e34392b0081209eec7d6b201a062612717c0670dad451066d9026261da",
        size: 611631,
    },
    DetectionData {
        lingua: Language::Romanian,
        name: "romanian",
        sha256: "1051aa082754acfc52110456e29fbbf6d2c648da9a4753a861c34f19325cfab8",
        size: 3092594,
    },
    DetectionData {
        lingua: Language::Slovak,
        name: "slovak",
        sha256: "529a596f3d90b2051b3ead90e864f6ad9e14b43716c3f252268e9e6e43ab28de",
        size: 4487233,
    },
    DetectionData {
        lingua: Language::Slovene,
        name: "slovene",
        sha256: "db52978574611533d873b727281d1c1d0ab2b031331654c1729723b682bc76a1",
        size: 3102006,
    },
    DetectionData {
        lingua: Language::Swahili,
        name: "swahili",
        sha256: "218763c238936496b53d88535e1a4db1eda30c278af682f02d6b836edb08162a",
        size: 425822,
    },
    DetectionData {
        lingua: Language::Tagalog,
        name: "tagalog",
        sha256: "fe7e48a2d97dc20ebe3618c794d45c363299e4930cc2ff2fd21b174130d75e8d",
        size: 1185935,
    },
    DetectionData {
        lingua: Language::Turkish,
        name: "turkish",
        sha256: "2a2ab6b46c596ebd7f58e0db7a3d732c42a2fa48b77094a0737e920a5c47dca0",
        size: 3324609,
    },
    DetectionData {
        lingua: Language::Vietnamese,
        name: "vietnamese",
        sha256: "45ef9a92dce65c6e9fea7f2343e51de8b5b9cd764fa8ae3592c4ba3edd992d4a",
        size: 1326125,
    },
    DetectionData {
        lingua: Language::Welsh,
        name: "welsh",
        sha256: "1057abcd15da2c81baafe25cefa148b5b56d382d645af749084987e1a6d576e2",
        size: 1366597,
    },
    DetectionData {
        lingua: Language::Yoruba,
        name: "yoruba",
        sha256: "6da42216997d892ce8822eae591084555469e1d32e44fe6e181996fb200492d3",
        size: 541933,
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
/// Norwegian Bokmål and Nynorsk share Tesseract's `nor`; Tagalog reads as Filipino). `None`
/// for `und` and for languages not offered.
pub fn for_text_language(language: &TextLanguage) -> Option<&'static OcrLanguage> {
    let primary = match language.primary() {
        "nb" | "nn" => "no",
        "tl" => "fil",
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
        assert_eq!(for_text_language(&tag("cs")).unwrap().code, "ces");
        assert_eq!(for_text_language(&tag("tl")).unwrap().code, "fil");
        assert_eq!(for_text_language(&tag("fil-PH")).unwrap().code, "fil");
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
            assert!(d.size > 100_000, "{}", d.name);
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
