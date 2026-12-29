//! Scanman's window: a thin Tauri adapter. Each command forwards to `scanman_app::App`, each
//! of its events goes to the webview as `scanman`, and page images and thumbnails are served
//! through the `scanman:` URI scheme. No application logic lives here.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

use scanman_ai::{Claude, SystemKeys};
use scanman_app::views::{
    AiKeyView, DetailsSuggestion, DetailsSuggestionView, DetailsView, DocumentView, LanguageChoice, PageDetail,
    ReadingView, ScanPlace, ScannerView, SetId, SetRow, SetView, SpellingView,
};
use scanman_app::{App, AppConfig, AppResult, Event};
use scanman_core::bin::SystemTrash;
use scanman_core::document_date::Precision;
use scanman_core::geometry::{PageRect, Quad};
use scanman_core::library::LIBRARY_FOLDER;
use scanman_core::metadata::DocumentMetadata;
use scanman_core::shared;
use scanman_ocr::{ModelStore, Tesseract};
use scanman_text::{HelperSpelling, SPELL_PROGRAM};
use tauri::http::{Request, Response, StatusCode};
use tauri::{Emitter, Manager, RunEvent, State};
use uuid::Uuid;

#[cfg(windows)]
#[allow(unsafe_code)]
mod frame;
mod menus;
mod opened;
mod startup;
mod updates;

use menus::{DocumentMenu, EditMenu};
use opened::OpenedFiles;
use startup::Startup;
use updates::Updates;

/// How long the start takes (startup.rs).
static STARTUP: std::sync::OnceLock<Startup> = std::sync::OnceLock::new();

const WEBSITE: &str = "https://github.com/hleinone/scanman";
const RELEASES: &str = "https://github.com/hleinone/scanman/releases/latest";
const LICENSE: &str = "https://github.com/hleinone/scanman/blob/main/LICENSE";

// MARK: Commands. Async, so they run off the main thread, which ImageCaptureCore needs free.

#[tauri::command]
async fn sets(app: State<'_, App>) -> AppResult<Vec<SetRow>> {
    Ok(app.sets())
}

#[tauri::command]
async fn languages(app: State<'_, App>) -> AppResult<Vec<LanguageChoice>> {
    Ok(app.languages())
}

#[tauri::command]
async fn split(app: State<'_, App>) -> AppResult<f64> {
    Ok(app.split())
}

#[tauri::command]
async fn set_split(app: State<'_, App>, split: f64) -> AppResult<()> {
    app.set_split(split);
    Ok(())
}

#[tauri::command]
async fn last_language(app: State<'_, App>) -> AppResult<String> {
    Ok(app.last_language())
}

#[tauri::command]
async fn create_set(app: State<'_, App>, name: String, language: String, untitled: String) -> AppResult<SetId> {
    app.create_set(&name, &language, &untitled)
}

#[tauri::command]
async fn rename_set(app: State<'_, App>, set: String, name: String) -> AppResult<SetId> {
    app.rename_set(&set, &name)
}

#[tauri::command]
async fn delete_set(app: State<'_, App>, set: String) -> AppResult<()> {
    app.delete_set(&set)
}

#[tauri::command]
async fn set_language(app: State<'_, App>, set: String, language: String) -> AppResult<()> {
    app.set_language(&set, &language)
}

#[tauri::command]
async fn open_set(app: State<'_, App>, set: String) -> AppResult<SetView> {
    app.open_set(&set)
}

#[tauri::command]
async fn set_view(app: State<'_, App>, set: String) -> AppResult<SetView> {
    app.set_view(&set)
}

#[tauri::command]
async fn page(app: State<'_, App>, set: String, page: Uuid) -> AppResult<PageDetail> {
    app.page(&set, page)
}

#[tauri::command]
async fn read_page(app: State<'_, App>, set: String, page: Uuid) -> AppResult<()> {
    app.read_page(&set, page)
}

#[tauri::command]
async fn edit_page_text(app: State<'_, App>, set: String, page: Uuid, text: String) -> AppResult<()> {
    app.edit_page_text(&set, page, text)
}

#[tauri::command]
async fn flush_drafts(app: State<'_, App>) -> AppResult<()> {
    app.flush_drafts();
    Ok(())
}

#[tauri::command]
async fn set_issue_dismissed(
    app: State<'_, App>,
    set: String,
    page: Uuid,
    issue: usize,
    dismissed: bool,
) -> AppResult<()> {
    app.set_issue_dismissed(&set, page, issue, dismissed)
}

#[tauri::command]
async fn set_page_rect(app: State<'_, App>, set: String, page: Uuid, rect: PageRect) -> AppResult<()> {
    app.set_page_rect(&set, page, rect)
}

#[tauri::command]
async fn set_page_rects(
    app: State<'_, App>,
    set: String,
    pages: Vec<Uuid>,
    rect: PageRect,
    like: Uuid,
) -> AppResult<()> {
    app.set_page_rects(&set, &pages, rect, like)
}

#[tauri::command]
async fn reset_page_rects(app: State<'_, App>, set: String, pages: Vec<Uuid>) -> AppResult<()> {
    app.reset_page_rects(&set, &pages)
}

#[tauri::command]
async fn reset_page_rect(app: State<'_, App>, set: String, page: Uuid) -> AppResult<()> {
    app.reset_page_rect(&set, page)
}

/// Turns the pages a quarter turn each, on a blocking thread (each image is turned on disk).
#[tauri::command]
async fn rotate_pages(app: State<'_, App>, set: String, pages: Vec<Uuid>, clockwise: bool) -> AppResult<()> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || app.rotate_pages(&set, &pages, clockwise))
        .await
        .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::ImageFailed, e)))
}

#[tauri::command]
async fn remove_pages(app: State<'_, App>, set: String, pages: Vec<Uuid>) -> AppResult<()> {
    app.remove_pages(&set, &pages)
}

#[tauri::command]
async fn move_pages(app: State<'_, App>, set: String, from: Vec<usize>, to: usize) -> AppResult<()> {
    app.move_pages(&set, &from, to)
}

#[tauri::command]
async fn reading(app: State<'_, App>) -> AppResult<ReadingView> {
    Ok(app.reading())
}

#[tauri::command]
async fn download_model(app: State<'_, App>, model: String) -> AppResult<()> {
    app.download_model(&model)
}

#[tauri::command]
async fn cancel_download(app: State<'_, App>, model: String) -> AppResult<()> {
    app.cancel_download(&model);
    Ok(())
}

#[tauri::command]
async fn remove_model(app: State<'_, App>, model: String) -> AppResult<()> {
    app.remove_model(&model)
}

#[tauri::command]
async fn scanner(app: State<'_, App>) -> AppResult<ScannerView> {
    Ok(app.scanner())
}

#[tauri::command]
async fn set_scan_settings(app: State<'_, App>, dpi: u32, color: bool, scanner: Option<String>) -> AppResult<()> {
    app.set_scan_settings(dpi, color, scanner);
    Ok(())
}

#[tauri::command]
async fn scan(app: State<'_, App>, set: String, replace: Option<Uuid>) -> AppResult<()> {
    app.scan(&set, replace)
}

#[tauri::command]
async fn cancel_scan(app: State<'_, App>) -> AppResult<()> {
    app.cancel_scan();
    Ok(())
}

#[tauri::command]
async fn ai_key(app: State<'_, App>) -> AppResult<AiKeyView> {
    Ok(app.ai_key())
}

#[tauri::command]
async fn save_ai_key(app: State<'_, App>, key: String) -> AppResult<()> {
    app.save_ai_key(&key)
}

#[tauri::command]
async fn remove_ai_key(app: State<'_, App>) -> AppResult<()> {
    app.remove_ai_key()
}

// MARK: Export

#[tauri::command]
async fn export_info(app: State<'_, App>, set: String) -> AppResult<scanman_app::ExportInfo> {
    app.export_info(&set)
}

#[tauri::command]
async fn export_folders(
    app: State<'_, App>,
    sets: Vec<String>,
    destination: PathBuf,
    untitled: String,
) -> AppResult<Vec<scanman_app::ExportFolder>> {
    app.export_folders(&sets, &destination, &untitled)
}

/// One document of an export, with its own words (its date and source).
#[derive(serde::Deserialize)]
struct ExportJob {
    set: String,
    words: scanman_export::Words,
}

/// Writes the export of one or more documents on a blocking thread (PDFs take a while), then
/// shows its folder, or the destination holding the folders of several.
#[tauri::command]
async fn export(
    app: State<'_, App>,
    sets: Vec<ExportJob>,
    formats: Vec<scanman_export::Format>,
    destination: PathBuf,
) -> AppResult<Vec<String>> {
    let app = app.inner().clone();
    let jobs: Vec<_> = sets.into_iter().map(|j| (j.set, j.words)).collect();
    let shown = destination.clone();
    let folders = tauri::async_runtime::spawn_blocking(move || app.export_sets(&jobs, &formats, &destination))
        .await
        .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::ExportFailed, e)))?;
    match folders.as_slice() {
        [one] => reveal(one),
        _ => open_folder(&shown),
    }
    Ok(folders.iter().map(|f| f.to_string_lossy().into_owned()).collect())
}

/// The folder picker, starting in `start`; None when cancelled.
#[tauri::command]
async fn choose_folder(window: tauri::WebviewWindow, start: PathBuf, prompt: String) -> Option<String> {
    let mut dialog = rfd::AsyncFileDialog::new().set_directory(&start).set_can_create_directories(true);
    if !prompt.is_empty() {
        dialog = dialog.set_title(&prompt);
    }
    dialog.set_parent(&window).pick_folder().await.map(|f| f.path().to_string_lossy().into_owned())
}

/// The picker of files to import (PNG, JPEG, TIFF, HEIC, PDF), in the folder last used; empty
/// when cancelled.
#[tauri::command]
async fn choose_import_files(window: tauri::WebviewWindow, prompt: String, kind: String) -> Vec<String> {
    let mut dialog =
        rfd::AsyncFileDialog::new().add_filter(kind, &["png", "jpg", "jpeg", "tif", "tiff", "heic", "heif", "pdf"]);
    if !prompt.is_empty() {
        dialog = dialog.set_title(&prompt);
    }
    let files = dialog.set_parent(&window).pick_files().await.unwrap_or_default();
    files.iter().map(|f| f.path().to_string_lossy().into_owned()).collect()
}

/// Adds image files and PDFs' pages as pages of `set` at index `at` (the end when none).
#[tauri::command]
async fn import_files(
    app: State<'_, App>,
    set: String,
    paths: Vec<PathBuf>,
    at: Option<usize>,
) -> AppResult<Vec<Uuid>> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || app.import_files(&set, &paths, at))
        .await
        .map_err(|e| scanman_app::AppError::new(scanman_app::ErrorCode::Library, e))?
}

// MARK: Sharing

/// Where to write the file that shares set `set`: the save panel, with the document's name;
/// None when cancelled.
#[tauri::command]
async fn choose_share_file(
    window: tauri::WebviewWindow,
    app: State<'_, App>,
    set: String,
    prompt: String,
    kind: String,
) -> AppResult<Option<String>> {
    let name = scanman_core::set::folder_name(&app.set_view(&set)?.name);
    let dialog = rfd::AsyncFileDialog::new()
        .add_filter(kind, &[shared::EXTENSION])
        .set_file_name(format!("{name}.{}", shared::EXTENSION))
        .set_can_create_directories(true)
        .set_title(&prompt)
        .set_parent(&window);
    Ok(dialog.save_file().await.map(|f| f.path().to_string_lossy().into_owned()))
}

/// Writes set `set` as the file `path`, on a blocking thread, and shows it.
#[tauri::command]
async fn share_set(app: State<'_, App>, set: String, path: PathBuf) -> AppResult<()> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        app.share_set(&set, &path)?;
        reveal(&path);
        Ok(())
    })
    .await
    .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::ShareFailed, e)))
}

/// The picker of a shared document to import; None when cancelled.
#[tauri::command]
async fn choose_shared_file(window: tauri::WebviewWindow, prompt: String, kind: String) -> Option<String> {
    let dialog = rfd::AsyncFileDialog::new().add_filter(kind, &[shared::EXTENSION]).set_title(&prompt);
    dialog.set_parent(&window).pick_file().await.map(|f| f.path().to_string_lossy().into_owned())
}

/// Takes a shared document into the library, on a blocking thread.
#[tauri::command]
async fn import_shared(
    app: State<'_, App>,
    path: PathBuf,
    if_there: Option<scanman_app::IfThere>,
    untitled: String,
) -> AppResult<scanman_app::ImportedShared> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || app.import_shared(&path, if_there, &untitled))
        .await
        .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::Library, e)))
}

/// The shared documents opened from the file manager since last asked.
#[tauri::command]
fn opened_files(files: State<'_, OpenedFiles>) -> Vec<PathBuf> {
    files.take()
}

/// Shows `path` selected in the file manager.
fn reveal(path: &std::path::Path) {
    let shown = if cfg!(target_os = "macos") {
        std::process::Command::new("open").arg("-R").arg(path).status()
    } else if cfg!(windows) {
        std::process::Command::new("explorer").arg(format!("/select,{}", path.display())).status()
    } else {
        std::process::Command::new("xdg-open").arg(path.parent().unwrap_or(path)).status()
    };
    if let Err(e) = shown {
        eprintln!("couldn't show {}: {e}", path.display());
    }
}

/// Opens a folder in the file manager.
fn open_folder(path: &std::path::Path) {
    let opener = if cfg!(target_os = "macos") {
        "open"
    } else if cfg!(windows) {
        "explorer"
    } else {
        "xdg-open"
    };
    if let Err(e) = std::process::Command::new(opener).arg(path).status() {
        eprintln!("couldn't open {}: {e}", path.display());
    }
}

/// Opens one of the Claude Console's pages or the application's website in the browser
/// (only these).
#[tauri::command]
async fn open_link(link: String) -> AppResult<()> {
    let url = match link.as_str() {
        "console" => "https://platform.claude.com/",
        "billing" => "https://platform.claude.com/settings/billing",
        "keys" => "https://platform.claude.com/settings/keys",
        "website" => WEBSITE,
        "releases" => RELEASES,
        "license" => LICENSE,
        _ => return Ok(()),
    };
    let opened = if cfg!(target_os = "macos") {
        std::process::Command::new("open").arg(url).status()
    } else if cfg!(windows) {
        std::process::Command::new("cmd").args(["/C", "start", "", url]).status()
    } else {
        std::process::Command::new("xdg-open").arg(url).status()
    };
    opened.map(drop).map_err(|e| scanman_app::AppError::new(scanman_app::ErrorCode::Library, e))
}

/// Opens the third-party notices (the bundle's THIRD-PARTY-NOTICES.txt, or when run from the
/// source tree, where `scripts/notices.mjs` writes it) in the default text editor.
#[tauri::command]
async fn open_notices(app: tauri::AppHandle) -> AppResult<()> {
    const NAME: &str = "THIRD-PARTY-NOTICES.txt";
    let bundled = app.path().resource_dir().ok().map(|r| r.join(NAME));
    let source = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../target/notices").join(NAME);
    let Some(file) = bundled.into_iter().chain([source]).find(|f| f.is_file()) else {
        return Err(scanman_app::AppError::new(scanman_app::ErrorCode::Library, format!("{NAME} is missing")));
    };
    let opened = if cfg!(target_os = "macos") {
        std::process::Command::new("open").arg("-t").arg(&file).status()
    } else if cfg!(windows) {
        std::process::Command::new("notepad").arg(&file).status()
    } else {
        std::process::Command::new("xdg-open").arg(&file).status()
    };
    opened.map(drop).map_err(|e| scanman_app::AppError::new(scanman_app::ErrorCode::Library, e))
}

/// Waits for the API on a blocking thread.
#[tauri::command]
async fn test_ai_key(app: State<'_, App>, draft: Option<String>) -> AppResult<()> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || app.test_ai_key(draft.as_deref()))
        .await
        .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::AiConnection, e)))
}

#[tauri::command]
async fn stop_ai_run(app: State<'_, App>, set: String) -> AppResult<()> {
    app.stop_ai_run(&set);
    Ok(())
}

#[tauri::command]
async fn close_ai_run(app: State<'_, App>, set: String) -> AppResult<()> {
    app.close_ai_run(&set);
    Ok(())
}

/// Reading the key may wait for the system's permission: on a blocking thread.
#[tauri::command]
async fn improve_with_ai(app: State<'_, App>, set: String, pages: Vec<Uuid>) -> AppResult<()> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || app.improve_with_ai(&set, &pages))
        .await
        .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::AiConnection, e)))
}

/// The first time for a page, its image is loaded: on a blocking thread.
#[tauri::command]
async fn locate_gap(
    app: State<'_, App>,
    set: String,
    page: Uuid,
    text: String,
    line: usize,
    column: usize,
) -> AppResult<scanman_app::views::GapLocation> {
    let app = app.inner().clone();
    tauri::async_runtime::spawn_blocking(move || app.locate_gap(&set, page, &text, line, column))
        .await
        .unwrap_or_else(|e| Err(scanman_app::AppError::new(scanman_app::ErrorCode::ImageFailed, e)))
}

#[tauri::command]
async fn cancel_ai(app: State<'_, App>, set: String, page: Uuid) -> AppResult<()> {
    app.cancel_ai(&set, page);
    Ok(())
}

// MARK: Document

#[tauri::command]
async fn document(app: State<'_, App>, set: String) -> AppResult<DocumentView> {
    app.document(&set)
}

#[tauri::command]
async fn set_page_break(app: State<'_, App>, set: String, page: Uuid, continues: bool) -> AppResult<()> {
    app.set_page_break(&set, page, continues)
}

#[tauri::command]
async fn details(app: State<'_, App>, set: String) -> AppResult<DetailsView> {
    app.details_view(&set)
}

#[tauri::command]
async fn set_details(app: State<'_, App>, set: String, details: DocumentMetadata) -> AppResult<()> {
    app.set_details(&set, details)
}

#[tauri::command]
async fn suggest_details(app: State<'_, App>, set: String) -> AppResult<DetailsSuggestion> {
    app.suggest_details(&set)
}

#[tauri::command]
async fn cancel_suggest_details(app: State<'_, App>) -> AppResult<()> {
    app.cancel_suggest_details();
    Ok(())
}

#[tauri::command]
async fn accept_details_suggestion(
    app: State<'_, App>,
    set: String,
    suggestion: DetailsSuggestionView,
) -> AppResult<DocumentMetadata> {
    app.accept_details_suggestion(&set, suggestion)
}

// MARK: Spelling

#[tauri::command]
async fn check_spelling(
    app: State<'_, App>,
    set: String,
    page: Option<Uuid>,
    words: Vec<String>,
) -> AppResult<SpellingView> {
    app.check_spelling(&set, page, words)
}

#[tauri::command]
async fn spelling_suggestions(
    app: State<'_, App>,
    set: String,
    page: Option<Uuid>,
    word: String,
) -> AppResult<Vec<String>> {
    app.spelling_suggestions(&set, page, &word)
}

#[tauri::command]
async fn learn_word(app: State<'_, App>, set: String, page: Option<Uuid>, word: String) -> AppResult<()> {
    app.learn_word(&set, page, &word)
}

#[tauri::command]
async fn ignore_word(app: State<'_, App>, set: String, word: String) -> AppResult<()> {
    app.ignore_word(&set, &word)
}

#[tauri::command]
fn date_from_typed(typed: String) -> Option<String> {
    App::date_from_typed(&typed)
}

#[tauri::command]
fn date_with_precision(stored: String, precision: Precision) -> String {
    App::date_with_precision(&stored, precision)
}

#[tauri::command]
async fn add_figure(
    app: State<'_, App>,
    set: String,
    page: Uuid,
    quad: Quad,
    tag: Option<String>,
    caption: String,
) -> AppResult<String> {
    app.add_figure(&set, page, quad, tag, &caption)
}

#[tauri::command]
async fn update_figure(app: State<'_, App>, set: String, page: Uuid, id: String, quad: Quad) -> AppResult<()> {
    app.update_figure(&set, page, &id, quad)
}

#[tauri::command]
async fn remove_figure(app: State<'_, App>, set: String, page: Uuid, id: String) -> AppResult<()> {
    app.remove_figure(&set, page, &id)
}

#[tauri::command]
async fn fit_figure(app: State<'_, App>, set: String, page: Uuid, id: String) -> AppResult<bool> {
    app.fit_figure(&set, page, &id)
}

#[tauri::command]
async fn fill_page_gaps(app: State<'_, App>, set: String, page: Uuid, text: String) -> AppResult<()> {
    app.fill_page_gaps(&set, page, &text)
}

#[tauri::command]
async fn preview(app: State<'_, App>, set: String) -> AppResult<String> {
    app.preview(&set)
}

#[tauri::command]
async fn scan_places(app: State<'_, App>, set: String, text: String) -> AppResult<Vec<ScanPlace>> {
    app.scan_places(&set, &text)
}

#[tauri::command]
async fn undo(app: State<'_, App>, set: String) -> AppResult<()> {
    app.undo(&set)
}

#[tauri::command]
async fn redo(app: State<'_, App>, set: String) -> AppResult<()> {
    app.redo(&set)
}

/// Edit > Undo's and Redo's names: what they'd do where the focus is.
#[tauri::command]
fn name_undo(menu: State<'_, EditMenu>, undo: String, redo: String) {
    menu.name(&undo, &redo);
}

/// Whether a document is open, for File's items that act on it.
#[tauri::command]
fn document_open(menu: State<'_, DocumentMenu>, open: bool) {
    menu.set_open(open);
}

/// The window shows the library: the start is over (startup.rs).
#[tauri::command]
fn started() {
    if let Some(startup) = STARTUP.get() {
        startup.finish();
    }
}

/// View > Full Screen on Windows and Linux, and F11 there.
#[tauri::command]
fn toggle_full_screen(window: tauri::WebviewWindow) {
    _ = window.set_fullscreen(!window.is_fullscreen().unwrap_or(false));
}

/// The menu bar built again in the UI's words (by item id).
#[tauri::command]
fn set_menus(handle: tauri::AppHandle, words: HashMap<String, String>) -> AppResult<()> {
    let menu =
        menus::build(&handle, &words).map_err(|e| scanman_app::AppError::new(scanman_app::ErrorCode::Library, e))?;
    _ = handle.set_menu(menu);
    Ok(())
}

#[tauri::command]
async fn ui_language(app: State<'_, App>) -> AppResult<Option<String>> {
    Ok(app.ui_language())
}

#[tauri::command]
async fn set_ui_language(app: State<'_, App>, language: Option<String>) -> AppResult<()> {
    app.set_ui_language(language);
    Ok(())
}

#[tauri::command]
async fn appearance(app: State<'_, App>) -> AppResult<scanman_app::Appearance> {
    Ok(app.appearance())
}

/// Saves the look and gives the window's frame and the system's menus and tooltips the same
/// (none: as the system is).
#[tauri::command]
async fn set_appearance(
    app: State<'_, App>,
    window: tauri::WebviewWindow,
    appearance: scanman_app::Appearance,
) -> AppResult<()> {
    app.set_appearance(appearance);
    show_look(&window, appearance);
    Ok(())
}

/// Gives the window's frame and the system's menus and tooltips `appearance`.
fn show_look(window: &tauri::WebviewWindow, appearance: scanman_app::Appearance) {
    _ = window.set_theme(theme(appearance));
    #[cfg(windows)]
    {
        let dark = match appearance {
            scanman_app::Appearance::Dark => true,
            scanman_app::Appearance::Light => false,
            scanman_app::Appearance::System => matches!(window.theme(), Ok(tauri::Theme::Dark)),
        };
        frame::match_menu_bar(window, dark);
    }
}

/// The window's theme for a look; none follows the system.
fn theme(appearance: scanman_app::Appearance) -> Option<tauri::Theme> {
    match appearance {
        scanman_app::Appearance::System => None,
        scanman_app::Appearance::Light => Some(tauri::Theme::Light),
        scanman_app::Appearance::Dark => Some(tauri::Theme::Dark),
    }
}

// MARK: Images: scanman://localhost/page/<set>/<page>?v=…, /thumb/<set>/<page>?size=…&v=…
// and /figure/<set>/<page>/<id>?size=…&v=…

fn percent_decode(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && let Some(b) = s.get(i + 1..i + 3).and_then(|h| u8::from_str_radix(h, 16).ok())
        {
            out.push(b);
            i += 3;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn image_response(app: &App, request: &Request<Vec<u8>>) -> Response<Vec<u8>> {
    let not_found = || Response::builder().status(StatusCode::NOT_FOUND).body(Vec::new()).unwrap();
    let parts: Vec<&str> = request.uri().path().trim_start_matches('/').split('/').collect();
    let (kind, set, page, figure) = match parts[..] {
        [kind, set, page] => (kind, set, page, None),
        ["figure", set, page, id] => ("figure", set, page, Some(percent_decode(id))),
        _ => return not_found(),
    };
    let (set, Ok(page)) = (percent_decode(set), Uuid::parse_str(page)) else { return not_found() };
    let query = request.uri().query().unwrap_or("");
    let size = query
        .split('&')
        .find_map(|kv| kv.strip_prefix("size="))
        .and_then(|v| v.parse::<u32>().ok())
        .unwrap_or(240)
        .clamp(16, 4000);
    let (bytes, mime) = match kind {
        "figure" => match app.figure_image(&set, page, figure.as_deref().unwrap_or_default(), size) {
            Ok(jpeg) => (jpeg.as_ref().clone(), "image/jpeg"),
            Err(_) => return not_found(),
        },
        "thumb" => match app.thumbnail(&set, page, size) {
            Ok(jpeg) => (jpeg.as_ref().clone(), "image/jpeg"),
            Err(_) => return not_found(),
        },
        "page" => {
            let Ok(path) = app.page_image(&set, page) else { return not_found() };
            let mime = match path.extension().and_then(|e| e.to_str()).map(str::to_lowercase).as_deref() {
                Some("jpg" | "jpeg") => "image/jpeg",
                Some("tif" | "tiff") => "image/tiff",
                _ => "image/png",
            };
            match std::fs::read(&path) {
                Ok(bytes) => (bytes, mime),
                Err(_) => return not_found(),
            }
        }
        _ => return not_found(),
    };
    Response::builder()
        .header("Content-Type", mime)
        // The address carries the image version, so a cached copy is never stale.
        .header("Cache-Control", "max-age=31536000, immutable")
        .header("Access-Control-Allow-Origin", "*")
        .body(bytes)
        .unwrap()
}

// MARK: Start

/// The bundled detection models: in the application's resources, or when run from the
/// source tree, where `scanman-tessdata bundled` puts them.
fn bundled_tessdata(app: &tauri::AppHandle) -> Option<PathBuf> {
    let bundled = app.path().resource_dir().ok().map(|r| r.join("tessdata"));
    let source = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../target/tessdata/bundled");
    bundled.into_iter().chain([source]).find(|d| d.join("osd.traineddata").is_file())
}

fn start(app: &tauri::AppHandle) -> Result<App, Box<dyn std::error::Error>> {
    let data = app.path().app_data_dir()?;
    let config = app.path().app_config_dir()?;
    let library = std::env::var_os("SCANMAN_LIBRARY")
        .map(PathBuf::from)
        .unwrap_or_else(|| app.path().document_dir().unwrap_or_else(|_| PathBuf::from(".")).join(LIBRARY_FOLDER));
    let store = ModelStore::new(data.join("tessdata"), bundled_tessdata(app));
    // The spelling helper and the dictionaries are parts of the language packs.
    let spelling_dir = store.spelling_dir();
    let spelling = HelperSpelling::new(spelling_dir.join(SPELL_PROGRAM), spelling_dir);
    let handle = app.clone();
    let sink = Arc::new(move |event: Event| {
        _ = handle.emit("scanman", event);
    });
    let started = App::start(
        AppConfig {
            library,
            settings: config.join("settings.json"),
            bin: Arc::new(SystemTrash),
            scanner: scanman_scan::system_backend(),
            ocr: Arc::new(Tesseract::new(store.clone())),
            models: Arc::new(store),
            readers: 2,
            look_for_scanners: Duration::from_secs(8),
            claude: Arc::new(Claude::default()),
            keys: Arc::new(SystemKeys),
            spelling: Arc::new(spelling),
            words: config.join("learned-words"),
        },
        sink,
    )?;
    Ok(started)
}

fn main() {
    STARTUP.get_or_init(Startup::begin).mark("main");
    let app = tauri::Builder::default()
        // Opening the application again brings its window forward instead of a second copy.
        .plugin(tauri_plugin_single_instance::init(|app, args, cwd| {
            if let Some(window) = app.get_webview_window("main") {
                _ = window.unminimize();
                _ = window.show();
                _ = window.set_focus();
            }
            opened::opened(app, opened::in_arguments(args.into_iter().map(PathBuf::from), cwd.as_ref()));
        }))
        // New versions (updates.rs), by its Rust side only: the page has no permission for its own.
        .plugin(tauri_plugin_updater::Builder::new().build())
        .manage(Updates::default())
        .manage(EditMenu::default())
        .manage(DocumentMenu::default())
        .manage(OpenedFiles::default())
        .menu(|app| menus::build(app, &HashMap::new()))
        .on_menu_event(|app, event| match event.id().as_ref() {
            "website" => _ = tauri::async_runtime::spawn(open_link("website".into())),
            id if menus::UI_ITEMS.contains(&id) => _ = app.emit("scanman-menu", id),
            _ => {}
        })
        // The system's look changed: on Windows the title bar follows when the look is the
        // system's.
        .on_window_event(|window, event| {
            #[cfg(windows)]
            if let tauri::WindowEvent::ThemeChanged(theme) = event
                && let Some(window) = window.app_handle().get_webview_window(window.label())
                && window
                    .app_handle()
                    .try_state::<App>()
                    .is_some_and(|app| app.appearance() == scanman_app::Appearance::System)
            {
                frame::match_menu_bar(&window, matches!(theme, tauri::Theme::Dark));
            }
            #[cfg(not(windows))]
            let _ = (window, event);
        })
        .register_asynchronous_uri_scheme_protocol("scanman", |ctx, request, responder| {
            let app = ctx.app_handle().state::<App>().inner().clone();
            std::thread::spawn(move || responder.respond(image_response(&app, &request)));
        })
        .on_page_load(|_, payload| {
            if let (tauri::webview::PageLoadEvent::Finished, Some(startup)) = (payload.event(), STARTUP.get()) {
                startup.mark("page loaded");
            }
        })
        .setup(|app| {
            if let Some(startup) = STARTUP.get() {
                startup.mark("window set up");
                if let Ok(folder) = app.path().app_log_dir() {
                    startup.log_to(folder);
                }
            }
            let started = start(app.handle())?;
            if let Some(startup) = STARTUP.get() {
                startup.mark("library opened");
            }
            // The window's frame in the chosen look from the start.
            if let Some(window) = app.get_webview_window("main") {
                show_look(&window, started.appearance());
            }
            app.manage(started);
            let cwd = std::env::current_dir().unwrap_or_default();
            opened::opened(app.handle(), opened::in_arguments(std::env::args_os().map(PathBuf::from), &cwd));
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            sets,
            languages,
            last_language,
            create_set,
            rename_set,
            delete_set,
            set_language,
            open_set,
            set_view,
            page,
            read_page,
            edit_page_text,
            flush_drafts,
            set_issue_dismissed,
            rotate_pages,
            set_page_rect,
            set_page_rects,
            reset_page_rects,
            reset_page_rect,
            remove_pages,
            move_pages,
            reading,
            download_model,
            remove_model,
            cancel_download,
            scanner,
            set_scan_settings,
            scan,
            cancel_scan,
            ai_key,
            save_ai_key,
            remove_ai_key,
            test_ai_key,
            improve_with_ai,
            stop_ai_run,
            close_ai_run,
            split,
            set_split,
            cancel_ai,
            locate_gap,
            document,
            set_page_break,
            undo,
            redo,
            name_undo,
            set_menus,
            document_open,
            started,
            toggle_full_screen,
            ui_language,
            set_ui_language,
            appearance,
            set_appearance,
            preview,
            scan_places,
            details,
            set_details,
            suggest_details,
            cancel_suggest_details,
            accept_details_suggestion,
            date_from_typed,
            date_with_precision,
            check_spelling,
            spelling_suggestions,
            learn_word,
            ignore_word,
            add_figure,
            update_figure,
            remove_figure,
            fit_figure,
            fill_page_gaps,
            open_link,
            open_notices,
            export_info,
            export_folders,
            export,
            choose_folder,
            choose_import_files,
            import_files,
            choose_share_file,
            share_set,
            choose_shared_file,
            import_shared,
            opened_files,
            updates::check_update,
            updates::check_update_daily,
            updates::install_update,
            updates::cancel_update,
            updates::check_updates,
            updates::set_check_updates,
        ])
        .build(tauri::generate_context!())
        .expect("error while building the Tauri application");
    app.run(|handle, event| match event {
        RunEvent::Exit => {
            if let Some(app) = handle.try_state::<App>() {
                app.stop();
            }
        }
        #[cfg(target_os = "macos")]
        RunEvent::Opened { urls } => opened::opened(handle, urls.iter().filter_map(|u| u.to_file_path().ok())),
        _ => {}
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn files_in_the_arguments_are_found_from_where_it_was_started() {
        let cwd = std::env::temp_dir();
        let whole = cwd.join("a.scanman");
        let found = opened::in_arguments(["scanman".into(), "b.scanman".into(), whole.clone()], &cwd);
        assert_eq!(found, [cwd.join("b.scanman"), whole]);
    }

    #[test]
    fn set_names_in_addresses_are_decoded() {
        assert_eq!(percent_decode("Kirjeet%201950"), "Kirjeet 1950");
        assert_eq!(percent_decode("P%C3%B6yt%C3%A4kirjat"), "Pöytäkirjat");
        assert_eq!(percent_decode("100%"), "100%");
    }
}
