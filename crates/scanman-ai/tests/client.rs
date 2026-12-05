//! The client against a mock server: made-up replies only.

use std::time::Duration;

use scanman_ai::mock::{MockReply, MockServer};
use scanman_ai::{AiError, Claude, Retry};
use serde_json::json;

const KEY: &str = "sk-ant-test-made-up";

fn quick(server: &MockServer) -> Claude {
    Claude::new(&server.url).with_retry(Retry {
        max: 2,
        base: Duration::from_millis(5),
        max_wait: Duration::from_millis(50),
    })
}

#[test]
fn a_working_key_is_checked_without_generating_anything() {
    let server = MockServer::start(vec![MockReply::json(200, json!({"id": "claude-opus-5-5", "type": "model"}))]);
    quick(&server).test_key(KEY).unwrap();
    let request = &server.requests()[0];
    assert_eq!((request.method.as_str(), request.path.as_str()), ("GET", "/v1/models/claude-opus-5-5"));
    assert_eq!(request.header("x-api-key"), Some(KEY));
    assert_eq!(request.header("anthropic-version"), Some("2026-10-21"));
}

#[test]
fn a_rejected_key_says_so_with_the_apis_message() {
    let server = MockServer::start(vec![MockReply::error(401, "invalid x-api-key")]);
    assert_eq!(quick(&server).test_key(KEY), Err(AiError::InvalidKey(Some("invalid x-api-key".into()))));
    let server = MockServer::start(vec![MockReply::error(403, "no access")]);
    assert_eq!(quick(&server).test_key(KEY), Err(AiError::Forbidden(Some("no access".into()))));
}

#[test]
fn rate_limits_and_overload_are_tried_again_twice() {
    let server = MockServer::start(vec![
        MockReply::error(429, "slow down").header("retry-after", "0"),
        MockReply::error(529, "overloaded"),
        MockReply::json(200, json!({})),
    ]);
    quick(&server).test_key(KEY).unwrap();
    assert_eq!(server.requests().len(), 3);

    let server = MockServer::start(vec![
        MockReply::error(529, "overloaded"),
        MockReply::error(529, "overloaded"),
        MockReply::error(529, "still overloaded"),
        MockReply::json(200, json!({})),
    ]);
    assert_eq!(quick(&server).test_key(KEY), Err(AiError::Overloaded(Some("still overloaded".into()))));
    assert_eq!(server.requests().len(), 3, "the first try and two more");
}

#[test]
fn other_errors_are_not_tried_again() {
    let server = MockServer::start(vec![MockReply::error(400, "bad request"), MockReply::json(200, json!({}))]);
    assert_eq!(quick(&server).test_key(KEY), Err(AiError::Api { status: 400, message: Some("bad request".into()) }));
    assert_eq!(server.requests().len(), 1);
}

#[test]
fn no_connection_is_its_own_error() {
    // Nothing listens on port 9 of this machine.
    let claude = Claude::new("http://127.0.0.1:9");
    assert!(matches!(claude.test_key(KEY), Err(AiError::Connection(_))));
}
