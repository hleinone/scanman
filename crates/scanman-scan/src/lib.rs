//! Scanman's scanners: the `ScannerBackend` / `ScanSession` traits, the ImageCaptureCore
//! backend on macOS (`ica`), the WIA backend on Windows (`wia`), and a fake scanner (`fake`) for tests and for trying the
//! application without one.
//!
//! Flatbed only, one page per scan, always the whole glass.

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::Sender;

pub mod fake;
#[cfg(target_os = "macos")]
#[allow(unsafe_code)]
pub mod ica;
#[cfg(windows)]
#[allow(unsafe_code)]
pub mod wia;

#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct DeviceId(pub String);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Transport {
    Usb,
    Network,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceInfo {
    pub id: DeviceId,
    pub name: String,
    pub transport: Transport,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DeviceEvent {
    Added(DeviceInfo),
    Removed(DeviceId),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ColorMode {
    Gray,
    Color,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ScanOptions {
    /// Wanted resolution; the nearest one the scanner offers is used.
    pub dpi: u32,
    pub color: ColorMode,
}

impl Default for ScanOptions {
    fn default() -> Self {
        Self { dpi: 300, color: ColorMode::Gray }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Capabilities {
    pub resolutions: Vec<u32>,
    /// Width and height of the glass in millimetres.
    pub bed_mm: (f64, f64),
}

/// A finished scan: an image file in a temporary folder, to be moved into the set.
#[derive(Debug, Clone, PartialEq)]
pub struct ScannedImage {
    pub path: PathBuf,
    pub dpi: u32,
}

#[derive(Debug, Clone, PartialEq, thiserror::Error)]
pub enum ScanError {
    #[error("no scanner found")]
    NoScanner,
    #[error("the scanner was disconnected")]
    Disconnected,
    #[error("the scan was cancelled")]
    Cancelled,
    #[error("the scanner didn't answer in time ({0})")]
    Timeout(&'static str),
    #[error("{0}")]
    Failed(String),
}

pub type Result<T, E = ScanError> = std::result::Result<T, E>;

/// Set to stop a scan; the scanner is told to cancel.
#[derive(Debug, Clone, Default)]
pub struct CancelToken(Arc<AtomicBool>);

impl CancelToken {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn cancel(&self) {
        self.0.store(true, Ordering::SeqCst);
    }
    pub fn is_cancelled(&self) -> bool {
        self.0.load(Ordering::SeqCst)
    }
}

/// One kind of scanner access: lists devices and opens sessions.
pub trait ScannerBackend: Send + Sync {
    /// The scanners found so far (finding them takes a few seconds after start).
    fn devices(&self) -> Vec<DeviceInfo>;
    fn open(&self, id: &DeviceId) -> Result<Box<dyn ScanSession>>;
    /// Sends scanners added and removed from now on.
    fn watch(&self, tx: Sender<DeviceEvent>);
}

/// An open scanner. Dropping it closes the session.
pub trait ScanSession: Send {
    fn device(&self) -> &DeviceInfo;
    fn capabilities(&self) -> Result<Capabilities>;
    /// Scans the whole glass. `progress` gets 0…1 when the scanner tells.
    fn scan(
        &mut self,
        options: &ScanOptions,
        progress: &mut dyn FnMut(f64),
        cancel: &CancelToken,
    ) -> Result<ScannedImage>;
}

/// The supported resolution nearest to `wanted` (the lower one on a tie).
pub fn nearest_resolution(supported: &[u32], wanted: u32) -> Option<u32> {
    supported.iter().copied().min_by_key(|&r| (r.abs_diff(wanted), r))
}

/// The backend for this system: ImageCaptureCore on macOS, WIA on Windows, with
/// `SCANMAN_FAKE_SCANNER` set the fake scanner instead (also the only one elsewhere, until
/// Phase 7).
pub fn system_backend() -> Arc<dyn ScannerBackend> {
    if std::env::var_os("SCANMAN_FAKE_SCANNER").is_some() {
        return Arc::new(fake::FakeBackend::default());
    }
    #[cfg(target_os = "macos")]
    {
        Arc::new(ica::IcaBackend::start())
    }
    #[cfg(windows)]
    {
        Arc::new(wia::WiaBackend::start())
    }
    #[cfg(not(any(target_os = "macos", windows)))]
    {
        Arc::new(fake::FakeBackend::without_devices())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_nearest_resolution_is_used() {
        let supported = [75, 150, 300, 600, 1200];
        assert_eq!(nearest_resolution(&supported, 300), Some(300));
        assert_eq!(nearest_resolution(&supported, 400), Some(300));
        assert_eq!(nearest_resolution(&supported, 450), Some(300), "a tie goes down");
        assert_eq!(nearest_resolution(&supported, 500), Some(600));
        assert_eq!(nearest_resolution(&[], 300), None);
    }
}
