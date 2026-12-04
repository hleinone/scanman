//! The scanner CLI kept for hardware tests.
//!
//!     scanman-scan list [--open]     --open also opens each to show what it can do
//!     scanman-scan scan [--dpi 300] [--gray] OUT.png
//!
//! With `SCANMAN_FAKE_SCANNER=1` it uses the fake scanner.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use scanman_scan::{CancelToken, ColorMode, ScanOptions, ScannerBackend, system_backend};

const USAGE: &str = "usage: scanman-scan list [--open] | scanman-scan scan [--dpi N] [--gray] OUT.png";

/// Waits up to `timeout` for the first scanner (or, with `all`, lists what's found by then).
fn find(backend: &dyn ScannerBackend, timeout: Duration, all: bool) -> Vec<scanman_scan::DeviceInfo> {
    let deadline = std::time::Instant::now() + timeout;
    loop {
        let found = backend.devices();
        if (!all && !found.is_empty()) || std::time::Instant::now() > deadline {
            return found;
        }
        std::thread::sleep(Duration::from_millis(200));
    }
}

fn list(backend: &dyn ScannerBackend, open: bool) -> i32 {
    let found = find(backend, Duration::from_secs(5), true);
    if found.is_empty() {
        println!("no scanners found");
    }
    for device in found {
        println!("{} ({:?}, id {})", device.name, device.transport, device.id.0);
        if !open {
            continue;
        }
        match backend.open(&device.id).and_then(|s| s.capabilities()) {
            Ok(c) => println!("  resolutions {:?}, bed {:.0} × {:.0} mm", c.resolutions, c.bed_mm.0, c.bed_mm.1),
            Err(e) => println!("  {e}"),
        }
    }
    0
}

fn scan(backend: &dyn ScannerBackend, options: ScanOptions, out: &str) -> i32 {
    let Some(device) = find(backend, Duration::from_secs(10), false).into_iter().next() else {
        eprintln!("no scanner found in 10 s");
        return 1;
    };
    eprintln!("using {}", device.name);
    let mut last = -1;
    let result = backend.open(&device.id).and_then(|mut session| {
        session.scan(
            &options,
            &mut |p| {
                let percent = (p * 100.0) as i32;
                if percent / 10 != last / 10 {
                    eprintln!("{percent} %");
                    last = percent;
                }
            },
            &CancelToken::new(),
        )
    });
    match result {
        Ok(scanned) => {
            match std::fs::rename(&scanned.path, out).or_else(|_| std::fs::copy(&scanned.path, out).map(drop)) {
                Ok(()) => {
                    println!("{out} ({} dpi)", scanned.dpi);
                    0
                }
                Err(e) => {
                    eprintln!("{e}");
                    1
                }
            }
        }
        Err(e) => {
            eprintln!("{e}");
            1
        }
    }
}

fn run(args: Vec<String>, backend: Arc<dyn ScannerBackend>) -> i32 {
    match args.first().map(String::as_str) {
        Some("list") => list(backend.as_ref(), args.iter().any(|a| a == "--open")),
        Some("scan") => {
            let mut options = ScanOptions::default();
            let mut out = None;
            let mut rest = args[1..].iter();
            while let Some(a) = rest.next() {
                match a.as_str() {
                    "--dpi" => match rest.next().and_then(|v| v.parse().ok()) {
                        Some(v) => options.dpi = v,
                        None => return 2,
                    },
                    "--gray" | "--grey" => options.color = ColorMode::Gray,
                    "--color" | "--colour" => options.color = ColorMode::Color,
                    path => out = Some(path.to_owned()),
                }
            }
            match out {
                Some(out) => scan(backend.as_ref(), options, &out),
                None => 2,
            }
        }
        _ => 2,
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let backend = system_backend();
    // The work runs on its own thread; the main thread turns the run loop ImageCaptureCore
    // needs.
    let done = Arc::new(AtomicBool::new(false));
    let code = Arc::new(std::sync::Mutex::new(0));
    let worker = {
        let (done, code) = (done.clone(), code.clone());
        std::thread::spawn(move || {
            *code.lock().unwrap() = run(args, backend);
            done.store(true, Ordering::SeqCst);
        })
    };
    #[cfg(target_os = "macos")]
    scanman_scan::ica::turn_main_loop_until(|| done.load(Ordering::SeqCst));
    worker.join().unwrap();
    let code = *code.lock().unwrap();
    if code == 2 {
        eprintln!("{USAGE}");
    }
    std::process::exit(code);
}
