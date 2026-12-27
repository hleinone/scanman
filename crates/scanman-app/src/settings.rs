//! The application's settings, kept as JSON in its configuration folder.

use std::path::{Path, PathBuf};

use jiff::Timestamp;
use scanman_core::TextLanguage;
use scanman_export::Format;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Settings {
    /// Wanted scan resolution; the scanner's nearest is used.
    pub dpi: u32,
    pub color: bool,
    /// The scanner last chosen, by id.
    pub scanner: Option<String>,
    /// New sets start in the language last chosen for a set.
    pub last_language: TextLanguage,
    /// The scan pane's share of the page view's width; the text pane has the rest.
    pub split: f64,
    /// The formats last exported, for every set.
    pub export_formats: Vec<Format>,
    /// The folder last exported into; none until one was chosen (the set's own folder then).
    pub export_destination: Option<PathBuf>,
    /// The UI's language ("en", "fi", "de", "es", "fr", "sv"); none to follow the system's.
    pub ui_language: Option<String>,
    /// Light or dark, or as the system is.
    pub appearance: Appearance,
    /// Whether a new version is looked for at start, at most once a day (Settings).
    pub check_updates: bool,
    /// When a new version was last looked for that way.
    pub updates_checked: Option<Timestamp>,
}

/// The application's look: as the system's, or always light or dark.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Appearance {
    #[default]
    System,
    Light,
    Dark,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            dpi: 300,
            color: false,
            scanner: None,
            last_language: TextLanguage::default_for_new_sets(),
            split: 0.5,
            export_formats: vec![Format::TextPdf],
            export_destination: None,
            ui_language: None,
            appearance: Appearance::System,
            check_updates: true,
            updates_checked: None,
        }
    }
}

impl Settings {
    /// The settings in `path`, or the defaults when there are none or they can't be read.
    pub fn load(path: &Path) -> Self {
        let Ok(json) = std::fs::read_to_string(path) else { return Self::default() };
        serde_json::from_str(&json).unwrap_or_else(|_| {
            // Kept aside rather than overwritten by the next save.
            _ = std::fs::rename(path, path.with_extension("json.broken"));
            Self::default()
        })
    }

    pub fn save(&self, path: &Path) -> std::io::Result<()> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let temporary = path.with_extension("json.tmp");
        scanman_core::set::write_durably(
            &temporary,
            serde_json::to_string_pretty(self).expect("plain data").as_bytes(),
        )?;
        std::fs::rename(&temporary, path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broken_settings_are_kept_aside() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("settings.json");
        std::fs::write(&path, "{ rikki").unwrap();
        assert_eq!(Settings::load(&path), Settings::default());
        assert_eq!(std::fs::read_to_string(dir.path().join("settings.json.broken")).unwrap(), "{ rikki");
    }

    #[test]
    fn settings_round_trip_and_default() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("config/settings.json");
        assert_eq!(Settings::load(&path), Settings::default());
        let settings = Settings {
            dpi: 600,
            color: true,
            scanner: Some("x".into()),
            last_language: TextLanguage::detect(),
            split: 0.4,
            export_formats: vec![Format::Markdown, Format::ScansPdf],
            export_destination: Some("/tmp/vienti".into()),
            ui_language: Some("fi".into()),
            appearance: Appearance::Dark,
            check_updates: false,
            updates_checked: Some(Timestamp::UNIX_EPOCH),
        };
        settings.save(&path).unwrap();
        assert_eq!(Settings::load(&path), settings);
        std::fs::write(&path, "{\"dpi\": 150}").unwrap();
        assert_eq!(Settings::load(&path), Settings { dpi: 150, ..Settings::default() }, "missing keys take defaults");
        std::fs::write(&path, "nonsense").unwrap();
        assert_eq!(Settings::load(&path), Settings::default());
    }
}
