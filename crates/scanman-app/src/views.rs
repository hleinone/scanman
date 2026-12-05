//! What the UI shows, as plain serializable structs (camelCase in JSON). The UI asks for
//! these after an event says what changed; it never sees the model itself.

use serde::Serialize;
use uuid::Uuid;

use scanman_core::geometry::{PageRect, Point, Rect};
use scanman_core::model::{Edge, IssueKind, Severity};
use scanman_core::stage::SetStage;

/// A set is known by its folder's name inside the library.
pub type SetId = String;

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SetRow {
    pub id: SetId,
    pub name: String,
    /// BCP 47, `und` for "detect".
    pub language: String,
    pub pages: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum PageStatus {
    NotRead,
    /// Queued or being read.
    Reading,
    /// Waiting for a language model to be downloaded.
    Waiting {
        model: String,
    },
    Ok,
    Warning,
    Error,
    ImageMissing,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PageRow {
    pub id: Uuid,
    /// 1-based place in the list.
    pub number: usize,
    /// Changes when the image does: part of the image and thumbnail addresses.
    pub version: u32,
    /// The page's rectangle on the scan: part of the thumbnail address, as the thumbnail
    /// shows only it.
    pub rect: PageRect,
    pub status: PageStatus,
    /// Its text was typed by hand: replacing it asks first.
    pub typed: bool,
    pub detected_language: Option<String>,
    /// Claude's text is there to compare with.
    pub ai: bool,
    /// Claude is reading the page, or it waits in Improve All's queue.
    pub improving: bool,
    /// In the combined document: Read Again, Improve with AI and Rescan replace its section.
    pub in_document: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SetView {
    pub id: SetId,
    pub name: String,
    pub language: String,
    pub pages: Vec<PageRow>,
    /// Pages Claude is reading or that wait in Improve All's queue.
    pub ai_left: usize,
    /// Pages (scan, check, read) or Finishing (the combined document).
    pub stage: SetStage,
    /// The pages have been combined into the document text: their texts are edited there.
    pub combined: bool,
    /// Every page is read and fine (or its warnings dismissed): ready for Finishing.
    pub all_checked: bool,
    /// Once combined: how the document text and the pages differ.
    pub document: Option<DocumentState>,
    /// What Edit > Undo would take back.
    pub undo: Option<Undoable>,
    /// What Edit > Redo would do again.
    pub redo: Option<Undoable>,
}

/// A change the application made that can be undone (and redone).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(untagged)]
pub enum Undoable {
    Area(AreaAction),
    Document(DocumentAction),
}

/// An image area of a page.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AreaView {
    pub id: String,
    pub quad: scanman_core::geometry::Quad,
    pub source: scanman_core::model::FigureSource,
    pub caption: Option<String>,
}

/// A change to a page's image areas, undone and redone in one step.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum AreaAction {
    Add,
    Change,
    Fit,
    Remove,
}

/// The combined document's state against the pages, for the banners in Finishing.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DocumentState {
    /// Pages added after combining, not in the document text yet.
    pub new_pages: usize,
    /// Pages removed after combining whose text is still in the document.
    pub removed_pages: usize,
    /// The pages were moved after combining.
    pub order_changed: bool,
    /// A page's section was replaced while a paragraph ran across its start: the text around
    /// its marker, to check (a new `n` asks again).
    pub boundary: Option<BoundaryCheck>,
}

/// The text around page `page`'s marker (UTF-16 offsets `from`..`to`) to check.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BoundaryCheck {
    pub page: usize,
    pub from: usize,
    pub to: usize,
    pub n: u32,
}

/// A change to the whole document text, undone and redone in one step.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum DocumentAction {
    CombineAgain,
    AddToDocument,
    RemoveFromDocument,
    ReorderDocument,
    FillGaps,
    /// A page read again, rescanned or read by Claude: its section replaced.
    ReadAgain,
    Rescan,
    ImproveWithAi,
}

/// The combined document text (with typing not saved yet) and its pages.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DocumentView {
    pub text: String,
    /// Marker line N is page `pages[N - 1]`'s; the text before the first marker is page 1's.
    pub pages: Vec<Uuid>,
    /// The set's image areas: a tag of another has no area.
    pub figures: Vec<FigureRef>,
}

/// Where a block of the document text starts on its page's scan.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanPlace {
    /// The block's first line in the text (0-based).
    pub line: usize,
    /// Its page: the marker number (1-based).
    pub page: usize,
    /// A page marker line (its page starts there).
    pub marker: bool,
    /// Its top on the page's scan: 0 the top, 1 the bottom.
    pub y: f64,
}

/// An image area, for showing its picture: its page, and what changes when the picture does.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FigureRef {
    pub id: String,
    pub page: Uuid,
    /// Part of the picture's address with `key`, so a changed picture gets a new one.
    pub version: u32,
    /// The page's area and the image area's corners, in short.
    pub key: String,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct IssueView {
    /// Index in the page check, for dismissing.
    pub index: usize,
    pub kind: IssueKind,
    pub severity: Severity,
    pub edge: Option<Edge>,
    pub degrees: Option<i32>,
    pub dismissed: bool,
}

/// Where the page's rectangle came from.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum PageFit {
    /// Set by hand.
    Hand,
    /// Fitted to the paper's edge.
    Paper,
    /// Fitted around the text: the paper didn't stand out, so its edges need a look.
    Text,
    /// Nothing found on the scan: the whole of it.
    Whole,
    /// Not read yet.
    NotYet,
}

/// Mark on each edge of the scan: the worst issue not dismissed there.
#[derive(Debug, Clone, Default, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct EdgeMarks {
    pub top: Option<Severity>,
    pub bottom: Option<Severity>,
    pub left: Option<Severity>,
    pub right: Option<Severity>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PageDetail {
    pub set: SetId,
    pub id: Uuid,
    pub number: usize,
    pub version: u32,
    /// The page's rectangle on the scan (`PageRect`'s units: shares of the scan's width and
    /// height, turned clockwise by `angle` degrees). The edge marks go along its sides.
    pub rect: PageRect,
    pub fit: PageFit,
    pub status: PageStatus,
    pub issues: Vec<IssueView>,
    pub edges: EdgeMarks,
    /// What the editor shows: unsaved typing, else the edited text, else the recognized one.
    pub text: String,
    /// Once combined, for a page in the document: its section of the document text, shown
    /// read-only (the text is edited in the document).
    pub section: Option<String>,
    /// Its text was typed by hand (not taken from Claude): Read Again, Use AI Text and
    /// Rescan ask before replacing it.
    pub typed: bool,
    /// Claude's transcription, kept apart until Use AI Text: turning the page or rescanning
    /// loses it.
    pub ai_text: Option<String>,
    /// While Claude is reading the page: the characters it has written so far.
    pub improving: Option<usize>,
    /// Waiting in Improve All's queue.
    pub ai_waiting: bool,
    pub detected_language: Option<String>,
    /// Its image areas (on the page's straightened inside, shares of its width and height).
    pub areas: Vec<AreaView>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum ScannerStatus {
    /// Just started: scanners take a few seconds to show up.
    Looking,
    NoScanner,
    Ready {
        name: String,
    },
    Connecting {
        name: String,
    },
    Scanning {
        name: String,
        progress: f64,
        set: SetId,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ScannerView {
    pub status: ScannerStatus,
    pub scanners: Vec<ScannerChoice>,
    pub dpi: u32,
    pub color: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ScannerChoice {
    pub id: String,
    pub name: String,
    pub selected: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WaitingView {
    /// Tesseract's model name.
    pub model: String,
    /// BCP 47 tag of its language.
    pub language: String,
    pub pages: usize,
    pub size: u64,
    /// 0…1 while downloading.
    pub downloading: Option<f64>,
    /// Why the last download failed; retried with `download_model`.
    pub failed: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReadingView {
    /// Pages queued or being read, in all sets.
    pub active: usize,
    /// Pages read since the queue was last empty, for a progress bar.
    pub done: usize,
    pub waiting: Vec<WaitingView>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LanguageChoice {
    /// BCP 47; `und` for "detect".
    pub tag: String,
    /// Tesseract's model name, for downloading it; none for "detect".
    pub model: Option<String>,
    /// Its model and detection data are there: it can be read, and "detect" chooses it.
    pub downloaded: bool,
    /// What's left to download, in bytes: once downloaded, its spelling part (if missing).
    pub size: u64,
    /// The licence (SPDX) of the spelling dictionary its pack has, if any.
    pub spelling: Option<String>,
}

/// AI assist's key, for Settings.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AiKeyView {
    /// A key is saved in the keyring.
    pub saved: bool,
}

/// Where a gap probably is on the page area (shares, origin top-left), for Fill Gaps.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GapLocation {
    /// The row of writing the gap's line is estimated to be on.
    pub row: Rect,
    /// Estimated centre of the missing word.
    pub focus: Point,
    /// False only when the gap's own line was matched to recognized text.
    pub approximate: bool,
}

/// Suggested details: what the suggestion filled in (saved), and what it would replace.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DetailsSuggestion {
    pub details: scanman_core::metadata::DocumentMetadata,
    pub leftover: Option<DetailsSuggestionView>,
}

/// The Details sheet: the details as written, and what an empty title and language mean.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DetailsView {
    pub details: scanman_core::metadata::DocumentMetadata,
    /// The set's name.
    pub default_title: String,
    /// The set's text language (BCP 47).
    pub default_language: String,
}

/// Suggested details to show for accepting; empty or `None` where there's nothing.
#[derive(Debug, Clone, PartialEq, Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetailsSuggestionView {
    pub description: String,
    pub keywords: Vec<String>,
    pub author: Option<String>,
    /// Stored form (`DocumentDate`).
    pub date: Option<String>,
    pub language: Option<String>,
}

/// The misspelled words among those asked about, and the language they were checked in
/// (`None`: no spelling for the text's language, so nothing is marked).
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SpellingView {
    pub language: Option<String>,
    pub unknown: Vec<String>,
}
