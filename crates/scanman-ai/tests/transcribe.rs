//! Improve with AI against a mock server: made-up Finnish text and replies only.

use std::sync::atomic::AtomicBool;
use std::time::Duration;

use scanman_ai::mock::{MockReply, MockServer};
use scanman_ai::{AiError, Claude, Retry};
use serde_json::{Value, json};

const KEY: &str = "sk-ant-test-made-up";

fn claude(server: &MockServer) -> Claude {
    Claude::new(&server.url).with_retry(Retry {
        max: 2,
        base: Duration::from_millis(5),
        max_wait: Duration::from_millis(20),
    })
}

/// A streamed reply whose text blocks are `blocks` (`None`: a fallback), sent in small pieces.
fn stream(blocks: &[Option<&str>], stop: Value) -> MockReply {
    let mut events = vec![(
        "message_start",
        json!({"type": "message_start", "message": {"id": "msg_1", "model": "claude-opus-5-5"}}),
    )];
    for (index, block) in blocks.iter().enumerate() {
        match block {
            Some(text) => {
                events.push(("content_block_start", json!({"type": "content_block_start", "index": index, "content_block": {"type": "text", "text": ""}})));
                for piece in text.as_bytes().chunks(7) {
                    let piece = String::from_utf8_lossy(piece);
                    events.push(("content_block_delta", json!({"type": "content_block_delta", "index": index, "delta": {"type": "text_delta", "text": piece}})));
                }
            }
            None => events.push(("content_block_start", json!({"type": "content_block_start", "index": index,
                "content_block": {"type": "fallback", "from": {"model": "claude-opus-5-5"}, "to": {"model": "claude-opus-4-8"}}}))),
        }
        events.push(("content_block_stop", json!({"type": "content_block_stop", "index": index})));
    }
    events.push(("message_delta", json!({"type": "message_delta", "delta": stop, "usage": {"output_tokens": 10}})));
    events.push(("message_stop", json!({"type": "message_stop"})));
    MockReply::events(&events)
}

fn reply(text: &str, figures: Value) -> String {
    json!({"transcription": text, "figures": figures}).to_string()
}

fn transcribe(server: &MockServer) -> Result<scanman_ai::Transcription, AiError> {
    let mut seen = Vec::new();
    let result =
        claude(server).transcribe(KEY, b"jpeg", "Kokous 12.3.", "fi", &AtomicBool::new(false), |n| seen.push(n));
    assert!(seen.windows(2).all(|w| w[0] <= w[1]), "progress only grows");
    result
}

#[test]
fn a_page_is_read_from_the_stream() {
    let text = reply(
        "# Kokous\nPaikalla olivat [?] ja Liisa.\n![Leima](figure:1)",
        json!([{"number": 1, "description": "Leima", "x": 0.7, "y": 0.9, "width": 0.5, "height": 0.2},
               {"number": 2, "description": "Pilkku", "x": 0.1, "y": 0.1, "width": 0.001, "height": 0.1}]),
    );
    let server = MockServer::start(vec![stream(&[Some(&text)], json!({"stop_reason": "end_turn"}))]);
    let t = transcribe(&server).unwrap();
    assert_eq!(t.text, "# Kokous\nPaikalla olivat [?] ja Liisa.\n![Leima](figure:1)");
    assert_eq!(t.figures.len(), 1, "a sliver is dropped");
    let r = t.figures[0].rect;
    assert!(
        (r[0] - 0.7).abs() < 1e-9 && (r[2] - 0.3).abs() < 1e-9 && (r[3] - 0.1).abs() < 1e-9,
        "clamped to the page: {r:?}"
    );

    let request = &server.requests()[0];
    assert_eq!(request.path, "/v1/messages");
    assert_eq!(request.header("x-api-key"), Some(KEY));
    assert_eq!(request.header("anthropic-beta"), Some("server-side-fallback-2026-07-01"));
    let body = request.json();
    assert_eq!(body["model"], "claude-opus-5-5");
    assert_eq!((body["stream"].clone(), body["fallbacks"].clone()), (json!(true), json!("default")));
    assert_eq!(body["output_config"]["effort"], "high");
    assert_eq!(body["output_config"]["format"]["type"], "json_schema");
    for absent in ["thinking", "temperature", "output_format", "top_p"] {
        assert!(body.get(absent).is_none(), "{absent} isn't sent");
    }
    let content = &body["messages"][0]["content"];
    assert_eq!(content[0]["source"]["media_type"], "image/jpeg");
    assert!(
        content[1]["text"].as_str().unwrap().contains("Language: Finnish.")
            && content[1]["text"].as_str().unwrap().contains("Kokous 12.3.")
    );
}

#[test]
fn a_fallback_mid_stream_goes_on_from_the_partial_text() {
    let whole = reply("Rakas Aino,\nkiitos kirjeestä.", json!([]));
    let (first, rest) = whole.split_at(20);
    let server = MockServer::start(vec![stream(&[Some(first), None, Some(rest)], json!({"stop_reason": "end_turn"}))]);
    assert_eq!(transcribe(&server).unwrap().text, "Rakas Aino,\nkiitos kirjeestä.");

    // A fallback that starts over: the text after the boundary is the reply.
    let again = reply("Rakas Aino,", json!([]));
    let server =
        MockServer::start(vec![stream(&[Some("{\"transcr"), None, Some(&again)], json!({"stop_reason": "end_turn"}))]);
    assert_eq!(transcribe(&server).unwrap().text, "Rakas Aino,");
}

#[test]
fn refusals_and_cut_off_replies_are_told() {
    let server = MockServer::start(vec![stream(
        &[],
        json!({"stop_reason": "refusal", "stop_details": {"type": "refusal", "category": "cyber"}}),
    )]);
    assert_eq!(transcribe(&server), Err(AiError::Refused { category: Some("cyber".into()) }));
    let server = MockServer::start(vec![stream(&[], json!({"stop_reason": "refusal", "stop_details": null}))]);
    assert_eq!(transcribe(&server), Err(AiError::Refused { category: None }));
    let server =
        MockServer::start(vec![stream(&[Some("{\"transcription\": \"Pitkä")], json!({"stop_reason": "max_tokens"}))]);
    assert_eq!(transcribe(&server), Err(AiError::TooLong));
}

#[test]
fn json_that_isnt_a_transcription_never_becomes_page_text() {
    let server =
        MockServer::start(vec![stream(&[Some("{\"transcription\": \"Kesken")], json!({"stop_reason": "end_turn"}))]);
    assert!(matches!(transcribe(&server), Err(AiError::BadResponse(_))));
    let server = MockServer::start(vec![stream(&[Some("Pelkkää tekstiä.")], json!({"stop_reason": "end_turn"}))]);
    assert_eq!(transcribe(&server).unwrap().text, "Pelkkää tekstiä.", "plain text is still taken");
}

#[test]
fn an_error_in_the_stream_and_a_busy_api_are_told() {
    let server = MockServer::start(vec![MockReply::events(&[
        ("message_start", json!({"type": "message_start", "message": {}})),
        ("error", json!({"type": "error", "error": {"type": "overloaded_error", "message": "Overloaded"}})),
    ])]);
    assert_eq!(transcribe(&server), Err(AiError::Overloaded(Some("Overloaded".into()))));

    let server = MockServer::start(vec![MockReply::error(429, "slow down").header("retry-after", "7")]);
    let limited = AiError::RateLimited {
        message: Some("slow down".into()),
        retry_after: Some(std::time::Duration::from_secs(7)),
    };
    assert_eq!(transcribe(&server), Err(limited), "tried once: the caller waits");
    assert_eq!(server.requests().len(), 1);
}

#[test]
fn a_plain_reply_is_read_as_text() {
    let server = MockServer::start(vec![stream(
        &[Some("Jotain ennen\n<transcription>\nHei vaan\n</transcription>")],
        json!({"stop_reason": "end_turn"}),
    )]);
    let t = transcribe(&server).unwrap();
    assert_eq!((t.text.as_str(), t.figures.len()), ("Hei vaan", 0));
}

#[test]
fn cancelling_stops_reading() {
    let server = MockServer::start(vec![stream(&[Some(&reply("Hei", json!([])))], json!({"stop_reason": "end_turn"}))]);
    let cancel = AtomicBool::new(true);
    assert_eq!(claude(&server).transcribe(KEY, b"jpeg", "", "und", &cancel, |_| ()), Err(AiError::Cancelled));
}

#[test]
fn page_images_are_scaled_down_to_jpeg() {
    let image = image::DynamicImage::ImageLuma8(image::GrayImage::from_pixel(3000, 1500, image::Luma([200])));
    let jpeg = scanman_ai::transcribe::jpeg(&image).unwrap();
    let back = image::load_from_memory(&jpeg).unwrap();
    assert_eq!((back.width(), back.height()), (2000, 1000));
    assert_eq!(scanman_ai::transcribe::language_name("und"), "detect it");
}
