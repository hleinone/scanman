//! The language a set's pages are written in, as a standard BCP 47 tag.
//!
//! `und` ("undetermined") means: detect it from the page. Mapping to OCR engine codes
//! (Tesseract's `fin`, `swe`, …) is `scanman-ocr`'s job, not this one's.

use std::fmt;
use std::str::FromStr;

use oxilangtag::LanguageTag;
use serde::{Deserialize, Deserializer, Serialize, Serializer};

/// A valid BCP 47 language tag, such as `fi-FI`, `sv`, `zh-Hant` or `und`.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct TextLanguage(String);

/// The tag for "detect the language".
pub const DETECT: &str = "und";

#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("not a language tag: {0:?}")]
pub struct InvalidLanguage(pub String);

impl TextLanguage {
    /// Detect the language from the page.
    pub fn detect() -> Self {
        Self(DETECT.to_owned())
    }

    /// The default for new sets: English (Hannu's choice for the Rust version).
    pub fn default_for_new_sets() -> Self {
        Self("en".to_owned())
    }

    /// Parses and checks a tag. Case is normalized as BCP 47 recommends (`fi-fi` → `fi-FI`).
    pub fn parse(tag: &str) -> Result<Self, InvalidLanguage> {
        let trimmed = tag.trim();
        let parsed = LanguageTag::parse_and_normalize(trimmed).map_err(|_| InvalidLanguage(tag.to_owned()))?;
        Ok(Self(parsed.into_inner()))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }

    pub fn is_detect(&self) -> bool {
        self.primary() == DETECT
    }

    /// The primary language subtag: `fi-FI` → `fi`.
    pub fn primary(&self) -> &str {
        self.0.split('-').next().unwrap_or(&self.0)
    }
}

impl Default for TextLanguage {
    fn default() -> Self {
        Self::default_for_new_sets()
    }
}

impl fmt::Display for TextLanguage {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl FromStr for TextLanguage {
    type Err = InvalidLanguage;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        Self::parse(s)
    }
}

impl Serialize for TextLanguage {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_str(&self.0)
    }
}

impl<'de> Deserialize<'de> for TextLanguage {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let s = String::deserialize(d)?;
        Self::parse(&s).map_err(serde::de::Error::custom)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn standard_tags_parse_and_normalize() {
        assert_eq!(TextLanguage::parse("fi-FI").unwrap().as_str(), "fi-FI");
        assert_eq!(TextLanguage::parse("FI-fi").unwrap().as_str(), "fi-FI");
        assert_eq!(TextLanguage::parse("zh-hant").unwrap().as_str(), "zh-Hant");
        assert_eq!(TextLanguage::parse(" sv ").unwrap().primary(), "sv");
    }

    #[test]
    fn malformed_tags_are_refused() {
        for bad in ["", "fi_FI", "123", "suomi kieli", "x"] {
            assert!(TextLanguage::parse(bad).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn detect_and_default() {
        assert!(TextLanguage::detect().is_detect());
        assert!(TextLanguage::parse("und").unwrap().is_detect());
        assert!(!TextLanguage::parse("fi").unwrap().is_detect());
        assert_eq!(TextLanguage::default().as_str(), "en");
    }

    #[test]
    fn serializes_as_a_plain_string() {
        let json = serde_json::to_string(&TextLanguage::parse("sv-SE").unwrap()).unwrap();
        assert_eq!(json, "\"sv-SE\"");
        assert!(serde_json::from_str::<TextLanguage>("\"no good\"").is_err());
    }
}
