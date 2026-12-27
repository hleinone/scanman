//! Improve with AI: Claude reads a page image again (mostly handwriting), with the OCR text as
//! a hint, and answers with Markdown text and the boxes of the page's pictures. The prompt
//! and the reply's JSON schema are the Swift version's.

use std::io::Cursor;
use std::sync::atomic::AtomicBool;

use serde_json::{Value, json};

use crate::client::MODEL;
use crate::{AiError, Claude, stream};

/// Images are scaled down to this on their long side (the API's own limit is near it).
pub const MAX_IMAGE_SIDE: u32 = 2000;
pub const JPEG_QUALITY: u8 = 85;
/// Room for long pages: the reply is streamed, so it doesn't time out.
pub const MAX_TOKENS: u32 = 64000;

pub const SYSTEM_PROMPT: &str = "You transcribe scanned documents, often handwritten, mostly in Finnish. \
Reproduce the text exactly as written: keep the original language, spelling, line breaks \
and Finnish letters (ä, ö, å). Do not translate, summarize, correct or add anything. \
Mark a word you cannot read as [?].

Write the transcription as Markdown, marking only structure that is really on the page: \
a # heading only for a real heading or title, ## for a subheading, \"- \" or \"1. \" for list items, \
**bold** only where the writing is clearly bold, *italic* only where it is clearly slanted \
or set in italics, and <u>text</u> only where it is clearly underlined. \
Keep each line of the page as its own line; don't join lines and don't escape characters. \
Write a table on the page as a Markdown pipe table, one row per line, a blank cell where \
the page has none; give it a header row only if the table has one, else an empty one.

Each picture, photo, drawing, map, diagram or stamp gets a line of its own where it is \
on the page: ![short description in the document's language](figure:N), numbered 1, 2, … \
in reading order. Give each one's bounding box in figures, as fractions of the image's \
width and height measured from its top-left corner. Doodles and decorations are not \
figures. With no figures, figures is empty. Don't transcribe text that is part of a \
picture (a sign in a photo, the printed or handwritten text of a photographed document \
or form, a stamp's text); a real caption under or next to a picture is text, so keep it.";

/// The reply's shape (structured output): the Markdown text and the figures' boxes.
pub fn response_schema() -> Value {
    json!({
        "type": "object",
        "properties": {
            "transcription": {"type": "string"},
            "figures": {
                "type": "array",
                "items": {
                    "type": "object",
                    "properties": {
                        "number": {"type": "integer"},
                        "description": {"type": "string"},
                        "x": {"type": "number"},
                        "y": {"type": "number"},
                        "width": {"type": "number"},
                        "height": {"type": "number"}
                    },
                    "required": ["number", "description", "x", "y", "width", "height"],
                    "additionalProperties": false
                }
            }
        },
        "required": ["transcription", "figures"],
        "additionalProperties": false
    })
}

/// A transcription: Markdown with `![…](figure:N)` tags, and the figures.
#[derive(Debug, Clone, PartialEq)]
pub struct Transcription {
    pub text: String,
    pub figures: Vec<AiFigure>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct AiFigure {
    /// N in the text's `figure:N`.
    pub number: i64,
    pub description: String,
    /// Shares of the image, origin top-left: x, y, width, height.
    pub rect: [f64; 4],
}

/// The English name of a text language for the prompt; "detect it" for `und`.
pub fn language_name(tag: &str) -> String {
    let primary = tag.split('-').next().unwrap_or(tag);
    match primary {
        "und" | "" => "detect it",
        "fi" => "Finnish",
        "sv" => "Swedish",
        "en" => "English",
        "de" => "German",
        "fr" => "French",
        "es" => "Spanish",
        "it" => "Italian",
        "nl" => "Dutch",
        "da" => "Danish",
        "nb" | "no" | "nn" => "Norwegian",
        "et" => "Estonian",
        "pt" => "Portuguese",
        "pl" => "Polish",
        other => other,
    }
    .to_owned()
}

pub fn user_text(draft: &str, language: &str) -> String {
    format!(
        "Language: {}. A first OCR attempt, which may contain errors, is below. \
Use it only as a hint; the image is the source of truth.\n<ocr_draft>\n{draft}\n</ocr_draft>",
        language_name(language)
    )
}

/// The request: the page image (JPEG), the OCR draft and the set's language tag.
pub fn request_body(jpeg: &[u8], draft: &str, language: &str) -> Value {
    use base64::Engine;
    json!({
        "model": MODEL,
        "max_tokens": MAX_TOKENS,
        "stream": true,
        // On a safety-classifier decline, the API runs the request on a fallback model.
        "fallbacks": "default",
        "output_config": {
            "effort": "high",
            "format": {"type": "json_schema", "schema": response_schema()}
        },
        "system": SYSTEM_PROMPT,
        "messages": [{
            "role": "user",
            "content": [
                {"type": "image", "source": {
                    "type": "base64",
                    "media_type": "image/jpeg",
                    "data": base64::engine::general_purpose::STANDARD.encode(jpeg)
                }},
                {"type": "text", "text": user_text(draft, language)}
            ]
        }]
    })
}

/// The page image for sending: scaled down to `MAX_IMAGE_SIDE` and made a JPEG.
pub fn jpeg(image: &image::DynamicImage) -> Result<Vec<u8>, AiError> {
    let (w, h) = (image.width(), image.height());
    let scaled = if w.max(h) > MAX_IMAGE_SIDE {
        image.resize(MAX_IMAGE_SIDE, MAX_IMAGE_SIDE, image::imageops::FilterType::Triangle)
    } else {
        image.clone()
    };
    let rgb = scaled.to_rgb8();
    let mut out = Cursor::new(Vec::new());
    image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, JPEG_QUALITY)
        .encode_image(&rgb)
        .map_err(|e| AiError::Image(e.to_string()))?;
    Ok(out.into_inner())
}

/// The reply's text read as a transcription: the structured JSON, else plain text (between
/// `<transcription>` tags if there are any) without figures.
pub fn parse(text: &str) -> Transcription {
    structured(text).unwrap_or_else(|| Transcription { text: extract(text), figures: Vec::new() })
}

/// The structured reply, if `text` is one. Boxes are clamped to the page; tiny ones dropped.
fn structured(text: &str) -> Option<Transcription> {
    let json: Value = serde_json::from_str(text.trim()).ok()?;
    let transcription = json["transcription"].as_str()?;
    let figures = json["figures"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|f| {
            let (x, y, w, h) = (f["x"].as_f64()?, f["y"].as_f64()?, f["width"].as_f64()?, f["height"].as_f64()?);
            let (x0, y0) = (x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
            let (x1, y1) = ((x + w).clamp(0.0, 1.0), (y + h).clamp(0.0, 1.0));
            (x1 - x0 > 0.005 && y1 - y0 > 0.005).then(|| AiFigure {
                number: f["number"].as_i64().unwrap_or(0),
                description: f["description"].as_str().unwrap_or("").trim().to_owned(),
                rect: [x0, y0, x1 - x0, y1 - y0],
            })
        })
        .collect();
    Some(Transcription { text: transcription.trim().to_owned(), figures })
}

/// The text between `<transcription>` tags, or all of it. Trimmed.
fn extract(text: &str) -> String {
    let inner = match text.split_once("<transcription>") {
        Some((_, after)) => after.split_once("</transcription>").map_or(after, |(inside, _)| inside),
        None => text,
    };
    inner.trim().to_owned()
}

impl Claude {
    /// Sends the page (`jpeg`) to Claude with the OCR `draft` and reads the streamed reply;
    /// `progress` gets the characters received so far. Tried once: the caller knows of the
    /// other pages being read, and waits for them all.
    pub fn transcribe(
        &self,
        key: &str,
        jpeg: &[u8],
        draft: &str,
        language: &str,
        cancel: &AtomicBool,
        progress: impl FnMut(usize),
    ) -> Result<Transcription, AiError> {
        let body = request_body(jpeg, draft, language);
        let reply = self.post_messages_once(key, &body, cancel)?;
        let streamed = stream::read(reply.into_body().into_reader(), cancel, progress)?.checked()?;
        let text = streamed.text();
        if structured(&text).is_none()
            && let Some(after) = streamed.text_after_fallback()
            && let Some(t) = structured(&after)
        {
            return Ok(t);
        }
        // JSON that isn't the transcription (cut short, another shape) never becomes page text.
        if structured(&text).is_none() && text.trim_start().starts_with('{') {
            return Err(AiError::BadResponse("the reply isn't the expected JSON".into()));
        }
        Ok(parse(&text))
    }
}
