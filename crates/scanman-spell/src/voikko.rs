//! A small binding to libvoikko, Finnish spelling (linked statically into the helper in
//! release builds). The only `unsafe` code in Scanman's sources lives here.
//!
//! voikko-rs isn't used: its 1.1.0 frees the dictionary path before libvoikko reads it.

#![allow(unsafe_code)]

use std::ffi::{CStr, CString, c_char, c_int};
use std::path::Path;
use std::ptr::NonNull;

#[repr(C)]
struct VoikkoHandle {
    _private: [u8; 0],
}

unsafe extern "C" {
    fn voikkoInit(error: *mut *const c_char, langcode: *const c_char, path: *const c_char) -> *mut VoikkoHandle;
    fn voikkoTerminate(handle: *mut VoikkoHandle);
    fn voikkoSetBooleanOption(handle: *mut VoikkoHandle, option: c_int, value: c_int) -> c_int;
    fn voikkoSpellCstr(handle: *mut VoikkoHandle, word: *const c_char) -> c_int;
    fn voikkoSuggestCstr(handle: *mut VoikkoHandle, word: *const c_char) -> *mut *mut c_char;
    fn voikkoFreeCstrArray(array: *mut *mut c_char);
}

const VOIKKO_SPELL_OK: c_int = 1;
const VOIKKO_OPT_IGNORE_DOT: c_int = 0;
const VOIKKO_OPT_IGNORE_NUMBERS: c_int = 1;

/// One open Finnish dictionary. Used from one thread (the helper has only one).
pub struct Voikko {
    handle: NonNull<VoikkoHandle>,
}

impl Voikko {
    /// Opens the Finnish dictionary in `folder` (the one holding `5/mor-standard/`).
    pub fn open(folder: &Path) -> Result<Self, String> {
        let path = CString::new(folder.to_string_lossy().as_bytes()).map_err(|e| e.to_string())?;
        let mut error: *const c_char = std::ptr::null();
        // SAFETY: both strings are valid and NUL-terminated for the whole call; libvoikko
        // copies what it keeps. `error` is set to a static string on failure.
        let handle = unsafe { voikkoInit(&mut error, c"fi".as_ptr(), path.as_ptr()) };
        let Some(handle) = NonNull::new(handle) else {
            let reason = if error.is_null() {
                "unknown error".to_owned()
            } else {
                // SAFETY: a NUL-terminated static string from libvoikko.
                unsafe { CStr::from_ptr(error) }.to_string_lossy().into_owned()
            };
            return Err(format!("{}: Voikko couldn't open it: {reason}", folder.display()));
        };
        // Words come one by one, without their sentence: a word ending in a period is
        // checked without it, and words with digits ("3-vuotias") are checked as written.
        // SAFETY: a valid handle.
        unsafe {
            voikkoSetBooleanOption(handle.as_ptr(), VOIKKO_OPT_IGNORE_DOT, 1);
            voikkoSetBooleanOption(handle.as_ptr(), VOIKKO_OPT_IGNORE_NUMBERS, 0);
        }
        Ok(Self { handle })
    }

    pub fn check(&self, word: &str) -> bool {
        let Ok(word) = CString::new(word) else { return false };
        // SAFETY: a valid handle and a NUL-terminated UTF-8 string.
        unsafe { voikkoSpellCstr(self.handle.as_ptr(), word.as_ptr()) == VOIKKO_SPELL_OK }
    }

    pub fn suggest(&self, word: &str) -> Vec<String> {
        let Ok(word) = CString::new(word) else { return Vec::new() };
        // SAFETY: a valid handle and a NUL-terminated UTF-8 string. The answer is a
        // NULL-terminated array of strings (or NULL), freed with voikkoFreeCstrArray.
        unsafe {
            let array = voikkoSuggestCstr(self.handle.as_ptr(), word.as_ptr());
            if array.is_null() {
                return Vec::new();
            }
            let mut out = Vec::new();
            let mut at = array;
            while !(*at).is_null() {
                out.push(CStr::from_ptr(*at).to_string_lossy().into_owned());
                at = at.add(1);
            }
            voikkoFreeCstrArray(array);
            out
        }
    }
}

impl Drop for Voikko {
    fn drop(&mut self) {
        // SAFETY: a valid handle, not used after this.
        unsafe { voikkoTerminate(self.handle.as_ptr()) }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Homebrew's Finnish dictionary, where there is one (`brew install libvoikko`).
    fn dictionary() -> Option<std::path::PathBuf> {
        let dir = std::path::PathBuf::from("/opt/homebrew/lib/voikko");
        dir.join("5").is_dir().then_some(dir)
    }

    #[test]
    fn checks_finnish_words_and_compounds() {
        let Some(dir) = dictionary() else { return };
        let v = Voikko::open(&dir).unwrap();
        for known in ["kissa", "linja-auto", "linja-autolla", "pöytäkirja", "Hämeenlinnassa", "kesällä."] {
            assert!(v.check(known), "{known}");
        }
        for unknown in ["kisssa", "linjaautolla", "pöytäkirjja"] {
            assert!(!v.check(unknown), "{unknown}");
        }
        assert!(v.suggest("kisssa").contains(&"kissa".to_owned()));
    }

    #[test]
    fn a_missing_dictionary_is_an_error() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::create_dir(dir.path().join("5")).unwrap();
        // Voikko also looks in the standard places, so this only fails where there's none.
        if dictionary().is_none() {
            assert!(Voikko::open(dir.path()).is_err());
        }
    }
}
