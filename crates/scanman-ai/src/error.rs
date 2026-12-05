//! Why a request to the Claude API (or the keyring) failed. The UI words each kind in its
//! language; the message from the API, if any, goes along as detail. Never carries the key.

#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum AiError {
    /// No API key is saved.
    #[error("no API key")]
    NoKey,
    /// 401: the key is wrong, revoked or mistyped.
    #[error("the API key was rejected: {}", detail(.0))]
    InvalidKey(Option<String>),
    /// 403: the key may not do this (for example, no access to the model).
    #[error("the API key isn't allowed to do this: {}", detail(.0))]
    Forbidden(Option<String>),
    /// 429, after the retries.
    #[error("rate limited: {}", detail(.0))]
    RateLimited(Option<String>),
    /// 529 or another server error, after the retries.
    #[error("the API is overloaded: {}", detail(.0))]
    Overloaded(Option<String>),
    /// Any other HTTP error.
    #[error("HTTP {status}: {}", detail(.message))]
    Api { status: u16, message: Option<String> },
    /// No connection, a timeout, a name that didn't resolve.
    #[error("connection failed: {0}")]
    Connection(String),
    /// The model (or a safety classifier) declined; the category when the API gives one.
    #[error("declined ({})", .category.as_deref().unwrap_or("no category"))]
    Refused { category: Option<String> },
    /// The reply was cut off at `max_tokens`.
    #[error("the reply was cut off at the output limit")]
    TooLong,
    /// The reply wasn't what was asked for.
    #[error("the reply couldn't be read: {0}")]
    BadResponse(String),
    /// Stopped by the user.
    #[error("cancelled")]
    Cancelled,
    /// The keyring couldn't be used.
    #[error("keyring: {0}")]
    Keyring(String),
    /// The page image couldn't be prepared.
    #[error("image: {0}")]
    Image(String),
}

fn detail(message: &Option<String>) -> &str {
    message.as_deref().unwrap_or("no detail")
}

impl AiError {
    /// From an HTTP status and the API's error message.
    pub fn from_status(status: u16, message: Option<String>) -> Self {
        match status {
            401 => Self::InvalidKey(message),
            403 => Self::Forbidden(message),
            429 => Self::RateLimited(message),
            500..=599 => Self::Overloaded(message),
            _ => Self::Api { status, message },
        }
    }

    /// Worth trying again after a pause.
    pub fn is_retryable(&self) -> bool {
        matches!(self, Self::RateLimited(_) | Self::Overloaded(_))
    }
}
