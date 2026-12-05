//! Suggested details (from Claude, `scanman-ai`'s `details`) checked against the text and
//! taken into the document's details: the Swift version's `DetailsSuggester.verify`,
//! `DocumentMetadata.filling` and `accepting`. Pure, unit tested.

use crate::document_date::{DocumentDate, Precision};
use crate::metadata::DocumentMetadata;

/// What's suggested; empty (or `None`) where there's nothing to suggest.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Suggestion {
    pub description: String,
    pub keywords: Vec<String>,
    pub author: Option<String>,
    /// In its stored form (`DocumentDate`).
    pub date: Option<String>,
    /// A language tag.
    pub language: Option<String>,
}

impl Suggestion {
    pub fn is_empty(&self) -> bool {
        *self == Self::default()
    }
}

/// A suggestion, and whether its author and date may fill an empty field by themselves:
/// they may when their evidence is near the start or the end of the text (a byline, a
/// letterhead, a dateline, a signature). Evidence elsewhere is only shown, to accept.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Checked {
    pub suggestion: Suggestion,
    pub fill_author: bool,
    pub fill_date: bool,
}

/// A stated value and the quote Claude gave for it.
#[derive(Debug, Clone, PartialEq)]
pub struct Stated {
    pub value: String,
    pub evidence: String,
}

/// The suggestion with only the author and date that hold up: the evidence is in the text
/// sent (whitespace aside), the value is in the evidence, and a date reads as a day, a
/// month or a year.
pub fn check(
    description: &str,
    keywords: &[String],
    author: Option<&Stated>,
    date: Option<&Stated>,
    sent: &str,
) -> Checked {
    let mut checked = Checked {
        suggestion: Suggestion {
            description: description.to_owned(),
            keywords: keywords.to_vec(),
            ..Default::default()
        },
        ..Default::default()
    };
    let text = normalized(sent);
    let holds = |stated: Option<&Stated>| {
        let stated = stated?;
        let (evidence, value) = (normalized(&stated.evidence), normalized(&stated.value));
        if evidence.is_empty() || !evidence.contains(&value) {
            return None;
        }
        let at = text.find(&evidence)?;
        Some((value, near_edge(&text, at, evidence.len())))
    };
    if let Some((author, near)) = holds(author) {
        checked.suggestion.author = Some(author);
        checked.fill_author = near;
    }
    if let Some((date, near)) = holds(date) {
        let parsed = DocumentDate::from_typed(&date);
        if parsed.precision() != Precision::None {
            checked.suggestion.date = Some(parsed.stored());
            checked.fill_date = near;
        }
    }
    checked
}

/// Runs of whitespace as one space, ends trimmed.
pub fn normalized(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Within the first or last 15 % of the text, or its first or last 1,500 characters,
/// whichever is more. `at` and `len` are in bytes.
fn near_edge(text: &str, at: usize, len: usize) -> bool {
    let count = text.chars().count();
    let edge = (count * 15 / 100).max(1500);
    let start = text[..at].chars().count();
    let end = text[at + len..].chars().count();
    start < edge || end < edge
}

impl DocumentMetadata {
    /// A suggestion taken in: it fills the description and keywords where they're empty, and
    /// the author, date and language where they're empty and it may. What would replace
    /// something already there, or may not fill by itself, is returned to show for accepting.
    /// The title and the source are never touched.
    pub fn filling(&self, checked: &Checked) -> (DocumentMetadata, Option<Suggestion>) {
        let s = &checked.suggestion;
        let mut m = self.clone();
        let mut leftover = Suggestion::default();
        let empty = |v: &str| v.trim().is_empty();
        if empty(&m.description) {
            m.description = s.description.clone();
        } else if m.description != s.description {
            leftover.description = s.description.clone();
        }
        if m.keyword_list().is_empty() {
            m.keywords = s.keywords.join(", ");
        } else if m.keyword_list() != s.keywords {
            leftover.keywords = s.keywords.clone();
        }
        if let Some(author) = &s.author {
            if empty(&m.author) && checked.fill_author {
                m.author = author.clone();
            } else if &m.author != author {
                leftover.author = Some(author.clone());
            }
        }
        if let Some(date) = &s.date {
            if empty(&m.date) && checked.fill_date {
                m.date = date.clone();
            } else if &m.date != date {
                leftover.date = Some(date.clone());
            }
        }
        if let Some(language) = &s.language {
            if empty(&m.language) {
                m.language = language.clone();
            } else if &m.language != language {
                leftover.language = Some(language.clone());
            }
        }
        (m, (!leftover.is_empty()).then_some(leftover))
    }

    /// The shown suggestion accepted: it replaces what's there.
    pub fn accepting(&self, s: &Suggestion) -> DocumentMetadata {
        let mut m = self.clone();
        if !s.description.is_empty() {
            m.description = s.description.clone();
        }
        if !s.keywords.is_empty() {
            m.keywords = s.keywords.join(", ");
        }
        if let Some(author) = &s.author {
            m.author = author.clone();
        }
        if let Some(date) = &s.date {
            m.date = date.clone();
        }
        if let Some(language) = &s.language {
            m.language = language.clone();
        }
        m
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SENT: &str = "Hämeenlinna 14.3.1987\n\nHyvä Liisa,\n\nkiitos kirjeestä.\n\nTerveisin   Aino Esimerkki";

    fn stated(value: &str, evidence: &str) -> Stated {
        Stated { value: value.into(), evidence: evidence.into() }
    }

    #[test]
    fn author_and_date_hold_only_with_their_evidence_in_the_text() {
        let keywords = vec!["kirje".to_owned()];
        let author = stated("Aino Esimerkki", "Terveisin Aino Esimerkki");
        let date = stated("14.3.1987", "Hämeenlinna 14.3.1987");
        let c = check("Kirje.", &keywords, Some(&author), Some(&date), SENT);
        assert_eq!(c.suggestion.author.as_deref(), Some("Aino Esimerkki"));
        assert_eq!(c.suggestion.date.as_deref(), Some("1987-03-14"));
        assert!(c.fill_author && c.fill_date, "near the edges of a short text");

        let invented = stated("Matti Meikäläinen", "Terveisin Matti Meikäläinen");
        let not_in_quote = stated("Liisa", "Terveisin Aino Esimerkki");
        let not_a_date = stated("keväällä", "kiitos kirjeestä");
        let c = check("", &[], Some(&invented), Some(&not_a_date), SENT);
        assert_eq!((c.suggestion.author, c.suggestion.date), (None, None));
        assert_eq!(check("", &[], Some(&not_in_quote), None, SENT).suggestion.author, None);
    }

    #[test]
    fn evidence_in_the_middle_of_a_long_text_is_only_shown() {
        let filler = "Tavallista tekstiä ilman nimiä. ".repeat(200);
        let sent = format!("{filler}\nKirjoittanut Aino Esimerkki\n{filler}");
        let author = stated("Aino Esimerkki", "Kirjoittanut Aino Esimerkki");
        let c = check("", &[], Some(&author), None, &sent);
        assert_eq!(c.suggestion.author.as_deref(), Some("Aino Esimerkki"));
        assert!(!c.fill_author);
        let (filled, leftover) = DocumentMetadata::default().filling(&c);
        assert_eq!(filled.author, "");
        assert_eq!(leftover.unwrap().author.as_deref(), Some("Aino Esimerkki"));
    }

    #[test]
    fn filling_keeps_what_was_written_and_returns_the_rest() {
        let checked = Checked {
            suggestion: Suggestion {
                description: "Kirje.".into(),
                keywords: vec!["kirje".into(), "kesä".into()],
                author: Some("Aino Esimerkki".into()),
                date: Some("1987-03-14".into()),
                language: Some("fi".into()),
            },
            fill_author: true,
            fill_date: true,
        };
        let written =
            DocumentMetadata { description: "Oma kuvaus".into(), title: "Kirjeet".into(), ..Default::default() };
        let (filled, leftover) = written.filling(&checked);
        assert_eq!(filled.description, "Oma kuvaus");
        assert_eq!((filled.keywords.as_str(), filled.author.as_str()), ("kirje, kesä", "Aino Esimerkki"));
        assert_eq!(
            (filled.date.as_str(), filled.language.as_str(), filled.title.as_str()),
            ("1987-03-14", "fi", "Kirjeet")
        );
        let leftover = leftover.unwrap();
        assert_eq!(leftover, Suggestion { description: "Kirje.".into(), ..Default::default() });
        assert_eq!(filled.accepting(&leftover).description, "Kirje.");
        assert_eq!(filled.filling(&checked).1.map(|l| l.description), Some("Kirje.".into()));
    }
}
