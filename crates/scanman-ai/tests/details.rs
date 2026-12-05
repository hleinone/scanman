//! Suggest details against a mock server: made-up Finnish text and replies only.

use std::sync::atomic::AtomicBool;

use scanman_ai::details::{self, MAX_CHARACTERS};
use scanman_ai::mock::{MockReply, MockServer};
use scanman_ai::{AiError, Claim, Claude};
use serde_json::json;

const TEXT: &str =
    "Hämeenlinna 14.3.1987\n\nHyvä Liisa,\n\nkiitos kirjeestä. Kesällä mökillä.\n\nTerveisin Aino Esimerkki";

#[test]
fn details_are_asked_and_read() {
    let reply = json!({
        "description": " Kirje ystävälle kesän suunnitelmista. ",
        "keywords": ["kirje", " ", "mökki", "kesä "],
        "author": {"value": "Aino Esimerkki", "evidence": "Terveisin Aino Esimerkki", "basis": "signature"},
        "date": {"value": null, "evidence": null, "basis": "none"}
    });
    let server = MockServer::start(vec![MockReply::text_stream(&reply.to_string())]);
    let got = Claude::new(&server.url).suggest_details("sk-ant-made-up", TEXT, "fi", &AtomicBool::new(false)).unwrap();
    assert_eq!(got.description, "Kirje ystävälle kesän suunnitelmista.");
    assert_eq!(got.keywords, ["kirje", "mökki", "kesä"]);
    assert_eq!(
        got.author,
        Some(Claim {
            value: "Aino Esimerkki".into(),
            evidence: "Terveisin Aino Esimerkki".into(),
            basis: "signature".into()
        })
    );
    assert_eq!(got.date, None, "no date stated");

    let request = server.requests()[0].json();
    assert_eq!(request["model"], "claude-opus-5-5");
    assert_eq!(request["output_config"]["effort"], "low");
    assert_eq!(request["output_config"]["format"]["type"], "json_schema");
    assert_eq!(request["fallbacks"], "default");
    assert!(request.get("thinking").is_none() && request.get("temperature").is_none());
    let user = request["messages"][0]["content"].as_str().unwrap();
    assert!(user.starts_with("Write the description and the keywords in Finnish.\n<document>\nHämeenlinna"));
}

#[test]
fn a_reply_that_isnt_details_is_an_error() {
    let server = MockServer::start(vec![MockReply::text_stream("Tämä ei ole JSONia")]);
    let error = Claude::new(&server.url).suggest_details("k", TEXT, "fi", &AtomicBool::new(false)).unwrap_err();
    assert!(matches!(error, AiError::BadResponse(_)), "{error:?}");
}

#[test]
fn a_long_text_keeps_its_start_and_end() {
    let paragraph = "Lorem ipsum dolor sit amet, äöå. ".repeat(30);
    let long: String = (0..200).map(|i| format!("{i}. {paragraph}")).collect::<Vec<_>>().join("\n\n");
    let sent = details::source_text(&long);
    assert!(sent.chars().count() <= MAX_CHARACTERS + 100);
    assert!(sent.starts_with("0. Lorem") && sent.ends_with(&long[long.len() - 40..]));
    assert!(sent.contains("characters left out"));
    assert_eq!(details::source_text(TEXT), TEXT);
}
