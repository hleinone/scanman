//! Reading a streamed Messages API reply (server-sent events): the text as it comes, why the
//! model stopped, and any refusal. A server-side fallback keeps the partial text and goes on
//! after a `fallback` block, so the text is every text block in order.

use std::io::{BufRead, BufReader, Read};
use std::sync::atomic::{AtomicBool, Ordering};

use serde_json::Value;

use crate::AiError;

/// A finished reply.
#[derive(Debug, Default, Clone, PartialEq)]
pub struct Streamed {
    /// Text blocks in order; a `None` marks a fallback to another model.
    pub blocks: Vec<Option<String>>,
    pub stop_reason: Option<String>,
    pub refusal_category: Option<String>,
}

impl Streamed {
    /// All text, the fallback model's continuation included.
    pub fn text(&self) -> String {
        self.blocks.iter().flatten().map(String::as_str).collect()
    }

    /// Only what came after the last fallback.
    pub fn text_after_fallback(&self) -> Option<String> {
        let last = self.blocks.iter().rposition(Option::is_none)?;
        Some(self.blocks[last + 1..].iter().flatten().map(String::as_str).collect())
    }

    /// The reply's text, after checking why the model stopped.
    pub fn checked(self) -> Result<Self, AiError> {
        match self.stop_reason.as_deref() {
            Some("refusal") => Err(AiError::Refused { category: self.refusal_category }),
            Some("max_tokens") => Err(AiError::TooLong),
            Some(_) => Ok(self),
            None => Err(AiError::BadResponse("the reply ended early".into())),
        }
    }
}

/// Reads the event stream from `body`, calling `progress` with the number of characters
/// received so far. Stops with `Cancelled` when `cancel` is set.
pub fn read(body: impl Read, cancel: &AtomicBool, mut progress: impl FnMut(usize)) -> Result<Streamed, AiError> {
    let mut reply = Streamed::default();
    let mut received = 0;
    let mut event = String::new();
    let mut data = String::new();
    let mut lines = BufReader::new(body).lines();
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err(AiError::Cancelled);
        }
        let line = match lines.next() {
            Some(line) => line.map_err(|e| AiError::Connection(e.to_string()))?,
            // The end without a blank line: what's gathered is the last event.
            None if !data.is_empty() => String::new(),
            None => break,
        };
        if let Some(name) = line.strip_prefix("event:") {
            event = name.trim().to_owned();
        } else if let Some(more) = line.strip_prefix("data:") {
            data.push_str(more.trim_start());
        } else if line.is_empty() && !data.is_empty() {
            let json: Value = serde_json::from_str(&data).map_err(|e| AiError::BadResponse(e.to_string()))?;
            data.clear();
            let kind = json["type"].as_str().unwrap_or(&event).to_owned();
            match kind.as_str() {
                "content_block_start" => reply.blocks.push(match json["content_block"]["type"].as_str() {
                    Some("text") => Some(json["content_block"]["text"].as_str().unwrap_or("").to_owned()),
                    Some("fallback") => None,
                    // Thinking and others carry no text of the reply.
                    _ => Some(String::new()),
                }),
                "content_block_delta" if json["delta"]["type"] == "text_delta" => {
                    let text = json["delta"]["text"].as_str().unwrap_or("");
                    let index = json["index"].as_u64().unwrap_or(0) as usize;
                    if let Some(Some(block)) = reply.blocks.get_mut(index) {
                        block.push_str(text);
                    } else if let Some(Some(block)) = reply.blocks.last_mut() {
                        block.push_str(text);
                    }
                    received += text.chars().count();
                    progress(received);
                }
                "message_delta" => {
                    if let Some(reason) = json["delta"]["stop_reason"].as_str() {
                        reply.stop_reason = Some(reason.to_owned());
                    }
                    if let Some(category) = json["delta"]["stop_details"]["category"].as_str() {
                        reply.refusal_category = Some(category.to_owned());
                    }
                }
                "message_stop" => break,
                "error" => {
                    let message = json["error"]["message"].as_str().map(str::to_owned);
                    return Err(match json["error"]["type"].as_str() {
                        Some("rate_limit_error") => AiError::RateLimited { message, retry_after: None },
                        Some("overloaded_error" | "api_error") => AiError::Overloaded(message),
                        _ => AiError::Api { status: 200, message },
                    });
                }
                _ => {}
            }
        }
    }
    Ok(reply)
}
