//! AI assist: the API key (kept in the keyring, read once) and its test. Nothing is sent to
//! the API unless the user presses a button that says so.

use scanman_ai::AiError;

use super::App;
use crate::events::AppResult;
use crate::views::AiKeyView;

impl App {
    /// Whether a key is saved, and whether the Swift version's can be taken over. Reads no
    /// secret, so the system asks no permission.
    pub fn ai_key(&self) -> AiKeyView {
        let saved = self.shared.key.lock().unwrap().as_ref().map_or_else(|| self.shared.keys.exists(), Option::is_some);
        AiKeyView { saved, legacy: !saved && self.shared.keys.legacy_exists() }
    }

    /// The saved key, read from the keyring the first time.
    pub(crate) fn key(&self) -> Result<String, AiError> {
        let mut cached = self.shared.key.lock().unwrap();
        if cached.is_none() {
            *cached = Some(self.shared.keys.get()?);
        }
        cached.clone().flatten().ok_or(AiError::NoKey)
    }

    /// Saves `key` (trimmed) in the keyring, replacing any earlier one.
    pub fn save_ai_key(&self, key: &str) -> AppResult<()> {
        let key = key.trim();
        if key.is_empty() {
            return Err(AiError::NoKey.into());
        }
        self.shared.keys.set(key)?;
        *self.shared.key.lock().unwrap() = Some(Some(key.to_owned()));
        Ok(())
    }

    pub fn remove_ai_key(&self) -> AppResult<()> {
        self.shared.keys.delete()?;
        *self.shared.key.lock().unwrap() = Some(None);
        Ok(())
    }

    /// Takes over the Swift version's key (the system may ask the user's permission).
    pub fn use_legacy_ai_key(&self) -> AppResult<()> {
        let key = self.shared.keys.legacy()?.ok_or(AiError::NoKey)?;
        self.save_ai_key(&key)
    }

    /// Checks `draft` (a key typed but not saved), or else the saved key, with a request that
    /// generates nothing. Blocks until the API answers.
    pub fn test_ai_key(&self, draft: Option<&str>) -> AppResult<()> {
        let key = match draft.map(str::trim).filter(|d| !d.is_empty()) {
            Some(draft) => draft.to_owned(),
            None => self.key()?,
        };
        Ok(self.shared.claude.test_key(&key)?)
    }
}
