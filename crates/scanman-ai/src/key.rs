//! The Anthropic API key, in the system's keyring (Keychain on macOS, Credential Manager on
//! Windows, the Secret Service on Linux). Never written to files, settings, manifests or
//! logs.

use std::sync::Mutex;

use crate::AiError;

/// This application's entry.
pub const SERVICE: &str = "Scanman 2";
pub const ACCOUNT: &str = "anthropic-api-key";
/// The Swift version's entry (macOS Keychain), offered once when no key is saved here.
pub const LEGACY_SERVICE: &str = "me.hleinone.Scanman";

pub trait KeyStore: Send + Sync {
    /// The saved key, if there is one.
    fn get(&self) -> Result<Option<String>, AiError>;
    /// Whether a key is saved. On macOS this doesn't read the secret, so it asks no permission.
    fn exists(&self) -> bool {
        self.get().is_ok_and(|k| k.is_some())
    }
    fn set(&self, key: &str) -> Result<(), AiError>;
    /// Removes the key; nothing to remove is fine.
    fn delete(&self) -> Result<(), AiError>;
    /// Whether the Swift version saved a key, found without reading it (no permission asked).
    fn legacy_exists(&self) -> bool;
    /// The Swift version's key: reading it may make the system ask the user's permission.
    fn legacy(&self) -> Result<Option<String>, AiError>;
}

/// The system's keyring.
pub struct SystemKeys;

fn keyring(e: keyring::Error) -> AiError {
    AiError::Keyring(e.to_string())
}

fn read(service: &str) -> Result<Option<String>, AiError> {
    let entry = keyring::Entry::new(service, ACCOUNT).map_err(keyring)?;
    match entry.get_password() {
        Ok(key) => Ok(Some(key).filter(|k| !k.trim().is_empty())),
        Err(keyring::Error::NoEntry) => Ok(None),
        Err(e) => Err(keyring(e)),
    }
}

impl KeyStore for SystemKeys {
    fn get(&self) -> Result<Option<String>, AiError> {
        read(SERVICE)
    }

    fn set(&self, key: &str) -> Result<(), AiError> {
        keyring::Entry::new(SERVICE, ACCOUNT).and_then(|e| e.set_password(key)).map_err(keyring)
    }

    fn delete(&self) -> Result<(), AiError> {
        let entry = keyring::Entry::new(SERVICE, ACCOUNT).map_err(keyring)?;
        match entry.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
            Err(e) => Err(keyring(e)),
        }
    }

    #[cfg(target_os = "macos")]
    fn exists(&self) -> bool {
        found(SERVICE)
    }

    #[cfg(target_os = "macos")]
    fn legacy_exists(&self) -> bool {
        found(LEGACY_SERVICE)
    }

    #[cfg(not(target_os = "macos"))]
    fn legacy_exists(&self) -> bool {
        false
    }

    fn legacy(&self) -> Result<Option<String>, AiError> {
        if cfg!(target_os = "macos") { read(LEGACY_SERVICE) } else { Ok(None) }
    }
}

/// Whether the Keychain has a key under `service`: attributes only, as finding an item
/// without its secret needs no permission.
#[cfg(target_os = "macos")]
fn found(service: &str) -> bool {
    use security_framework::item::{ItemClass, ItemSearchOptions};
    ItemSearchOptions::new()
        .class(ItemClass::generic_password())
        .service(service)
        .account(ACCOUNT)
        .load_attributes(true)
        .search()
        .is_ok_and(|found| !found.is_empty())
}

/// A key kept in memory, for tests.
#[derive(Default)]
pub struct MemoryKeys {
    key: Mutex<Option<String>>,
    legacy: Option<String>,
}

impl MemoryKeys {
    pub fn with_legacy(legacy: &str) -> Self {
        Self { key: Mutex::new(None), legacy: Some(legacy.to_owned()) }
    }
}

impl KeyStore for MemoryKeys {
    fn get(&self) -> Result<Option<String>, AiError> {
        Ok(self.key.lock().unwrap().clone())
    }

    fn set(&self, key: &str) -> Result<(), AiError> {
        *self.key.lock().unwrap() = Some(key.to_owned());
        Ok(())
    }

    fn delete(&self) -> Result<(), AiError> {
        *self.key.lock().unwrap() = None;
        Ok(())
    }

    fn legacy_exists(&self) -> bool {
        self.legacy.is_some()
    }

    fn legacy(&self) -> Result<Option<String>, AiError> {
        Ok(self.legacy.clone())
    }
}
