//! Picking the language from a page's rough text (the quick pass with the Latin-script model),
//! among the languages whose detection data is downloaded. `lingua` reads that data from the
//! folder `lingua::set_models_directory` names (`ModelStore::detection_dir`).

use lingua::{LanguageDetector, LanguageDetectorBuilder};

use crate::languages::{OcrLanguage, for_lingua};

/// Fewer letters than this are too little to tell the language from.
pub const MIN_LETTERS: usize = 20;
/// A second language with at least this share of the confidence is read along with the
/// first (a page in two languages).
pub const MIXED: f64 = 0.3;

pub struct Detector {
    languages: Vec<&'static OcrLanguage>,
    lingua: LanguageDetector,
}

impl Detector {
    /// A detector choosing among `languages`, or `None` when there are none. Their models are
    /// read when first needed.
    pub fn new(languages: Vec<&'static OcrLanguage>) -> Option<Self> {
        if languages.is_empty() {
            return None;
        }
        let lingua = languages.iter().map(|l| l.lingua).collect::<Vec<_>>();
        Some(Self { lingua: LanguageDetectorBuilder::from_languages(&lingua).build(), languages })
    }

    pub fn languages(&self) -> &[&'static OcrLanguage] {
        &self.languages
    }

    /// The languages to read `text`'s page in, the likeliest first: one, or two when the page
    /// seems to mix them. `None` when there's too little text to tell, or it's in none of
    /// the languages.
    pub fn choose(&self, text: &str) -> Option<Vec<&'static OcrLanguage>> {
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
            && let Some(second) = for_lingua(second)
        {
            chosen.push(second);
        }
        Some(chosen)
    }
}

impl Detector {
    /// `text`'s language when it's clear: at least `CLEAR` of the confidence.
    pub fn clear(&self, text: &str) -> Option<&'static OcrLanguage> {
        if text.chars().filter(|c| c.is_alphabetic()).count() < MIN_LETTERS {
            return None;
        }
        let values = self.lingua.compute_language_confidence_values(text);
        let &(first, confidence) = values.first()?;
        if confidence >= CLEAR { for_lingua(first) } else { None }
    }
}

/// How sure detection must be to suggest a document's language.
pub const CLEAR: f64 = 0.9;

/// Tesseract's language argument for several models: `fin+swe`.
pub fn tesseract_languages(languages: &[&OcrLanguage]) -> String {
    languages.iter().map(|l| l.code).collect::<Vec<_>>().join("+")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::languages::{LANGUAGES, for_code};
    use std::path::Path;

    fn codes(chosen: Option<Vec<&OcrLanguage>>) -> Option<String> {
        chosen.map(|c| tesseract_languages(&c))
    }

    /// The detection data `scanman-tessdata download` puts in the source tree (see
    /// tests/read.rs), or `None` to skip.
    fn detector(codes: &[&str]) -> Option<Detector> {
        let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../target/tessdata/downloads/lingua");
        let languages: Vec<_> = codes.iter().map(|c| for_code(c).unwrap()).collect();
        if !languages.iter().all(|l| dir.join(l.detection().folder()).join("ngrams.fst").is_file()) {
            eprintln!("no detection data in {}: skipped (see tests/read.rs)", dir.display());
            return None;
        }
        lingua::set_models_directory(dir);
        Detector::new(languages)
    }

    #[test]
    fn languages_are_told_apart_even_without_diacritics() {
        let Some(d) = detector(&["fin", "eng", "swe"]) else { return };
        let fi = "Kokous pidettiin kylatalolla tiistaina kello kuusi illalla. Paikalla oli yhdeksan jasenta.";
        assert_eq!(codes(d.choose(fi)), Some("fin".into()));
        let en = "The meeting was held at the village hall on Tuesday evening. Nine members were present.";
        assert_eq!(codes(d.choose(en)), Some("eng".into()));
        let sv = "Mötet hölls i byagården på tisdagskvällen klockan sex. Nio medlemmar var närvarande.";
        assert_eq!(codes(d.choose(sv)), Some("swe".into()));
    }

    #[test]
    fn languages_added_later_are_told_apart() {
        let Some(d) = detector(&["fin", "eng", "ces", "sqi", "fil", "mri"]) else { return };
        let cs = "Schůze se konala v úterý večer na obecním úřadě. Přítomno bylo devět členů.";
        assert_eq!(codes(d.choose(cs)), Some("ces".into()));
        let sq = "Mbledhja u mbajt të martën në mbrëmje në sallën e fshatit. Ishin të pranishëm nëntë anëtarë.";
        assert_eq!(codes(d.choose(sq)), Some("sqi".into()));
        let tl = "Ang pulong ay ginanap sa bulwagan ng nayon noong Martes ng gabi. Siyam na kasapi ang dumalo.";
        assert_eq!(codes(d.choose(tl)), Some("fil".into()));
        let mi = "I tū te hui ki te whare o te kāinga i te pō o te Tūrei. E iwa ngā mema i reira.";
        assert_eq!(codes(d.choose(mi)), Some("mri".into()));
    }

    #[test]
    fn only_downloaded_languages_are_chosen() {
        let Some(d) = detector(&["fin"]) else { return };
        let en = "The meeting was held at the village hall on Tuesday evening. Nine members were present.";
        assert_ne!(codes(d.choose(en)), Some("eng".into()));
        assert!(Detector::new(Vec::new()).is_none(), "nothing downloaded: nothing to choose from");
        assert_eq!(LANGUAGES.len(), 40);
    }

    #[test]
    fn too_little_text_tells_nothing() {
        let Some(d) = detector(&["fin", "eng", "swe"]) else { return };
        assert_eq!(codes(d.choose("| — 12 ..")), None);
        assert_eq!(codes(d.choose("")), None);
    }

    #[test]
    fn a_mixed_page_is_read_with_both() {
        let Some(d) = detector(&["fin", "eng", "swe"]) else { return };
        let mixed = "Kokous pidettiin kylätalolla tiistaina kello kuusi illalla. \
                     Mötet hölls i byagården på tisdagskvällen klockan sex.";
        let both = d.choose(mixed).unwrap();
        assert_eq!(both.len(), 2, "{}", tesseract_languages(&both));
        let mut codes: Vec<_> = both.iter().map(|l| l.code).collect();
        codes.sort();
        assert_eq!(codes, ["fin", "swe"]);
        let Some(alone) = detector(&[both[0].code]) else { return };
        assert_eq!(alone.choose(mixed).unwrap(), [both[0]], "the second isn't downloaded: the first alone");
    }
}
