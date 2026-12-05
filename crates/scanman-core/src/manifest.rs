//! `scanman.json`, the manifest in each set's folder: its name, language, pages in order, the
//! combined document and the details. Versioned with `formatVersion`; older versions are
//! brought up to date by the migrations here when read.

use std::path::Path;

use jiff::Timestamp;
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::document_text::CombinedDocument;
use crate::error::{Error, Result};
use crate::language::TextLanguage;
use crate::metadata::DocumentMetadata;
use crate::model::Page;

pub const MANIFEST_NAME: &str = "scanman.json";

/// The format this version writes. Bump it and add a migration whenever a change would make
/// an older manifest read differently.
pub const FORMAT_VERSION: u64 = 1;

/// Brings a manifest one version up, in place: `MIGRATIONS[0]` takes version 1 to 2, and so on.
pub type Migration = fn(&mut serde_json::Map<String, Value>);

/// None yet: version 1 is the first.
pub const MIGRATIONS: &[Migration] = &[];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SetManifest {
    pub format_version: u64,
    pub name: String,
    pub created_at: Timestamp,
    /// The language the pages are written in (`und` to detect it).
    pub text_language: TextLanguage,
    /// In order: this is the page order of the document.
    #[serde(default)]
    pub pages: Vec<Page>,
    /// The document text, once the set is combined.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub document: Option<CombinedDocument>,
    #[serde(default, skip_serializing_if = "DocumentMetadata::is_empty")]
    pub metadata: DocumentMetadata,
    /// Words spelling leaves alone in this set ("Ignore").
    #[serde(default, skip_serializing_if = "std::collections::BTreeSet::is_empty")]
    pub ignored_words: std::collections::BTreeSet<String>,
}

impl SetManifest {
    pub fn new(name: impl Into<String>, text_language: TextLanguage) -> Self {
        Self {
            format_version: FORMAT_VERSION,
            name: name.into(),
            created_at: Timestamp::now(),
            text_language,
            pages: Vec::new(),
            document: None,
            metadata: DocumentMetadata::default(),
            ignored_words: Default::default(),
        }
    }

    /// Reads a manifest, migrating it from an older format. `path` is for error messages.
    pub fn from_json(json: &str, path: &Path) -> Result<Self> {
        Self::from_json_with(json, path, MIGRATIONS)
    }

    pub(crate) fn from_json_with(json: &str, path: &Path, migrations: &[Migration]) -> Result<Self> {
        let invalid = |source| Error::Manifest { path: path.to_owned(), source };
        let mut value: Value = serde_json::from_str(json).map_err(invalid)?;
        let Some(object) = value.as_object_mut() else {
            return Err(invalid(serde::de::Error::custom("not a JSON object")));
        };
        let Some(found) = object.get("formatVersion").and_then(Value::as_u64) else {
            return Err(Error::NoFormatVersion { path: path.to_owned() });
        };
        let supported = migrations.len() as u64 + 1;
        if found > supported || found == 0 {
            return Err(Error::NewerFormat { path: path.to_owned(), found, supported });
        }
        for migrate in &migrations[(found - 1) as usize..] {
            migrate(object);
        }
        object.insert("formatVersion".into(), supported.into());
        serde_json::from_value(value).map_err(invalid)
    }

    /// Pretty-printed JSON, ending with a line break.
    pub fn to_json(&self) -> String {
        let mut json = serde_json::to_string_pretty(self).expect("a manifest always serializes");
        json.push('\n');
        json
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geometry::{PageRect, Rect};
    use crate::model::{Edge, FitMethod, FittedRect, Issue, IssueKind, PageCheck, Severity, TextLine};

    fn path() -> &'static Path {
        Path::new("Kirjeet/scanman.json")
    }

    /// A manifest with every kind of content, all made up.
    fn full() -> SetManifest {
        let mut m = SetManifest::new("Kirjeet", TextLanguage::parse("fi-FI").unwrap());
        let mut page = Page::new("a.png");
        page.ocr_lines = Some(vec![TextLine::new("Hyvä ystävä,", Rect::new(0.1, 0.1, 0.4, 0.02), 0.93)]);
        page.check = Some(PageCheck {
            issues: vec![Issue::new(Severity::Warning, IssueKind::InkAtEdge).at(Edge::Left)],
            paper_outline: None,
        });
        page.edited_text = Some("Hyvä ystävä,\nkiitos kirjeestä.".into());
        page.crop = Some(PageRect { x: 0.5, y: 0.49, width: 0.9, height: 0.94, angle: -1.25 });
        page.fitted = Some(FittedRect { rect: PageRect::FULL, method: FitMethod::Text });
        m.pages.push(page.clone());
        m.pages.push(Page::new("b.png"));
        m.document =
            Some(CombinedDocument { text: "Hyvä ystävä, kiitos kirjeestä.".into(), page_ids: vec![page.id] });
        m.metadata.author = "Aino".into();
        m
    }

    #[test]
    fn the_format_version_matches_the_migrations() {
        assert_eq!(MIGRATIONS.len() as u64 + 1, FORMAT_VERSION);
    }

    #[test]
    fn round_trips() {
        let m = full();
        let json = m.to_json();
        assert_eq!(SetManifest::from_json(&json, path()).unwrap(), m);
        assert!(json.contains("\"formatVersion\": 1"));
        assert!(json.contains("\"textLanguage\": \"fi-FI\""));
    }

    #[test]
    fn empty_parts_are_left_out() {
        let json = SetManifest::new("T", TextLanguage::detect()).to_json();
        assert!(!json.contains("document"));
        assert!(!json.contains("metadata"));
        assert!(json.contains("\"textLanguage\": \"und\""));
    }

    #[test]
    fn a_manifest_without_a_format_version_is_refused() {
        // The Swift version's manifests (`version`, `ocrLanguage`) aren't read: Hannu decided
        // no compatibility is needed.
        let swift = r#"{"version":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","ocrLanguage":"fi-FI","pages":[]}"#;
        assert!(matches!(SetManifest::from_json(swift, path()), Err(Error::NoFormatVersion { .. })));
    }

    #[test]
    fn a_newer_format_is_refused_not_misread() {
        let newer = r#"{"formatVersion":2,"name":"T","createdAt":"2026-11-01T10:00:00Z","textLanguage":"fi"}"#;
        assert!(matches!(
            SetManifest::from_json(newer, path()),
            Err(Error::NewerFormat { found: 2, supported: 1, .. })
        ));
    }

    #[test]
    fn migrations_run_from_the_manifests_version() {
        // Two made-up migrations: 1→2 renames `title` to `name`, 2→3 adds a page list.
        fn rename(m: &mut serde_json::Map<String, Value>) {
            if let Some(title) = m.remove("title") {
                m.insert("name".into(), title);
            }
        }
        fn add_pages(m: &mut serde_json::Map<String, Value>) {
            m.entry("pages").or_insert(Value::Array(vec![]));
        }
        let migrations: &[Migration] = &[rename, add_pages];
        let v1 = r#"{"formatVersion":1,"title":"Vanha","createdAt":"2026-11-01T10:00:00Z","textLanguage":"sv"}"#;
        let m = SetManifest::from_json_with(v1, path(), migrations).unwrap();
        assert_eq!(m.name, "Vanha");
        assert_eq!(m.format_version, 3);
        let v2 = r#"{"formatVersion":2,"name":"Uudempi","createdAt":"2026-11-01T10:00:00Z","textLanguage":"sv"}"#;
        assert_eq!(SetManifest::from_json_with(v2, path(), migrations).unwrap().name, "Uudempi");
    }

    #[test]
    fn broken_manifests_say_where() {
        let err = SetManifest::from_json("{", path()).unwrap_err();
        assert!(err.to_string().starts_with("Kirjeet/scanman.json"), "{err}");
        let bad_language =
            r#"{"formatVersion":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","textLanguage":"fi_FI"}"#;
        assert!(matches!(SetManifest::from_json(bad_language, path()), Err(Error::Manifest { .. })));
    }
}
