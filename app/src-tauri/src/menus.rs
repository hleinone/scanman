//! The menu bar, in the UI's language. The UI sends its words (`set_menus`) at start and
//! whenever its language changes, and the whole menu bar is built again from them; until then
//! it's in English. `{app}` in a word is the application's name.

use std::collections::HashMap;
use std::sync::Mutex;

use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::{AppHandle, Manager, Wry};

/// Edit > Undo and Redo, named by the UI ("Undo Change Image Area"). The names are kept, so a
/// menu bar built after they came has them too.
#[derive(Default)]
pub struct EditMenu(Mutex<EditItems>);

#[derive(Default)]
struct EditItems {
    items: Option<(MenuItem<Wry>, MenuItem<Wry>)>,
    names: Option<(String, String)>,
}

impl EditMenu {
    pub fn name(&self, undo: &str, redo: &str) {
        let mut edit = self.0.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((u, r)) = &edit.items {
            _ = u.set_text(undo);
            _ = r.set_text(redo);
        }
        edit.names = Some((undo.to_owned(), redo.to_owned()));
    }
}

/// Each item's id and its English words.
const ENGLISH: &[(&str, &str)] = &[
    ("about", "About {app}"),
    ("settings", "Settings…"),
    ("services", "Services"),
    ("hide", "Hide {app}"),
    ("hide-others", "Hide Others"),
    ("show-all", "Show All"),
    ("quit", "Quit {app}"),
    ("file", "File"),
    ("new-set", "New Document…"),
    ("scan-page", "Scan Page"),
    ("import-images", "Import Images…"),
    ("export", "Export…"),
    ("close-window", "Close Window"),
    ("edit", "Edit"),
    ("undo", "Undo"),
    ("redo", "Redo"),
    ("cut", "Cut"),
    ("copy", "Copy"),
    ("paste", "Paste"),
    ("select-all", "Select All"),
    ("find", "Find…"),
    ("spelling", "Spelling"),
    ("next-unknown-word", "Next Unknown Word"),
    ("join-pages", "Join Paragraphs Across Pages"),
    ("keep-page-breaks", "Keep Page Breaks"),
    ("view", "View"),
    ("fullscreen", "Enter Full Screen"),
    ("window", "Window"),
    ("minimize", "Minimize"),
    ("zoom", "Zoom"),
    ("bring-all-to-front", "Bring All to Front"),
    ("help", "Help"),
    ("website", "{app} Website"),
];

/// The ids of the items that go to the UI (as `scanman-menu` events) when chosen.
pub const UI_ITEMS: &[&str] = &[
    "about",
    "settings",
    "new-set",
    "scan-page",
    "import-images",
    "export",
    "undo",
    "redo",
    "find",
    "next-unknown-word",
    "join-pages",
    "keep-page-breaks",
    "website",
];

/// The menu bar in `words` (by id; any missing in English).
pub fn build(app: &AppHandle, words: &HashMap<String, String>) -> tauri::Result<Menu<Wry>> {
    let name = app.package_info().name.clone();
    let w = |id: &str| {
        let english: &str = ENGLISH.iter().find(|(i, _)| *i == id).map_or(id, |(_, e)| e);
        words.get(id).map_or(english, String::as_str).replace("{app}", &name)
    };
    let item = |id: &str, key: Option<&str>| MenuItem::with_id(app, id, w(id), true, key);
    let sep = || PredefinedMenuItem::separator(app);

    let application = Submenu::with_items(
        app,
        &name,
        true,
        &[
            &item("about", None)?,
            &sep()?,
            &item("settings", Some("CmdOrCtrl+,"))?,
            &sep()?,
            &PredefinedMenuItem::services(app, Some(&w("services")))?,
            &sep()?,
            &PredefinedMenuItem::hide(app, Some(&w("hide")))?,
            &PredefinedMenuItem::hide_others(app, Some(&w("hide-others")))?,
            &PredefinedMenuItem::show_all(app, Some(&w("show-all")))?,
            &sep()?,
            &PredefinedMenuItem::quit(app, Some(&w("quit")))?,
        ],
    )?;
    let file = Submenu::with_items(
        app,
        w("file"),
        true,
        &[
            &item("new-set", Some("CmdOrCtrl+N"))?,
            &sep()?,
            // To the open document: the UI knows whether a scanner is ready and which documents
            // are selected.
            &item("scan-page", Some("CmdOrCtrl+Shift+S"))?,
            &item("import-images", Some("CmdOrCtrl+Shift+I"))?,
            &sep()?,
            &item("export", None)?,
            &sep()?,
            &PredefinedMenuItem::close_window(app, Some(&w("close-window")))?,
        ],
    )?;
    // Undo and Redo go to the UI, which undoes the typing in the text first, then the
    // application's own changes; Find opens the text's Find bar. Join Paragraphs Across Pages
    // and Keep Page Breaks go to the UI too, which knows the selected pages.
    let undo = item("undo", Some("CmdOrCtrl+Z"))?;
    let redo = item("redo", Some("CmdOrCtrl+Shift+Z"))?;
    let edit = Submenu::with_items(
        app,
        w("edit"),
        true,
        &[
            &undo,
            &redo,
            &sep()?,
            &PredefinedMenuItem::cut(app, Some(&w("cut")))?,
            &PredefinedMenuItem::copy(app, Some(&w("copy")))?,
            &PredefinedMenuItem::paste(app, Some(&w("paste")))?,
            &PredefinedMenuItem::select_all(app, Some(&w("select-all")))?,
            &sep()?,
            &item("find", Some("CmdOrCtrl+F"))?,
            &Submenu::with_items(app, w("spelling"), true, &[&item("next-unknown-word", Some("CmdOrCtrl+;"))?])?,
            &sep()?,
            // For the selected pages, or the break before the one page selected.
            &item("join-pages", Some("CmdOrCtrl+J"))?,
            &item("keep-page-breaks", Some("CmdOrCtrl+Shift+J"))?,
        ],
    )?;
    let view =
        Submenu::with_items(app, w("view"), true, &[&PredefinedMenuItem::fullscreen(app, Some(&w("fullscreen")))?])?;
    let window = Submenu::with_items(
        app,
        w("window"),
        true,
        &[
            &PredefinedMenuItem::minimize(app, Some(&w("minimize")))?,
            &PredefinedMenuItem::maximize(app, Some(&w("zoom")))?,
            &sep()?,
            &PredefinedMenuItem::bring_all_to_front(app, Some(&w("bring-all-to-front")))?,
        ],
    )?;
    let help = Submenu::with_items(app, w("help"), true, &[&item("website", None)?])?;
    let menu = Menu::with_items(app, &[&application, &file, &edit, &view, &window, &help])?;
    #[cfg(target_os = "macos")]
    {
        // macOS lists the windows in this one and adds its search field to this one.
        _ = window.set_as_windows_menu_for_nsapp();
        _ = help.set_as_help_menu_for_nsapp();
    }
    let mut edit = app.state::<EditMenu>().inner().0.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((u, r)) = &edit.names {
        _ = undo.set_text(u);
        _ = redo.set_text(r);
    }
    edit.items = Some((undo, redo));
    Ok(menu)
}
