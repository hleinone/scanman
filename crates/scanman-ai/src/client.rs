//! Requests to Anthropic's Claude API over plain HTTP (`ureq`, blocking: the application
//! calls it from its own worker threads). Rate limits and overload are retried after the
//! server's `retry-after`, at most twice.

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use ureq::Agent;
use ureq::http::Response;

use crate::AiError;

/// The model every request uses: the same as the Swift version.
pub const MODEL: &str = "claude-opus-5-5";
pub const API_BASE: &str = "https://api.anthropic.com";
pub const API_VERSION: &str = "2026-10-21";
/// Server-side fallbacks: a request a safety classifier declines is run again on the
/// recommended fallback model within the same call.
pub const FALLBACK_BETA: &str = "server-side-fallback-2026-07-01";

/// How failed requests are tried again.
#[derive(Debug, Clone, Copy)]
pub struct Retry {
    /// Tries after the first.
    pub max: u32,
    /// The wait before the first retry when the server doesn't say; doubled each time.
    pub base: Duration,
    /// The longest wait, whatever the server says.
    pub max_wait: Duration,
}

impl Default for Retry {
    fn default() -> Self {
        Self { max: 2, base: Duration::from_secs(2), max_wait: Duration::from_secs(60) }
    }
}

/// The Claude API at `base` (Anthropic's, or a test server).
pub struct Claude {
    base: String,
    agent: Agent,
    retry: Retry,
}

impl Default for Claude {
    fn default() -> Self {
        Self::new(API_BASE)
    }
}

/// A reply: its status, and the body when it succeeded.
pub type Reply = Response<ureq::Body>;

impl Claude {
    pub fn new(base: &str) -> Self {
        let agent = Agent::config_builder()
            .http_status_as_error(false)
            .timeout_connect(Some(Duration::from_secs(30)))
            // A stalled connection ends with an error instead of waiting forever. The stream
            // carries pings between its parts, so two minutes of silence means it's gone.
            .timeout_send_body(Some(Duration::from_secs(120)))
            .timeout_recv_response(Some(Duration::from_secs(120)))
            .timeout_per_read(Some(Duration::from_secs(120)))
            .build()
            .into();
        Self { base: base.trim_end_matches('/').to_owned(), agent, retry: Retry::default() }
    }

    pub fn with_retry(mut self, retry: Retry) -> Self {
        self.retry = retry;
        self
    }

    pub fn url(&self, path: &str) -> String {
        format!("{}{path}", self.base)
    }

    /// Checks the key without generating anything (so without cost): looks up the model the
    /// application uses, which also shows that the key may use it.
    pub fn test_key(&self, key: &str) -> Result<(), AiError> {
        let never = AtomicBool::new(false);
        let url = self.url(&format!("/v1/models/{MODEL}"));
        self.send(&never, || {
            self.agent.get(&url).header("x-api-key", key).header("anthropic-version", API_VERSION).call()
        })
        .map(drop)
    }

    /// A POST of `body` (JSON) to the Messages API, with the key and the version and beta
    /// headers; retried as `Retry` says. The reply is a success (2xx).
    pub fn post_messages(&self, key: &str, body: &serde_json::Value, cancel: &AtomicBool) -> Result<Reply, AiError> {
        let url = self.url("/v1/messages");
        let bytes = serde_json::to_vec(body).expect("plain JSON");
        self.send(cancel, || {
            self.agent
                .post(&url)
                .header("x-api-key", key)
                .header("anthropic-version", API_VERSION)
                .header("anthropic-beta", FALLBACK_BETA)
                .header("content-type", "application/json")
                .send(&bytes[..])
        })
    }

    /// Runs `request`, trying again after a rate limit or overload, until it succeeds, fails
    /// otherwise, runs out of retries or is cancelled.
    fn send(&self, cancel: &AtomicBool, request: impl Fn() -> Result<Reply, ureq::Error>) -> Result<Reply, AiError> {
        let mut attempt = 0;
        loop {
            if cancel.load(Ordering::Relaxed) {
                return Err(AiError::Cancelled);
            }
            let reply = request().map_err(connection)?;
            let status = reply.status().as_u16();
            if (200..300).contains(&status) {
                return Ok(reply);
            }
            let after = retry_after(&reply);
            let error = AiError::from_status(status, error_message(reply));
            if !error.is_retryable() || attempt >= self.retry.max {
                return Err(error);
            }
            let wait = after.unwrap_or(self.retry.base * 2u32.pow(attempt)).min(self.retry.max_wait);
            sleep(wait, cancel)?;
            attempt += 1;
        }
    }
}

fn connection(e: ureq::Error) -> AiError {
    AiError::Connection(e.to_string())
}

/// The server's `retry-after` (seconds).
fn retry_after(reply: &Reply) -> Option<Duration> {
    let value = reply.headers().get("retry-after")?.to_str().ok()?;
    value.trim().parse::<f64>().ok().filter(|s| s.is_finite() && *s >= 0.0).map(Duration::from_secs_f64)
}

/// The API's own error message (`{"type":"error","error":{"message":…}}`).
fn error_message(mut reply: Reply) -> Option<String> {
    let text = reply.body_mut().read_to_string().ok()?;
    let json: serde_json::Value = serde_json::from_str(&text).ok()?;
    json["error"]["message"].as_str().map(str::to_owned).filter(|m| !m.is_empty())
}

/// Waits `wait`, or less if cancelled.
fn sleep(wait: Duration, cancel: &AtomicBool) -> Result<(), AiError> {
    let end = Instant::now() + wait;
    while Instant::now() < end {
        if cancel.load(Ordering::Relaxed) {
            return Err(AiError::Cancelled);
        }
        std::thread::sleep((end - Instant::now()).min(Duration::from_millis(50)));
    }
    Ok(())
}
