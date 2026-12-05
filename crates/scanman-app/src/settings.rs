//! The settings scanning needs, kept as JSON in the application's configuration folder.
//! (The full Settings window is Phase 6.)

use std::collections::BTreeMap;
use std::path::Path;

use scanman_core::TextLanguage;
use scanman_core::stage::SetStage;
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
        };
        settings.save(&path).unwrap();
        assert_eq!(Settings::load(&path), settings);
        std::fs::write(&path, "{\"dpi\": 150}").unwrap();
        assert_eq!(Settings::load(&path), Settings { dpi: 150, ..Settings::default() }, "missing keys take defaults");
        std::fs::write(&path, "nonsense").unwrap();
        assert_eq!(Settings::load(&path), Settings::default());
    }
}
