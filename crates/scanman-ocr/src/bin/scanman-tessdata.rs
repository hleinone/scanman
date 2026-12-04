//! Fetches Tesseract models for building and testing Scanman.
//!
//!     scanman-tessdata bundled DIR            osd + Latin (word list dropped), to bundle
//!     scanman-tessdata download DIR fin eng   languages (model and detection data), as the application does

use std::path::PathBuf;
use std::sync::atomic::AtomicBool;

use scanman_ocr::languages::for_code;
use scanman_ocr::models::{LATIN, ModelStore, OSD, fetch_bundled};

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let usage = "usage: scanman-tessdata bundled DIR | scanman-tessdata download DIR CODE…";
    let cancel = AtomicBool::new(false);
    let result = match (args.first().map(String::as_str), args.get(1)) {
        (Some("bundled"), Some(dir)) => [OSD, LATIN].iter().try_for_each(|model| {
            let path = fetch_bundled(model, &PathBuf::from(dir), &cancel)?;
            println!("{}", path.display());
            Ok(())
        }),
        (Some("download"), Some(dir)) if args.len() > 2 => {
            let store = ModelStore::new(PathBuf::from(dir), None);
            args[2..].iter().try_for_each(|code| {
                let Some(language) = for_code(code) else {
                    eprintln!("unknown model {code}");
                    std::process::exit(2);
                };
                store.download(language, &mut |_, _| {}, &cancel)?;
                println!("{}", store.downloads_dir().join(language.file_name()).display());
                Ok(())
            })
        }
        _ => {
            eprintln!("{usage}");
            std::process::exit(2);
        }
    };
    if let Err(e) = result {
        let e: scanman_ocr::models::DownloadError = e;
        eprintln!("{e}");
        std::process::exit(1);
    }
}
