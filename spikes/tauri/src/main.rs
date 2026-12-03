//! Phase 0 spike: a Tauri window with a pan/zoom scan view, CodeMirror with Voikko spelling,
//! a native menu and Fluent strings that switch language without a restart.

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Mutex;
use std::sync::mpsc;

use fluent_bundle::{FluentArgs, FluentBundle, FluentResource};
use serde::Serialize;
use tauri::http::{Response, StatusCode};
use tauri::menu::{AboutMetadata, Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::{AppHandle, Emitter, Manager, State, Wry};

const SPIKES: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/..");
const LANGUAGE_ITEM: &str = "toggle-language";

// ---------- Spelling: libvoikko lives on its own thread (its handle is not Send). ----------

type SpellRequest = (Vec<String>, mpsc::Sender<Vec<String>>);

struct Speller(Mutex<mpsc::Sender<SpellRequest>>);

fn start_speller() -> Speller {
    let (tx, rx) = mpsc::channel::<SpellRequest>();
    std::thread::spawn(move || {
        let voikko = match voikko_rs::voikko::Voikko::new("fi", None) {
            Ok(v) => v,
            Err(e) => {
                eprintln!("voikko: {e:?}");
                return;
            }
        };
        for (words, reply) in rx {
            let wrong = words
                .into_iter()
                .filter(|w| voikko.spell(w) == voikko_rs::voikko::SpellReturn::SpellFailed)
                .collect();
            let _ = reply.send(wrong);
        }
    });
    Speller(Mutex::new(tx))
}

#[tauri::command]
fn check_words(words: Vec<String>, speller: State<'_, Speller>) -> Result<Vec<String>, String> {
    let (tx, rx) = mpsc::channel();
    speller.0.lock().unwrap().send((words, tx)).map_err(|e| e.to_string())?;
    rx.recv().map_err(|e| e.to_string())
}

// ---------- Strings: Fluent, switched live. ----------

struct Strings {
    lang: Mutex<String>,
}

fn bundle(lang: &str) -> FluentBundle<FluentResource> {
    let source = match lang {
        "fi" => include_str!("../i18n/fi.ftl"),
        _ => include_str!("../i18n/en.ftl"),
    };
    let mut bundle = FluentBundle::new(vec![lang.parse().unwrap()]);
    bundle.set_use_isolating(false);
    bundle.add_resource(FluentResource::try_new(source.to_owned()).unwrap()).unwrap();
    bundle
}

fn tr(lang: &str, id: &str, args: Option<&FluentArgs>) -> String {
    let bundle = bundle(lang);
    let Some(pattern) = bundle.get_message(id).and_then(|m| m.value()) else {
        return id.to_owned();
    };
    let mut errors = vec![];
    bundle.format_pattern(pattern, args, &mut errors).into_owned()
}

#[derive(Serialize, Clone)]
struct UiStrings {
    lang: String,
    save_button: String,
}

fn ui_strings(lang: &str) -> UiStrings {
    UiStrings { lang: lang.to_owned(), save_button: tr(lang, "save-button", None) }
}

#[tauri::command]
fn strings(state: State<'_, Strings>) -> UiStrings {
    ui_strings(&state.lang.lock().unwrap())
}

#[tauri::command]
fn set_language(app: AppHandle, lang: String) -> Result<UiStrings, String> {
    apply_language(&app, &lang).map_err(|e| e.to_string())
}

fn apply_language(app: &AppHandle, lang: &str) -> tauri::Result<UiStrings> {
    *app.state::<Strings>().lang.lock().unwrap() = lang.to_owned();
    app.set_menu(build_menu(app, lang)?)?;
    let strings = ui_strings(lang);
    app.emit("language-changed", strings.clone())?;
    Ok(strings)
}

fn build_menu(app: &AppHandle, lang: &str) -> tauri::Result<Menu<Wry>> {
    let about = AboutMetadata {
        name: Some("Scanman spike".into()),
        version: Some(env!("CARGO_PKG_VERSION").into()),
        license: Some("MIT".into()),
        website: Some("https://github.com/hleinone/scanman".into()),
        website_label: Some("github.com/hleinone/scanman".into()),
        ..Default::default()
    };
    let app_menu = Submenu::with_items(
        app,
        "Scanman spike",
        true,
        &[
            &PredefinedMenuItem::about(app, None, Some(about))?,
            &PredefinedMenuItem::separator(app)?,
            &MenuItem::with_id(app, LANGUAGE_ITEM, tr(lang, "language-menu-item", None), true, None::<&str>)?,
            &PredefinedMenuItem::separator(app)?,
            &PredefinedMenuItem::quit(app, None)?,
        ],
    )?;
    let edit = Submenu::with_items(
        app,
        "Edit",
        true,
        &[
            &PredefinedMenuItem::undo(app, None)?,
            &PredefinedMenuItem::redo(app, None)?,
            &PredefinedMenuItem::separator(app)?,
            &PredefinedMenuItem::cut(app, None)?,
            &PredefinedMenuItem::copy(app, None)?,
            &PredefinedMenuItem::paste(app, None)?,
            &PredefinedMenuItem::select_all(app, None)?,
        ],
    )?;
    Menu::with_items(app, &[&app_menu, &edit])
}

// ---------- Files ----------

/// SPIKE_SELFTEST=1 makes the window type a misspelled line, save and switch to Finnish by itself.
#[tauri::command]
fn self_test() -> bool {
    std::env::var_os("SPIKE_SELFTEST").is_some()
}

#[tauri::command]
fn load_document() -> Result<String, String> {
    std::fs::read_to_string(format!("{SPIKES}/typst/fixtures/document.md")).map_err(|e| e.to_string())
}

#[tauri::command]
fn save_text(text: String, state: State<'_, Strings>) -> Result<String, String> {
    let dir = PathBuf::from(format!("{SPIKES}/tauri/out"));
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let path = dir.join("document.md");
    std::fs::write(&path, text).map_err(|e| e.to_string())?;
    let shown = path.canonicalize().unwrap_or(path).display().to_string();
    let mut args = FluentArgs::new();
    args.set("path", shown);
    Ok(tr(&state.lang.lock().unwrap(), "saved", Some(&args)))
}

/// spike://page/NAME serves a page image from the PDF spike's fixtures.
fn page_response(path: &str) -> Response<Vec<u8>> {
    let name = path.trim_start_matches('/');
    let allowed: HashMap<&str, &str> = [("scan.png", "image/png")].into();
    match allowed.get(name).and_then(|mime| {
        std::fs::read(format!("{SPIKES}/pdf/fixtures/{name}")).ok().map(|b| (mime, b))
    }) {
        Some((mime, bytes)) => Response::builder()
            .header("Content-Type", *mime)
            .header("Access-Control-Allow-Origin", "*")
            .body(bytes)
            .unwrap(),
        None => Response::builder().status(StatusCode::NOT_FOUND).body(vec![]).unwrap(),
    }
}

fn main() {
    // A dictionary bundled in the app (Contents/Resources/voikko) wins over the system one.
    // voikko-rs 1.1 can't pass a path: `voikko_rs::libvoikko::init` frees the path's CString
    // before calling voikkoInit, so libvoikko reads freed memory. Its environment variable
    // works instead; set it here, before Tauri or anything else has started a thread.
    let bundled = std::env::current_exe()
        .ok()
        .and_then(|exe| Some(exe.parent()?.parent()?.join("Resources/voikko")))
        .filter(|dir| dir.is_dir());
    if let Some(dir) = bundled {
        #[allow(unsafe_code)]
        // SAFETY: still single-threaded, nothing reads the environment concurrently.
        unsafe {
            std::env::set_var("VOIKKO_DICTIONARY_PATH", dir);
        }
    }
    tauri::Builder::default()
        .manage(Strings { lang: Mutex::new("en".into()) })
        .register_uri_scheme_protocol("spike", |_ctx, request| {
            if request.uri().host() == Some("page") {
                page_response(request.uri().path())
            } else {
                Response::builder().status(StatusCode::NOT_FOUND).body(vec![]).unwrap()
            }
        })
        .setup(|app| {
            let handle = app.handle();
            handle.manage(start_speller());
            handle.set_menu(build_menu(handle, "en")?)?;
            Ok(())
        })
        .on_menu_event(|app, event| {
            if event.id() == LANGUAGE_ITEM {
                let next = if *app.state::<Strings>().lang.lock().unwrap() == "fi" { "en" } else { "fi" };
                if let Err(e) = apply_language(app, next) {
                    eprintln!("language: {e}");
                }
            }
        })
        .invoke_handler(tauri::generate_handler![self_test, check_words, strings, set_language, load_document, save_text])
        .run(tauri::generate_context!())
        .expect("error while running the Tauri application");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn voikko_flags_only_the_misspelled_word() {
        let speller = start_speller();
        let (tx, rx) = mpsc::channel();
        let words = ["kalastusseuran", "kalastuseuran", "Hämeenlinnassa", "pöytäkirja"];
        speller.0.lock().unwrap().send((words.map(String::from).to_vec(), tx)).unwrap();
        assert_eq!(rx.recv().unwrap(), vec!["kalastuseuran".to_owned()]);
    }
}
