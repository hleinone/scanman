//! The document's own details (title, author, date, …), kept with the set and written into
//! the exports' metadata, never into their visible text.

use serde::{Deserialize, Serialize};

use crate::document_date::DocumentDate;
use crate::language::TextLanguage;

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct DocumentMetadata {
    /// Empty means the set's name.
    pub title: String,
    pub author: String,
    /// As exact as it's known, in its stored form (`DocumentDate`), or empty.
    pub date: String,
    /// A BCP 47 tag such as "fi"; empty means the set's text language.
    pub language: String,
    pub description: String,
    /// Separated by commas.
    pub keywords: String,
    /// Where the paper original is from.
    pub source: String,
}

impl DocumentMetadata {
    pub fn is_empty(&self) -> bool {
        *self == Self::default()
    }

    /// The keywords one by one.
    pub fn keyword_list(&self) -> Vec<&str> {
        self.keywords.split(',').map(str::trim).filter(|k| !k.is_empty()).collect()
    }

    pub fn document_date(&self) -> DocumentDate {
        DocumentDate::from_stored(&self.date)
    }

    /// With the defaults filled in: the set's name as the title, the primary subtag of its
    /// text language as the language (none when it's detected); everything trimmed.
    pub fn resolved(&self, set_name: &str, text_language: &TextLanguage) -> DocumentMetadata {
        let mut m = self.clone();
        for field in [
            &mut m.title,
            &mut m.author,
            &mut m.date,
            &mut m.language,
            &mut m.description,
            &mut m.keywords,
            &mut m.source,
        ] {
            *field = field.trim().to_owned();
        }
        if m.title.is_empty() {
            m.title = set_name.to_owned();
        }
        if m.language.is_empty() && !text_language.is_detect() {
            m.language = text_language.primary().to_owned();
        }
        m
    }

    /// YAML front matter for the Markdown file: only the fields that have a value, every value
    /// a double-quoted string, keywords as a list. Empty when there's nothing.
    pub fn yaml_front_matter(&self) -> String {
        let mut lines = Vec::new();
        let mut field = |key: &str, value: &str| {
            if !value.is_empty() {
                lines.push(format!("{key}: {}", yaml_quoted(value)));
            }
        };
        field("title", &self.title);
        field("author", &self.author);
        field("date", &self.document_date().stored());
        field("lang", &self.language);
        field("description", &self.description);
        let keywords = self.keyword_list();
        if !keywords.is_empty() {
            lines.push("keywords:".to_owned());
            lines.extend(keywords.iter().map(|k| format!("  - {}", yaml_quoted(k))));
        }
        if !self.source.is_empty() {
            lines.push(format!("source: {}", yaml_quoted(&self.source)));
        }
        if lines.is_empty() { String::new() } else { format!("---\n{}\n---\n\n", lines.join("\n")) }
    }
}

/// A YAML double-quoted scalar: backslashes, quotes, line breaks, tabs and other control
/// characters escaped.
pub fn yaml_quoted(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 || c as u32 == 0x7F => out.push_str(&format!("\\x{:02X}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fi() -> TextLanguage {
        TextLanguage::parse("fi-FI").unwrap()
    }

    fn details() -> DocumentMetadata {
        DocumentMetadata {
            author: "Matti Meikäläinen".into(),
            date: "1950-01-01".into(),
            description: "Kyläkoulun \"historia\" ja\nmuistelmat".into(),
            keywords: "koulu, kylä , , 1950-luku".into(),
            source: "Kotiseutuarkisto: kokoelma\\kansio 3".into(),
            ..Default::default()
        }
        .resolved("Kokoelma", &fi())
    }

    #[test]
    fn defaults() {
        let m = DocumentMetadata::default().resolved("Kokoelma", &fi());
        assert_eq!(m.title, "Kokoelma");
        assert_eq!(m.language, "fi");
        let own = DocumentMetadata { title: " Oma otsikko ".into(), language: "sv".into(), ..Default::default() };
        assert_eq!(own.resolved("Kokoelma", &fi()).title, "Oma otsikko");
        assert_eq!(own.resolved("Kokoelma", &fi()).language, "sv");
        assert_eq!(details().keyword_list(), ["koulu", "kylä", "1950-luku"]);
        let detected = DocumentMetadata::default().resolved("K", &TextLanguage::detect());
        assert_eq!(detected.language, "", "a detected language isn't known yet");
    }

    #[test]
    fn yaml_quoting() {
        assert_eq!(yaml_quoted("tavallinen"), "\"tavallinen\"");
        assert_eq!(yaml_quoted("sanoi \"hei\""), "\"sanoi \\\"hei\\\"\"");
        assert_eq!(yaml_quoted("a\\b"), "\"a\\\\b\"");
        assert_eq!(yaml_quoted("rivi\ntoinen\tsarake"), "\"rivi\\ntoinen\\tsarake\"");
        assert_eq!(yaml_quoted("key: value # ei kommentti"), "\"key: value # ei kommentti\"");
        assert_eq!(yaml_quoted("\u{7}"), "\"\\x07\"");
    }

    #[test]
    fn front_matter_has_only_the_fields_with_a_value() {
        assert_eq!(
            details().yaml_front_matter(),
            "---\ntitle: \"Kokoelma\"\nauthor: \"Matti Meikäläinen\"\ndate: \"1950-01-01\"\nlang: \"fi\"\n\
             description: \"Kyläkoulun \\\"historia\\\" ja\\nmuistelmat\"\nkeywords:\n  - \"koulu\"\n  - \"kylä\"\n\
             \x20 - \"1950-luku\"\nsource: \"Kotiseutuarkisto: kokoelma\\\\kansio 3\"\n---\n\n"
        );
        assert_eq!(DocumentMetadata::default().yaml_front_matter(), "");
    }

    #[test]
    fn only_stored_dates_go_into_the_front_matter() {
        let m = DocumentMetadata { date: "kesällä 1950".into(), ..Default::default() };
        assert_eq!(m.yaml_front_matter(), "");
        let m = DocumentMetadata { date: "2022-07".into(), ..Default::default() };
        assert!(m.yaml_front_matter().contains("date: \"2022-07\""));
    }

    #[test]
    fn missing_fields_read_as_empty() {
        let m: DocumentMetadata = serde_json::from_str(r#"{"author":"Tekijä"}"#).unwrap();
        assert_eq!(m.author, "Tekijä");
        assert!(m.title.is_empty());
    }
}
