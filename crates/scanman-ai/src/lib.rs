//! AI assist with Anthropic's Claude API: the requests (Messages API over plain HTTP, as Rust
//! has no official SDK), their errors and retries, and the API key, kept in the system's
//! keyring. Nothing is ever sent unless the user presses a button that says so.

pub mod client;
pub mod details;
pub mod error;
pub mod key;
pub mod stream;
pub mod transcribe;

pub use client::{Claude, Retry};
pub use details::{Claim, DetailsReply};
pub use error::AiError;
pub use key::{KeyStore, MemoryKeys, SystemKeys};
pub use transcribe::{AiFigure, Transcription};
#[cfg(feature = "mock")]
pub mod mock;
