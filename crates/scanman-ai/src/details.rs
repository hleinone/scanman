//! Suggest details: Claude reads the document's text and suggests a short description and
//! keywords in the document's language, and its author and date only where the document
//! states them itself, each with a quote as evidence (checked against the text by the
//! caller). The prompt and schema are the Swift version's `DetailsSuggester`.

use std::sync::atomic::AtomicBool;

use serde_json::{Value, json};

use crate::client::MODEL;
use crate::transcribe::language_name;
use crate::{AiError, Claude, stream};

/// At most this many characters of the text are sent (about 15,000 tokens): enough to
/// describe a document from, at a small cost.
pub const MAX_CHARACTERS: usize = 60_000;
/// A longer text: its beginning (where titles and the introduction are) and its end.
pub const HEAD_CHARACTERS: usize = 45_000;
pub const TAIL_CHARACTERS: usize = 12_000;
/// Room for the model's own thinking as well as the reply.
pub const MAX_TOKENS: u32 = 16000;

pub const SYSTEM_PROMPT: &str = "You describe historical documents for an archive. You get the full text of one \
document (scanned and recognized, so it may contain small recognition errors).

Write, in the language you are told: a neutral, factual description of 1 to 3 \
sentences saying what the document is and what it is about, and 3 to 8 keywords \
(subjects, places, people, organisations, time periods) as short base forms. Don't \
invent anything that isn't in the text, don't evaluate it, and don't mention that it \
was scanned or recognized.

Give the document's author and date only if the document itself states its own author \
or its own writing or publication date: for example a byline, a signature, a \
letterhead, a dateline such as \"Hämeenlinna 14.3.1987\", or a title page. Names and dates \
that only appear as subjects in the text (people it discusses, events it describes) \
don't count. When unsure, return null. For each, quote the line or phrase that states \
it exactly as it is written in the text as the evidence, give the value exactly as \
written within that quote, and say where it comes from as the basis; with no author \
or date, give null for the value and the evidence and \"none\" as the basis.";

/// Where a stated author or date comes from.
pub const BASES: [&str; 6] = ["byline", "signature", "letterhead", "dateline", "title_page", "none"];

fn claim_schema() -> Value {
    json!({
        "type": "object",
        "properties": {
            "value": {"anyOf": [{"type": "string"}, {"type": "null"}],
                      "description": "Exactly as written in the evidence, or null."},
            "evidence": {"anyOf": [{"type": "string"}, {"type": "null"}],
                         "description": "A verbatim quote from the text that states it, or null."},
            "basis": {"type": "string", "enum": BASES}
        },
        "required": ["value", "evidence", "basis"],
        "additionalProperties": false
    })
}

pub fn response_schema() -> Value {
    json!({
        "type": "object",
        "properties": {
            "description": {"type": "string", "description": "1 to 3 sentences describing the document."},
            "keywords": {"type": "array", "items": {"type": "string"}, "description": "3 to 8 keywords."},
            "author": claim_schema(),
            "date": claim_schema()
        },
        "required": ["description", "keywords", "author", "date"],
        "additionalProperties": false
    })
}

/// The document's plain text as sent, shortened to `MAX_CHARACTERS` when longer: its first
/// `HEAD_CHARACTERS` and last `TAIL_CHARACTERS`, each cut at a paragraph (or line, or word)
/// boundary, with a note in between of how much was left out.
pub fn source_text(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    if chars.len() <= MAX_CHARACTERS {
        return text.to_owned();
    }
    let head = cut(&chars[..HEAD_CHARACTERS].iter().collect::<String>(), true);
    let tail = cut(&chars[chars.len() - TAIL_CHARACTERS..].iter().collect::<String>(), false);
    let omitted = chars.len() - head.chars().count() - tail.chars().count();
    format!("{head}\n\n[… {omitted} characters left out …]\n\n{tail}")
}

/// `s` shortened to its last (or first) paragraph, line or word boundary.
fn cut(s: &str, keep_start: bool) -> String {
    for separator in ["\n\n", "\n", " "] {
        if keep_start {
            if let Some(at) = s.rfind(separator) {
                return s[..at].to_owned();
            }
        } else if let Some(at) = s.find(separator) {
            return s[at + separator.len()..].to_owned();
        }
    }
    s.to_owned()
}

pub fn user_text(text: &str, language: &str) -> String {
    format!("Write the description and the keywords in {}.\n<document>\n{text}\n</document>", language_name(language))
}

/// The request for `sent` (already `source_text`) in the details' language `language`.
pub fn request_body(sent: &str, language: &str) -> Value {
    json!({
        "model": MODEL,
        "max_tokens": MAX_TOKENS,
        "stream": true,
        "fallbacks": "default",
        "output_config": {
            "effort": "low",
            "format": {"type": "json_schema", "schema": response_schema()}
        },
        "system": SYSTEM_PROMPT,
        "messages": [{"role": "user", "content": user_text(sent, language)}]
    })
}

/// Claude's reply, before its author and date are checked.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct DetailsReply {
    pub description: String,
    pub keywords: Vec<String>,
    pub author: Option<Claim>,
    pub date: Option<Claim>,
}

/// A stated author or date: the value, the quote that states it, and where it's from.
#[derive(Debug, Clone, PartialEq)]
pub struct Claim {
    pub value: String,
    pub evidence: String,
    pub basis: String,
}

/// The reply's JSON, or `BadResponse`.
pub fn parse(text: &str) -> Result<DetailsReply, AiError> {
    let bad = || AiError::BadResponse("the details reply isn't the expected JSON".into());
    let json: Value = serde_json::from_str(text.trim()).map_err(|_| bad())?;
    let description = json["description"].as_str().ok_or_else(bad)?.trim().to_owned();
    let keywords = json["keywords"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .map(str::trim)
        .filter(|k| !k.is_empty())
        .map(str::to_owned)
        .collect();
    let claim = |key: &str| {
        let c = &json[key];
        let value = c["value"].as_str()?.trim();
        let evidence = c["evidence"].as_str()?.trim();
        let basis = c["basis"].as_str()?;
        (!value.is_empty() && !evidence.is_empty() && basis != "none" && BASES.contains(&basis)).then(|| Claim {
            value: value.to_owned(),
            evidence: evidence.to_owned(),
            basis: basis.to_owned(),
        })
    };
    Ok(DetailsReply { description, keywords, author: claim("author"), date: claim("date") })
}

impl Claude {
    /// Asks for details of `sent` (the text as `source_text` gives it) in `language`.
    pub fn suggest_details(
        &self,
        key: &str,
        sent: &str,
        language: &str,
        cancel: &AtomicBool,
    ) -> Result<DetailsReply, AiError> {
        let reply = self.post_messages(key, &request_body(sent, language), cancel)?;
        let streamed = stream::read(reply.into_body().into_reader(), cancel, |_| ())?.checked()?;
        parse(&streamed.text()).or_else(|e| streamed.text_after_fallback().map_or(Err(e), |after| parse(&after)))
    }
}
