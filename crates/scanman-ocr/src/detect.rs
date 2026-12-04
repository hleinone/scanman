//! Picking the language from a page's rough text (the quick pass with the Latin-script model),
//! among the languages Scanman offers.

use lingua::{LanguageDetector, LanguageDetectorBuilder};

use crate::languages::{LANGUAGES, OcrLanguage, for_lingua};

/// Fewer letters than this are too little to tell the language from.
pub const MIN_LETTERS: usize = 20;
/// A second language with at least this share of the confidence is read along with the
/// first (a page in two languages).
pub const MIXED: f64 = 0.3;

pub struct Detector {
    lingua: LanguageDetector,
}

impl Default for Detector {
    fn default() -> Self {
        Self::new()
    }
}

impl Detector {
    pub fn new() -> Self {
        let languages: Vec<_> = LANGUAGES.iter().map(|l| l.lingua).collect();
        Self { lingua: LanguageDetectorBuilder::from_languages(&languages).build() }
    }

    /// The languages to read `text`'s page in, the likeliest first: one, or two when the page
    /// seems to mix them and the second one's model is `available`. `None` when there's too
    /// little text to tell.
    pub fn choose(&self, text: &str, available: impl Fn(&OcrLanguage) -> bool) -> Option<Vec<&'static OcrLanguage>> {
        if text.chars().filter(|c| c.is_alphabetic()).count() < MIN_LETTERS {
            return None;
        }
        let values = self.lingua.compute_language_confidence_values(text);
        let (first, confidence) = values.first().copied()?;
        if confidence <= 0.0 {
            return None;
        }
        let mut chosen = vec![for_lingua(first)?];
        if let Some(&(second, share)) = values.get(1)
            && share >= MIXED
            && let Some(second) = for_lingua(second).filter(|l| available(l))
        {
            chosen.push(second);
        }
        Some(chosen)
    }
}

/// Tesseract's language argument for several models: `fin+swe`.
pub fn tesseract_languages(languages: &[&OcrLanguage]) -> String {
    languages.iter().map(|l| l.code).collect::<Vec<_>>().join("+")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn codes(chosen: Option<Vec<&OcrLanguage>>) -> Option<String> {
        chosen.map(|c| tesseract_languages(&c))
    }

    #[test]
    fn languages_are_told_apart_even_without_diacritics() {
        let d = Detector::new();
        let all = |_: &OcrLanguage| true;
        let fi = "Kokous pidettiin kylatalolla tiistaina kello kuusi illalla. Paikalla oli yhdeksan jasenta.";
        assert_eq!(codes(d.choose(fi, all)), Some("fin".into()));
        let en = "The meeting was held at the village hall on Tuesday evening. Nine members were present.";
        assert_eq!(codes(d.choose(en, all)), Some("eng".into()));
        let sv = "Mötet hölls i byagården på tisdagskvällen klockan sex. Nio medlemmar var närvarande.";
        assert_eq!(codes(d.choose(sv, all)), Some("swe".into()));
    }

    #[test]
    fn too_little_text_tells_nothing() {
        let d = Detector::new();
        assert_eq!(codes(d.choose("| — 12 ..", |_| true)), None);
        assert_eq!(codes(d.choose("", |_| true)), None);
    }

    #[test]
    fn a_mixed_page_is_read_with_both_when_the_second_is_there() {
        let d = Detector::new();
        let mixed = "Kokous pidettiin kylätalolla tiistaina kello kuusi illalla. \
                     Mötet hölls i byagården på tisdagskvällen klockan sex.";
        let both = d.choose(mixed, |_| true).unwrap();
        assert_eq!(both.len(), 2, "{}", tesseract_languages(&both));
        let mut codes: Vec<_> = both.iter().map(|l| l.code).collect();
        codes.sort();
        assert_eq!(codes, ["fin", "swe"]);
        let first = both[0];
        let alone = d.choose(mixed, |l| l.code == first.code).unwrap();
        assert_eq!(alone, [first], "the second model isn't downloaded: the first alone");
    }
}
