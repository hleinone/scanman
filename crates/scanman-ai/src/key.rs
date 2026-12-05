//! The Anthropic API key, in the system's keyring (Keychain on macOS, Credential Manager on
//! Windows, the Secret Service on Linux). Never written to files, settings, manifests or
//! logs.

use std::sync::Mutex;

use crate::AiError;

/// This application's entry.
pub const SERVICE: &str = "Scanman 2";
pub const ACCOUNT: &str = "anthropic-api-key";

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
}

/// The system's keyring.
pub struct SystemKeys;

fn keyring(e: keyring::Error) -> AiError {
    AiError::Keyring(e.to_string())
}

impl KeyStore for SystemKeys {
    fn get(&self) -> Result<Option<String>, AiError> {
        let entry = keyring::Entry::new(SERVICE, ACCOUNT).map_err(keyring)?;
        match entry.get_password() {
            Ok(key) => Ok(Some(key).filter(|k| !k.trim().is_empty())),
            Err(keyring::Error::NoEntry) => Ok(None),
            Err(e) => Err(keyring(e)),
        }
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
        found()
    }
}

/// Whether the Keychain has the key: attributes only, as finding an item without its secret
/// needs no permission.
#[cfg(target_os = "macos")]
fn found() -> bool {
    use security_framework::item::{ItemClass, ItemSearchOptions};
    ItemSearchOptions::new()
        .class(ItemClass::generic_password())
        .service(SERVICE)
        .account(ACCOUNT)
        .load_attributes(true)
        .search()
        .is_ok_and(|found| !found.is_empty())
}

/// A key kept in memory, for tests.
#[derive(Default)]
pub struct MemoryKeys {
    key: Mutex<Option<String>>,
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
}
