//! Phase 0 spike: scanning on macOS with ImageCaptureCore from Rust, following the flow of
//! `Sources/Scanman/ScannerService.swift`.
//!
//!     spike-scan list
//!     spike-scan scan [--dpi 300] [--gray] OUT.png
//!
//! The device browser and the delegates live on the main thread; its run loop is turned in
//! short slices and the delegates hand what happens over a channel.

#[cfg(target_os = "macos")]
mod mac;

#[cfg(target_os = "macos")]
fn main() {
    std::process::exit(mac::main());
}

#[cfg(not(target_os = "macos"))]
fn main() {
    eprintln!("spike-scan only runs on macOS");
    std::process::exit(2);
}
