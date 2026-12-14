//! On Windows, the title bar in the menu bar's colour, so the two read as one band: in the
//! dark look the menu bar is drawn in a fixed dark grey (by the menu library, muda), in the
//! light look Windows 11 draws it white, and the system's title bars are a little darker in
//! both (or in the accent colour). Needs Windows 11; Windows 10 ignores it.

use tauri::WebviewWindow;
use windows::Win32::Foundation::HWND;
use windows::Win32::Graphics::Dwm::{DWMWA_CAPTION_COLOR, DwmSetWindowAttribute};

/// muda's dark menu bar (a COLORREF, 0x00BBGGRR).
const DARK_MENU_BAR: u32 = 0x002B_2B2B;
/// Windows 11's light menu bar.
const LIGHT_MENU_BAR: u32 = 0x00FF_FFFF;

/// Colours `window`'s title bar for the dark look or the light one.
pub fn match_menu_bar(window: &WebviewWindow, dark: bool) {
    let Ok(hwnd) = window.hwnd() else { return };
    let color = if dark { DARK_MENU_BAR } else { LIGHT_MENU_BAR };
    let set = unsafe {
        DwmSetWindowAttribute(HWND(hwnd.0), DWMWA_CAPTION_COLOR, (&raw const color).cast(), size_of::<u32>() as u32)
    };
    if let Err(e) = set {
        eprintln!("couldn't colour the title bar: {e}");
    }
}
