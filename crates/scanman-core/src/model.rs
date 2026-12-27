//! The set's model: pages, their recognized lines, page checks and image areas.
//!
//! All boxes are normalized with the origin at the top-left of the upright page image
//! (`geometry`).

use std::collections::{BTreeSet, HashSet};

use jiff::Timestamp;
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::geometry::{PageRect, Quad, Rect};
use crate::language::TextLanguage;

/// One recognized line of text.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TextLine {
    pub text: String,
    /// Normalized, origin top-left.
    pub bbox: Rect,
    /// 0…1.
    pub confidence: f64,
    /// How thick the line's strokes are relative to its height: bold text is thicker. Used
    /// to find headings. Missing until measured.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stroke: Option<f64>,
}

impl TextLine {
    pub fn new(text: impl Into<String>, bbox: Rect, confidence: f64) -> Self {
        Self { text: text.into(), bbox, confidence, stroke: None }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Severity {
    Ok,
    Warning,
    Error,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Edge {
    Top,
    Bottom,
    Left,
    Right,
}

impl Edge {
    pub const ALL: [Edge; 4] = [Edge::Top, Edge::Bottom, Edge::Left, Edge::Right];
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum IssueKind {
    TextAtEdge,
    InkAtEdge,
    Tilted,
    Blank,
    NoText,
    HardToRead,
}

/// One finding of the page check. Its message is made from `kind` in the UI's language.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Issue {
    pub severity: Severity,
    pub kind: IssueKind,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub edge: Option<Edge>,
    /// For `Tilted`: the angle in whole degrees.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub degrees: Option<i32>,
    /// The user looked at the page and dismissed this warning.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub dismissed: bool,
}

impl Issue {
    pub fn new(severity: Severity, kind: IssueKind) -> Self {
        Self { severity, kind, edge: None, degrees: None, dismissed: false }
    }

    pub fn at(mut self, edge: Edge) -> Self {
        self.edge = Some(edge);
        self
    }

    pub fn degrees(mut self, degrees: i32) -> Self {
        self.degrees = Some(degrees);
        self
    }
}

/// Result of checking that a page was captured fully and cleanly.
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PageCheck {
    #[serde(default)]
    pub issues: Vec<Issue>,
    /// Paper outline found in the scan, if any.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub paper_outline: Option<Quad>,
}

impl PageCheck {
    /// Issues not dismissed: these decide the page's status and edge marks.
    pub fn active_issues(&self) -> impl Iterator<Item = &Issue> {
        self.issues.iter().filter(|i| !i.dismissed)
    }

    pub fn dismissed_count(&self) -> usize {
        self.issues.iter().filter(|i| i.dismissed).count()
    }

    pub fn worst(&self) -> Severity {
        self.active_issues().map(|i| i.severity).max().unwrap_or(Severity::Ok)
    }

    pub fn flagged_edges(&self) -> BTreeSet<Edge> {
        self.active_issues().filter_map(|i| i.edge).collect()
    }

    /// Dismisses or restores issue `index`; out of range is ignored.
    pub fn set_dismissed(&mut self, dismissed: bool, index: usize) {
        if let Some(issue) = self.issues.get_mut(index) {
            issue.dismissed = dismissed;
        }
    }

    /// Dismisses or restores the issues of `kind`.
    pub fn set_kind_dismissed(&mut self, kind: IssueKind, dismissed: bool) {
        for issue in self.issues.iter_mut().filter(|i| i.kind == kind) {
            issue.dismissed = dismissed;
        }
    }

    /// Whether the page has an issue of `kind` and it's dismissed.
    pub fn is_kind_dismissed(&self, kind: IssueKind) -> bool {
        self.issues.iter().any(|i| i.kind == kind && i.dismissed)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum FigureSource {
    /// Found by Claude along with the transcription.
    Ai,
    /// Found by on-device detection. Removing it is remembered (`Page::dismissed_figures`) so
    /// reading the page again doesn't bring it back.
    Detected,
    /// Drawn or kept by the user.
    User,
}

/// An image area on a page: a picture, photo, drawing, map or stamp to export as an image.
/// The text refers to it with an image tag line, `![caption](figure:ID)`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Figure {
    /// Short and unique within the set, so image tags stay readable.
    pub id: String,
    pub quad: Quad,
    pub source: FigureSource,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub caption: Option<String>,
    /// Where it lies on the scan (shares of the scan), kept while the page's area moves and
    /// `quad` is only the part of it on the page, or its old place there: moving the area
    /// back brings it back whole (`DocumentSet::keep_figures_on_scan`). None: `quad` is all.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub on_scan: Option<Quad>,
}

impl Figure {
    /// Letters and digits that can't be mistaken for each other.
    pub const ID_CHARACTERS: &[u8] = b"abcdefghijkmnpqrstuvwxyz23456789";

    pub fn new(id: impl Into<String>, quad: Quad, source: FigureSource) -> Self {
        Self { id: id.into(), quad, source, caption: None, on_scan: None }
    }

    pub fn rect(&self) -> Rect {
        self.quad.bounding_box()
    }

    /// A new six-character id not in `used`.
    pub fn new_id(used: &HashSet<String>) -> String {
        loop {
            let random = Uuid::new_v4();
            let id: String = random.as_bytes()[..6]
                .iter()
                .map(|b| Self::ID_CHARACTERS[*b as usize % Self::ID_CHARACTERS.len()] as char)
                .collect();
            if !used.contains(&id) {
                return id;
            }
        }
    }

    /// The same area after the page is turned a quarter turn.
    pub fn rotated(&self, clockwise: bool) -> Figure {
        Figure {
            quad: self.quad.rotated(clockwise),
            on_scan: self.on_scan.map(|q| q.rotated(clockwise)),
            ..self.clone()
        }
    }
}

/// One scanned page of a set.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Page {
    pub id: Uuid,
    /// A plain file name inside the set's `pages/` folder.
    pub file_name: String,
    pub added_at: Timestamp,
    /// Bumped whenever the image file changes, so cached thumbnails are refreshed.
    #[serde(default)]
    pub image_version: u32,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub check: Option<PageCheck>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ocr_lines: Option<Vec<TextLine>>,
    /// The language the page was read in when the set's language is "detect" (`und`), shown
    /// next to its text so a wrong guess is easy to see.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub detected_language: Option<TextLanguage>,
    /// Text corrected by hand (or taken from Claude). When set, it replaces the OCR text.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub edited_text: Option<String>,
    /// The text was changed by typing in the editor: replacing it (Read Again, Improve with
    /// AI, Rescan) asks first. Not for text taken from Claude.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub typed: bool,
    /// Claude's text was put in place of the page's (Improve with AI), perhaps corrected by
    /// hand since: marked in the pages list, and the page isn't warned of as hard to read.
    /// Until the page is read again or rescanned, or the change is undone.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub improved: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub figures: Vec<Figure>,
    /// Detected areas the user removed: left out when the page is read again.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub dismissed_figures: Vec<Figure>,
    /// The page's rectangle on the scan, set by hand. Reading, the page check, the thumbnail
    /// and exports use only its straightened inside; the scan itself is kept whole. `None`:
    /// the fitted one (`page_rect`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub crop: Option<PageRect>,
    /// The rectangle found on the scan when it was first read, and how. `None` until then, or
    /// after "Reset to detected", which fits it again.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fitted: Option<FittedRect>,
    /// Whether the paragraph at the end of the page before goes on on this page, as the user
    /// set it; `None`: guessed from the two pages' texts (`page_breaks`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub break_before: Option<BreakSetting>,
}

/// A page break set by the user: the paragraph continues across it, or the pages break there.
/// It holds only while the same page is before it; after moving pages it's guessed again.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BreakSetting {
    pub continues: bool,
    /// The page before the break when it was set.
    pub after: Uuid,
}

/// How a page's rectangle was found.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum FitMethod {
    /// To the paper's edge, which stood out from the scanner's lid.
    Paper,
    /// Around the text and ink, turned with the text lines: the paper didn't stand out (white
    /// on white), so its edges are a guess.
    Text,
    /// Nothing found: the whole scan.
    Whole,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FittedRect {
    pub rect: PageRect,
    pub method: FitMethod,
}

impl Page {
    pub fn new(file_name: impl Into<String>) -> Self {
        Self {
            id: Uuid::new_v4(),
            file_name: file_name.into(),
            added_at: Timestamp::now(),
            image_version: 0,
            check: None,
            ocr_lines: None,
            detected_language: None,
            edited_text: None,
            typed: false,
            improved: false,
            figures: Vec::new(),
            dismissed_figures: Vec::new(),
            crop: None,
            fitted: None,
            break_before: None,
        }
    }

    /// The part of the scan that is the page: the hand-set rectangle, else the fitted one,
    /// else the whole scan. Text line boxes and the page check's edges are relative to its
    /// straightened inside.
    pub fn page_rect(&self) -> PageRect {
        self.crop.or(self.fitted.map(|f| f.rect)).unwrap_or(PageRect::FULL)
    }

    pub fn has_been_read(&self) -> bool {
        self.check.is_some()
    }

    /// The page's text: the one edited by hand (or taken from Claude), else the recognized one.
    pub fn text(&self) -> String {
        self.edited_text.clone().unwrap_or_else(|| self.recognized_text())
    }

    /// What to store as `edited_text` for a draft from the editor: nothing when the draft is
    /// just the recognized text, so later reading keeps updating it.
    pub fn edited_text_for_draft(&self, draft: &str) -> Option<String> {
        (draft != self.recognized_text()).then(|| draft.to_owned())
    }

    /// Checked: read, its check fine (or its warnings dismissed), its image there.
    pub fn is_checked(&self, reading: bool, image_missing: bool) -> bool {
        !reading && !image_missing && self.check.as_ref().is_some_and(|c| c.worst() == Severity::Ok)
    }

    /// The page check of a new reading. A page whose text is Claude's isn't warned of as hard
    /// to read: that's about the recognized text.
    pub fn set_check(&mut self, mut check: PageCheck) {
        if self.improved {
            check.set_kind_dismissed(IssueKind::HardToRead, true);
        }
        self.check = Some(check);
    }

    /// Forgets everything read from the old image (after a rescan).
    pub(crate) fn clear_reading(&mut self) {
        self.check = None;
        self.ocr_lines = None;
        self.detected_language = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dismissed_issues_dont_count() {
        let mut check = PageCheck {
            issues: vec![
                Issue::new(Severity::Error, IssueKind::TextAtEdge).at(Edge::Top),
                Issue::new(Severity::Warning, IssueKind::InkAtEdge).at(Edge::Right),
            ],
            paper_outline: None,
        };
        assert_eq!(check.worst(), Severity::Error);
        check.set_dismissed(true, 0);
        assert_eq!(check.worst(), Severity::Warning);
        assert_eq!(check.flagged_edges(), BTreeSet::from([Edge::Right]));
        check.set_dismissed(true, 1);
        assert_eq!(check.worst(), Severity::Ok);
        assert!(check.flagged_edges().is_empty());
        assert_eq!(check.dismissed_count(), 2);
        check.set_dismissed(false, 0);
        assert_eq!(check.worst(), Severity::Error);
        check.set_dismissed(true, 9); // out of range: ignored
    }

    #[test]
    fn issue_round_trips_with_its_dismissal() {
        let mut issue = Issue::new(Severity::Warning, IssueKind::Tilted).degrees(3);
        issue.dismissed = true;
        let json = serde_json::to_string(&issue).unwrap();
        assert_eq!(json, r#"{"severity":"warning","kind":"tilted","degrees":3,"dismissed":true}"#);
        assert_eq!(serde_json::from_str::<Issue>(&json).unwrap(), issue);
        let plain: Issue = serde_json::from_str(r#"{"severity":"error","kind":"textAtEdge","edge":"left"}"#).unwrap();
        assert_eq!(plain, Issue::new(Severity::Error, IssueKind::TextAtEdge).at(Edge::Left));
    }

    #[test]
    fn a_page_is_checked_when_read_fine_and_there() {
        let mut page = Page::new("p.png");
        assert!(!page.is_checked(false, false), "not read yet");
        page.check = Some(PageCheck::default());
        assert!(page.is_checked(false, false));
        assert!(!page.is_checked(true, false));
        assert!(!page.is_checked(false, true));
        page.check.as_mut().unwrap().issues = vec![Issue::new(Severity::Warning, IssueKind::Tilted).degrees(3)];
        assert!(!page.is_checked(false, false));
        page.check.as_mut().unwrap().set_dismissed(true, 0);
        assert!(page.is_checked(false, false), "its warnings dismissed");
    }

    #[test]
    fn edited_text_replaces_the_recognized_text() {
        let mut page = Page::new("p.png");
        page.ocr_lines = Some(vec![TextLine::new("Luettu rivi", Rect::new(0.1, 0.1, 0.5, 0.02), 0.9)]);
        assert_eq!(page.text(), "Luettu rivi");
        assert_eq!(page.edited_text_for_draft("Luettu rivi"), None);
        page.edited_text = page.edited_text_for_draft("Korjattu rivi");
        assert_eq!(page.text(), "Korjattu rivi");
    }

    #[test]
    fn the_page_rectangle_is_set_by_hand_else_fitted_else_whole() {
        let mut page = Page::new("p.png");
        assert!(page.page_rect().is_full());
        let fitted = PageRect { x: 0.5, y: 0.5, width: 0.8, height: 0.9, angle: 2.0 };
        page.fitted = Some(FittedRect { rect: fitted, method: FitMethod::Paper });
        assert_eq!(page.page_rect(), fitted);
        let hand = PageRect::from_rect(Rect::new(0.0, 0.0, 0.5, 0.5));
        page.crop = Some(hand);
        assert_eq!(page.page_rect(), hand);
    }

    #[test]
    fn figure_ids_are_short_and_unique() {
        let used = HashSet::from(["abcdef".to_owned()]);
        let id = Figure::new_id(&used);
        assert_eq!(id.len(), 6);
        assert!(id.bytes().all(|b| Figure::ID_CHARACTERS.contains(&b)));
        assert_ne!(id, "abcdef");
    }

    #[test]
    fn a_figure_turns_with_the_page() {
        let figure = Figure::new("a", Quad::from_rect(Rect::new(0.1, 0.2, 0.3, 0.1)), FigureSource::User);
        let turned = figure.rotated(true);
        let r = turned.rect();
        assert!((r.x - 0.7).abs() < 1e-9 && (r.y - 0.1).abs() < 1e-9, "{r:?}");
        let back = turned.rotated(false).rect();
        assert!((back.x - 0.1).abs() < 1e-9 && (back.y - 0.2).abs() < 1e-9, "{back:?}");
    }
}
