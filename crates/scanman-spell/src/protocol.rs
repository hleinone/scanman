//! The requests and answers, one JSON object per line.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::engine::Engines;

/// Bumped when a request or an answer changes shape.
pub const PROTOCOL: u32 = 1;

#[derive(Debug, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
pub enum Request {
    Hello,
    Check { dictionary: PathBuf, words: Vec<String> },
    Suggest { dictionary: PathBuf, word: String },
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Answer {
    Ok(Value),
    Error(String),
}

/// The answer to one request line, as a JSON line.
pub fn answer(line: &str, engines: &mut Engines) -> String {
    let answer = match serde_json::from_str::<Request>(line) {
        Err(e) => Answer::Error(format!("not a request: {e}")),
        Ok(request) => match handle(request, engines) {
            Ok(value) => Answer::Ok(value),
            Err(message) => Answer::Error(message),
        },
    };
    serde_json::to_string(&answer).expect("answers are plain JSON")
}

fn handle(request: Request, engines: &mut Engines) -> Result<Value, String> {
    match request {
        Request::Hello => Ok(json!({ "protocol": PROTOCOL, "version": env!("CARGO_PKG_VERSION") })),
        Request::Check { dictionary, words } => {
            let engine = engines.open(&dictionary)?;
            let known: Vec<bool> = words.iter().map(|w| engine.check(w)).collect();
            Ok(json!({ "known": known }))
        }
        Request::Suggest { dictionary, word } => {
            let engine = engines.open(&dictionary)?;
            Ok(json!({ "suggestions": engine.suggest(&word) }))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hello_and_bad_requests() {
        let mut engines = Engines::default();
        let hello: Value = serde_json::from_str(&answer(r#"{"op":"hello"}"#, &mut engines)).unwrap();
        assert_eq!(hello["ok"]["protocol"], 1);
        let bad: Value = serde_json::from_str(&answer("{", &mut engines)).unwrap();
        assert!(bad["error"].as_str().unwrap().starts_with("not a request"));
        let missing: Value =
            serde_json::from_str(&answer(r#"{"op":"check","dictionary":"/nowhere","words":["a"]}"#, &mut engines))
                .unwrap();
        assert!(missing["error"].as_str().unwrap().contains("/nowhere"), "{missing}");
    }

    #[test]
    fn checks_and_suggests_with_a_hunspell_dictionary() {
        let dir = crate::hunspell::tests::small_dictionary();
        let path = serde_json::to_string(dir.path()).unwrap();
        let mut engines = Engines::default();
        let check = format!(r#"{{"op":"check","dictionary":{path},"words":["talo","taloissa","tallo"]}}"#);
        let checked: Value = serde_json::from_str(&answer(&check, &mut engines)).unwrap();
        assert_eq!(checked["ok"]["known"], json!([true, true, false]));
        let suggest = format!(r#"{{"op":"suggest","dictionary":{path},"word":"tallo"}}"#);
        let suggested: Value = serde_json::from_str(&answer(&suggest, &mut engines)).unwrap();
        assert!(suggested["ok"]["suggestions"].as_array().unwrap().contains(&json!("talo")), "{suggested}");
    }
}
