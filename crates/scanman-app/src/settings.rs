//! The application's settings, kept as JSON in its configuration folder.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use scanman_core::TextLanguage;
use scanman_core::stage::SetStage;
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
    /// The stage each set was last in, by set id: it opens in it again.
    pub stages: BTreeMap<String, SetStage>,
    /// The formats last exported, for every set.
    pub export_formats: Vec<Format>,
    /// The folder last exported into; none until one was chosen (the set's own folder then).
    pub export_destination: Option<PathBuf>,
    /// The UI's language ("en", "fi"); none to follow the system's.
    pub ui_language: Option<String>,
    /// Bold, italic and underlined words seen on the scan are marked in the text read from it
    /// (experimental).
    pub mark_emphasis: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            dpi: 300,
            color: false,
            scanner: None,
            last_language: TextLanguage::default_for_new_sets(),
            split: 0.5,
            stages: BTreeMap::new(),
            export_formats: vec![Format::TextPdf],
            export_destination: None,
            ui_language: None,
            mark_emphasis: false,
        }
    }
}

impl Settings {
    /// The settings in `path`, or the defaults when there are none or they can't be read.
    pub fn load(path: &Path) -> Self {
        std::fs::read_to_string(path).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
    }

    pub fn save(&self, path: &Path) -> std::io::Result<()> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let temporary = path.with_extension("json.tmp");
        std::fs::write(&temporary, serde_json::to_string_pretty(self).expect("plain data"))?;
        std::fs::rename(&temporary, path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
            stages: [("Kirjeet".to_owned(), SetStage::Finishing)].into(),
            export_formats: vec![Format::Markdown, Format::ScansPdf],
            export_destination: Some("/tmp/vienti".into()),
            ui_language: Some("fi".into()),
            mark_emphasis: true,
        };
        settings.save(&path).unwrap();
        assert_eq!(Settings::load(&path), settings);
        std::fs::write(&path, "{\"dpi\": 150}").unwrap();
        assert_eq!(Settings::load(&path), Settings { dpi: 150, ..Settings::default() }, "missing keys take defaults");
        std::fs::write(&path, "nonsense").unwrap();
        assert_eq!(Settings::load(&path), Settings::default());
    }
}
