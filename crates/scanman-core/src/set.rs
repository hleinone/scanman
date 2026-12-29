//! A document set on disk: one folder holding the page images in `pages/` and the manifest
//! (`scanman.json`) with page order, check results and text. No UI state here.

use std::collections::{BTreeSet, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use jiff::Timestamp;
use uuid::Uuid;

use crate::bin::Bin;
use crate::error::{Error, IoContext, Result};
use crate::geometry::{PageRect, Quad, Rect};
use crate::language::TextLanguage;
use crate::manifest::{MANIFEST_NAME, SetManifest};
use crate::markdown;
use crate::metadata::DocumentMetadata;
use crate::model::{Figure, FigureSource, IssueKind, Page};

pub const PAGES_FOLDER: &str = "pages";

/// A picture Claude found on a page: N of the text's `figure:N`, its description, and its
/// box as shares of the page area (the straightened inside of the page's rectangle).
#[derive(Debug, Clone, PartialEq)]
pub struct FoundFigure {
    pub number: i64,
    pub description: String,
    pub rect: Rect,
}

/// Whether a new image is moved in (a scan) or copied (an imported file).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Transfer {
    Move,
    Copy,
}

#[derive(Debug)]
pub struct DocumentSet {
    folder: PathBuf,
    manifest: SetManifest,
    /// Pages whose image file isn't in `pages/` (removed outside the application, or on a
    /// drive that's out of reach). Their text is kept; `check_images` looks again.
    missing_images: BTreeSet<Uuid>,
    bin: Arc<dyn Bin>,
}

/// True for a file name with no folder parts, so it stays inside `pages/`.
pub fn is_plain_file_name(name: &str) -> bool {
    !name.is_empty() && name != "." && name != ".." && !name.contains(['/', '\\', '\0']) && !name.contains(':')
}

impl DocumentSet {
    /// Opens the set in `folder`, making the folder and an empty manifest (named after the
    /// folder, in `language`) if there is none.
    pub fn open(folder: &Path, language: TextLanguage, bin: Arc<dyn Bin>) -> Result<Self> {
        let path = folder.join(MANIFEST_NAME);
        let exists = path.exists();
        let (manifest, migrated) = if exists {
            SetManifest::from_json_migrated(&fs::read_to_string(&path).at(&path)?, &path)?
        } else {
            fs::create_dir_all(folder).at(folder)?;
            let name = folder.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
            (SetManifest::new(name, language), false)
        };
        let mut set = Self { folder: folder.to_owned(), manifest, missing_images: BTreeSet::new(), bin };
        // Drop pages whose file name isn't a plain name in `pages/`: a manifest from elsewhere
        // could point at any file, which removing or rescanning would then discard. Pages whose
        // image is just missing are kept (with their text) and marked instead.
        let before = set.manifest.pages.len();
        set.manifest.pages.retain(|p| is_plain_file_name(&p.file_name));
        set.check_images();
        if set.manifest.pages.len() != before || !exists || migrated {
            set.save()?;
        }
        Ok(set)
    }

    // MARK: Reading

    pub fn folder(&self) -> &Path {
        &self.folder
    }
    /// The set's lasting id: kept when it's renamed.
    pub fn id(&self) -> Uuid {
        self.manifest.id
    }
    pub fn name(&self) -> &str {
        &self.manifest.name
    }
    pub fn created_at(&self) -> Timestamp {
        self.manifest.created_at
    }
    pub fn text_language(&self) -> &TextLanguage {
        &self.manifest.text_language
    }
    pub fn pages(&self) -> &[Page] {
        &self.manifest.pages
    }
    pub fn page(&self, id: Uuid) -> Option<&Page> {
        self.manifest.pages.iter().find(|p| p.id == id)
    }
    pub fn metadata(&self) -> &DocumentMetadata {
        &self.manifest.metadata
    }
    /// The details with the defaults filled in, as exports write them.
    pub fn export_metadata(&self) -> DocumentMetadata {
        self.manifest.metadata.resolved(self.name(), self.text_language())
    }
    pub fn manifest(&self) -> &SetManifest {
        &self.manifest
    }
    pub fn pages_folder(&self) -> PathBuf {
        self.folder.join(PAGES_FOLDER)
    }
    pub fn manifest_path(&self) -> PathBuf {
        self.folder.join(MANIFEST_NAME)
    }
    pub fn image_path(&self, page: &Page) -> PathBuf {
        self.pages_folder().join(&page.file_name)
    }
    pub fn missing_images(&self) -> &BTreeSet<Uuid> {
        &self.missing_images
    }
    pub fn is_image_missing(&self, id: Uuid) -> bool {
        self.missing_images.contains(&id)
    }

    /// Looks again for every page's image file, e.g. when the set is shown.
    pub fn check_images(&mut self) {
        self.missing_images =
            self.manifest.pages.iter().filter(|p| !self.image_path(p).exists()).map(|p| p.id).collect();
    }

    /// Page `id`'s place in the page list, 1-based.
    pub fn list_number(&self, id: Uuid) -> Option<usize> {
        self.index(id).map(|i| i + 1)
    }

    // MARK: Saving

    /// Writes the manifest, replacing the old one in one step so a crash never leaves half a
    /// file. Not when the set's folder is gone: the set may have just been discarded while
    /// the UI still saves typed text, and its folder isn't made again.
    pub fn save(&self) -> Result<()> {
        if !self.folder.exists() {
            return Ok(());
        }
        let pages = self.pages_folder();
        fs::create_dir_all(&pages).at(&pages)?;
        let path = self.manifest_path();
        let temporary = self.folder.join(format!(".{MANIFEST_NAME}.{}.tmp", Uuid::new_v4().simple()));
        write_durably(&temporary, self.manifest.to_json().as_bytes()).at(&temporary)?;
        fs::rename(&temporary, &path).inspect_err(|_| _ = fs::remove_file(&temporary)).at(&path)?;
        // The rename itself reaches the disk once the folder is synced (Linux; elsewhere a no-op).
        sync_folder(&self.folder);
        Ok(())
    }

    /// Gives the set a new lasting id: when a copy of another set's folder has the same one.
    pub fn new_id(&mut self) -> Result<()> {
        self.manifest.id = Uuid::new_v4();
        self.save()
    }

    /// When the set was last saved.
    pub fn changed(&self) -> Option<Timestamp> {
        fs::metadata(self.manifest_path()).and_then(|m| m.modified()).ok()?.try_into().ok()
    }

    /// Makes `changed` the time the set was last saved: a document file keeps its own.
    fn set_changed(&self, changed: Timestamp) {
        // Only for telling two copies apart: without it the time is now.
        if let Ok(seconds) = u64::try_from(changed.as_second())
            && let Ok(file) = fs::File::options().write(true).open(self.manifest_path())
        {
            _ = file.set_modified(std::time::UNIX_EPOCH + std::time::Duration::from_secs(seconds));
        }
    }

    /// Whether `manifest` has the same contents. The image versions only tell this window's
    /// images apart, so they don't count.
    pub fn has_same_contents(&self, manifest: &SetManifest) -> bool {
        let plain = |m: &SetManifest| {
            let mut m = m.clone();
            m.pages.iter_mut().for_each(|p| p.image_version = 0);
            m
        };
        plain(&self.manifest) == plain(manifest)
    }

    /// Opens the set unpacked from a document file in `folder`, to be named `name`: its folder
    /// moves to be named after that. When it takes the place of set `old`, a page whose image
    /// isn't the one it had there gets a new image version, so the old image isn't shown for it.
    pub(crate) fn from_file(
        folder: &Path,
        name: &str,
        old: Option<&SetManifest>,
        changed: Option<Timestamp>,
        bin: Arc<dyn Bin>,
    ) -> Result<Self> {
        let mut set = Self::open(folder, TextLanguage::default(), bin)?;
        for page in &mut set.manifest.pages {
            if let Some(before) = old.and_then(|o| o.pages.iter().find(|p| p.id == page.id)) {
                page.image_version = if before.file_name == page.file_name {
                    before.image_version
                } else {
                    before.image_version.max(page.image_version).wrapping_add(1)
                };
            }
        }
        set.rename(name)?;
        if let Some(changed) = changed {
            set.set_changed(changed);
        }
        Ok(set)
    }

    // MARK: Editing the set

    /// Renames the set, and its folder to a folder-safe version of the name.
    pub fn rename(&mut self, new_name: &str) -> Result<()> {
        let clean = folder_name(new_name);
        let current = self.folder.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        if !clean.is_empty() && clean != current {
            let target = self.folder.with_file_name(&clean);
            // Another set's folder; a change of case only is the same folder on macOS and Windows.
            if target.exists() && clean.to_lowercase() != current.to_lowercase() {
                return Err(Error::SetExists(clean));
            }
            rename_patiently(&self.folder, &target).at(&self.folder)?;
            self.folder = target;
        }
        self.manifest.name = new_name.to_owned();
        self.save()
    }

    /// Changes the set's text language. Pages already read keep their text until read again.
    pub fn set_text_language(&mut self, language: TextLanguage) -> Result<()> {
        if language == self.manifest.text_language {
            return Ok(());
        }
        self.manifest.text_language = language;
        self.save()
    }

    pub fn set_metadata(&mut self, metadata: DocumentMetadata) -> Result<()> {
        if metadata == self.manifest.metadata {
            return Ok(());
        }
        self.manifest.metadata = metadata;
        self.save()
    }

    /// Words spelling leaves alone in this set.
    pub fn ignored_words(&self) -> &std::collections::BTreeSet<String> {
        &self.manifest.ignored_words
    }

    /// Spelling leaves `word` alone in this set from now on.
    pub fn ignore_word(&mut self, word: &str) -> Result<()> {
        let word = word.trim();
        if word.is_empty() || !self.manifest.ignored_words.insert(word.to_owned()) {
            return Ok(());
        }
        self.save()
    }

    // MARK: Editing pages

    /// Adds an image as the last page.
    pub fn add_page(&mut self, source: &Path, transfer: Transfer) -> Result<Uuid> {
        let file_name = self.store_image(source, transfer)?;
        let page = Page::new(file_name);
        let id = page.id;
        self.manifest.pages.push(page);
        self.save()?;
        Ok(id)
    }

    /// Replaces a page's image (a rescan) and forgets everything read from the old one. The old
    /// image goes to the bin.
    pub fn replace_image(&mut self, id: Uuid, source: &Path, transfer: Transfer) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let old = self.image_path(&self.manifest.pages[index]);
        let file_name = self.store_image(source, transfer)?;
        let before = self.manifest.pages[index].clone();
        let page = &mut self.manifest.pages[index];
        page.file_name = file_name;
        page.image_version += 1;
        page.clear_reading();
        page.edited_text = None;
        page.typed = false;
        page.improved = false;
        page.figures.clear();
        page.crop = None;
        page.fitted = None;
        // Saved before the old scan goes, so the manifest never points at a binned file.
        if let Err(e) = self.save() {
            let new = self.image_path(&self.manifest.pages[index]);
            self.manifest.pages[index] = before;
            _ = fs::remove_file(new);
            return Err(e);
        }
        self.missing_images.remove(&id);
        // The old scan goes to the bin; if that fails it stays where it was, unused.
        if old.exists() {
            _ = self.bin.discard(&old);
        }
        Ok(())
    }

    /// Turns a page a quarter turn. `rotate_image(from, to)` writes the turned image (image
    /// code lives in `scanman-image`); the old file goes to the bin. Hand-edited text stays,
    /// what was read from the scan goes, image areas and the page's rectangle turn with the
    /// page. `size` is the scan's in pixels before turning.
    pub fn rotate(
        &mut self,
        id: Uuid,
        clockwise: bool,
        size: (u32, u32),
        rotate_image: impl FnOnce(&Path, &Path) -> std::io::Result<()>,
    ) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let old = self.image_path(&self.manifest.pages[index]);
        let file_name = format!("{}.png", Uuid::new_v4());
        let new = self.pages_folder().join(&file_name);
        rotate_image(&old, &new).at(&old)?;
        let before = self.manifest.pages[index].clone();
        let page = &mut self.manifest.pages[index];
        page.file_name = file_name;
        page.image_version += 1;
        page.clear_reading();
        page.figures = page.figures.iter().map(|f| f.rotated(clockwise)).collect();
        page.dismissed_figures.clear();
        let (w, h) = (f64::from(size.0), f64::from(size.1));
        page.crop = page.crop.map(|r| r.rotated(clockwise, w, h));
        if let Some(f) = &mut page.fitted {
            f.rect = f.rect.rotated(clockwise, w, h);
        }
        // Saved before the old image goes, so the manifest never points at a binned file.
        if let Err(e) = self.save() {
            self.manifest.pages[index] = before;
            _ = fs::remove_file(&new);
            return Err(e);
        }
        _ = self.bin.discard(&old);
        Ok(())
    }

    /// Sets the page's rectangle on its `size` (pixels) scan, kept inside it. Returns whether
    /// it changed: then its check is forgotten and the page needs reading again.
    pub fn set_crop(&mut self, id: Uuid, crop: PageRect, size: (u32, u32)) -> Result<bool> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let page = &mut self.manifest.pages[index];
        let crop = crop.clamped(f64::from(size.0), f64::from(size.1));
        let before = page.page_rect();
        if before == crop {
            return Ok(false);
        }
        page.crop = Some(crop);
        // Its warnings were for the old area; the new ones come with the next reading.
        page.check = None;
        self.keep_figures_on_scan(id, before, size)?;
        self.save()?;
        Ok(true)
    }

    /// Forgets the hand-set and the fitted rectangle (and the check made with them), so the
    /// next reading fits it again.
    pub fn reset_crop(&mut self, id: Uuid, size: (u32, u32)) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let page = &mut self.manifest.pages[index];
        let before = page.page_rect();
        page.crop = None;
        page.fitted = None;
        page.check = None;
        self.keep_figures_on_scan(id, before, size)?;
        self.save()
    }

    /// Page `id`'s area on its `size` scan moved from `before` to where it is now (set by
    /// hand, reset or fitted when read): its image areas stay where they are on the scan.
    /// One the new area cuts is pulled in, as when it's turned in the editor; one whose
    /// middle is off the page, or too little of which is left, keeps its place on the page.
    /// Each remembers its place on the scan (`Figure::on_scan`) while it isn't all there, so
    /// moving the area back brings it back whole. Not saved.
    pub fn keep_figures_on_scan(&mut self, id: Uuid, before: PageRect, size: (u32, u32)) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let page = &mut self.manifest.pages[index];
        let after = page.page_rect();
        let (w, h) = (f64::from(size.0), f64::from(size.1));
        if before == after || w <= 0.0 || h <= 0.0 {
            return Ok(());
        }
        let (pw, ph) = after.size_px(w, h);
        for figure in page.figures.iter_mut().chain(page.dismissed_figures.iter_mut()) {
            let scan = figure.on_scan.unwrap_or_else(|| before.to_scan(&figure.quad, w, h));
            let exact = after.to_page(&scan, w, h);
            match exact.kept_on_page(pw, ph).filter(crate::figures::is_usable) {
                Some(quad) => {
                    let whole = quad
                        .points()
                        .iter()
                        .zip(exact.points())
                        .all(|(a, b)| (a.x - b.x).abs() < 1e-9 && (a.y - b.y).abs() < 1e-9);
                    figure.quad = quad;
                    figure.on_scan = (!whole).then_some(scan);
                }
                None => figure.on_scan = Some(scan),
            }
        }
        Ok(())
    }

    /// Moves the pages at `from` (indices) to before index `to`, as a list's drag does.
    pub fn move_pages(&mut self, from: &BTreeSet<usize>, to: usize) -> Result<()> {
        let pages = &mut self.manifest.pages;
        let to = to.min(pages.len());
        let len = pages.len();
        let moved: Vec<Page> = from.iter().rev().filter(|&&i| i < len).map(|&i| pages.remove(i)).collect();
        let before = from.iter().filter(|&&i| i < to).count();
        let at = to - before;
        for page in moved {
            pages.insert(at, page);
        }
        self.save()
    }

    /// Removes a page; its image goes to the bin.
    pub fn remove_page(&mut self, id: Uuid) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let page = self.manifest.pages.remove(index);
        self.missing_images.remove(&id);
        let image = self.image_path(&page);
        let discarded = if image.exists() { self.bin.discard(&image) } else { Ok(()) };
        self.save()?;
        discarded
    }

    /// Sets a page's hand-edited text. A detected image area whose tag line was deleted is
    /// dismissed, as if removed on the scan; its tag coming back (undo, paste) brings it back.
    pub fn set_edited_text(&mut self, id: Uuid, text: Option<String>) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let before = markdown::tag_ids(&self.manifest.pages[index].text());
        self.manifest.pages[index].edited_text = text;
        let after = markdown::tag_ids(&self.manifest.pages[index].text());
        let removed: Vec<String> = self.manifest.pages[index]
            .figures
            .iter()
            .filter(|f| f.source == FigureSource::Detected && before.contains(&f.id) && !after.contains(&f.id))
            .map(|f| f.id.clone())
            .collect();
        for figure in removed {
            self.dismiss_figure(index, &figure);
        }
        let page = &mut self.manifest.pages[index];
        let restored: Vec<_> = page
            .dismissed_figures
            .iter()
            .filter(|f| after.contains(&f.id) && !before.contains(&f.id))
            .cloned()
            .collect();
        for figure in restored {
            page.dismissed_figures.retain(|f| f.id != figure.id);
            page.figures.push(figure);
        }
        self.save()
    }

    /// Removes image area `figure` from page `index`: a detected one is remembered as
    /// dismissed.
    pub fn dismiss_figure(&mut self, index: usize, figure: &str) {
        let page = &mut self.manifest.pages[index];
        if let Some(found) = page.figures.iter().find(|f| f.id == figure && f.source == FigureSource::Detected).cloned()
        {
            page.dismissed_figures.retain(|f| f.id != figure);
            page.dismissed_figures.push(found);
        }
        page.figures.retain(|f| f.id != figure);
    }

    /// Makes Claude's transcription page `id`'s text (Improve with AI); it isn't typed, the
    /// page is marked improved, and its hard-to-read warning is dismissed. The
    /// `figure:N` tags become figure ids and the boxes the page's AI figures. Earlier AI
    /// figures go unless the new text uses them; a detected area goes if one of Claude's is
    /// the same picture, and stays (dismissed if its tag went) otherwise.
    pub fn use_transcription(&mut self, id: Uuid, text: &str, found: &[FoundFigure]) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let mut used: HashSet<String> = self
            .manifest
            .pages
            .iter()
            .flat_map(|p| p.figures.iter().chain(&p.dismissed_figures))
            .map(|f| f.id.clone())
            .collect();
        let page = &self.manifest.pages[index];
        let in_use = markdown::tag_ids(page.edited_text.as_deref().unwrap_or(""));
        let mut figures: Vec<Figure> = page
            .figures
            .iter()
            .filter(|f| f.source == FigureSource::User || (f.source == FigureSource::Ai && in_use.contains(&f.id)))
            .cloned()
            .collect();
        let detected: Vec<Figure> =
            page.figures.iter().filter(|f| f.source == FigureSource::Detected).cloned().collect();
        let mut numbers = HashMap::new();
        for figure in found {
            let id = Figure::new_id(&used);
            used.insert(id.clone());
            numbers.insert(figure.number.to_string(), id.clone());
            let caption = figure.description.trim();
            let mut new = Figure::new(id, Quad::from_rect(figure.rect), FigureSource::Ai);
            new.caption = (!caption.is_empty()).then(|| caption.to_owned());
            figures.push(new);
        }
        let ai_rects: Vec<Rect> = figures.iter().filter(|f| f.source == FigureSource::Ai).map(Figure::rect).collect();
        figures.extend(
            detected
                .into_iter()
                .filter(|d| in_use.contains(&d.id) || !ai_rects.iter().any(|r| r.overlap(&d.rect()) > 0.3)),
        );
        let text = text
            .split('\n')
            .map(|line| {
                match (markdown::figure_id_in_line(line).and_then(|n| numbers.get(n)), markdown::image_in_line(line)) {
                    (Some(id), Some((description, _))) => markdown::tag(id, description),
                    _ => line.to_owned(),
                }
            })
            .collect::<Vec<_>>()
            .join("\n");
        let page = &mut self.manifest.pages[index];
        page.figures = figures;
        page.typed = false;
        page.improved = true;
        if let Some(check) = &mut page.check {
            check.set_kind_dismissed(IssueKind::HardToRead, true);
        }
        let edited = page.edited_text_for_draft(&text);
        self.set_edited_text(id, edited)
    }

    /// Forgets the page's own text (typed or from Claude), so it's the recognized text again:
    /// Read Again.
    pub fn use_recognized_text(&mut self, id: Uuid) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        self.manifest.pages[index].typed = false;
        self.manifest.pages[index].improved = false;
        self.set_edited_text(id, None)
    }

    /// Text typed in the editor: the page's text, marked typed unless it's just the
    /// recognized text.
    pub fn set_typed_text(&mut self, id: Uuid, text: &str) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        let edited = self.manifest.pages[index].edited_text_for_draft(text);
        self.manifest.pages[index].typed = edited.is_some();
        self.set_edited_text(id, edited)
    }

    /// Dismisses (or restores) one page-check warning the user has looked at.
    pub fn set_issue_dismissed(&mut self, id: Uuid, issue: usize, dismissed: bool) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        if let Some(check) = &mut self.manifest.pages[index].check {
            check.set_dismissed(dismissed, issue);
        }
        self.save()
    }

    /// Changes a page in memory (results of reading, AI text, …); call `save` after.
    pub fn update_page(&mut self, id: Uuid, change: impl FnOnce(&mut Page)) -> Result<()> {
        let index = self.index(id).ok_or(Error::NoPage(id))?;
        change(&mut self.manifest.pages[index]);
        Ok(())
    }

    // MARK: Helpers

    fn index(&self, id: Uuid) -> Option<usize> {
        self.manifest.pages.iter().position(|p| p.id == id)
    }

    fn store_image(&self, source: &Path, transfer: Transfer) -> Result<String> {
        let pages = self.pages_folder();
        fs::create_dir_all(&pages).at(&pages)?;
        let ext = source
            .extension()
            .map(|e| e.to_string_lossy().to_lowercase())
            .filter(|e| !e.is_empty() && is_plain_file_name(e))
            .unwrap_or_else(|| "png".into());
        let file_name = format!("{}.{ext}", Uuid::new_v4());
        let target = pages.join(&file_name);
        match transfer {
            Transfer::Copy => fs::copy(source, &target).map(drop).at(source)?,
            // Across drives a rename fails: copy, then remove the scan.
            Transfer::Move => {
                if fs::rename(source, &target).is_err() {
                    fs::copy(source, &target).at(source)?;
                    fs::remove_file(source).at(source)?;
                }
            }
        }
        Ok(file_name)
    }
}

/// A folder-safe version of a set name: no path separators or characters Windows refuses,
/// no leading or trailing dots and spaces.
pub fn folder_name(name: &str) -> String {
    let replaced: String =
        name.chars()
            .map(|c| {
                if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') || c.is_control() {
                    '-'
                } else {
                    c
                }
            })
            .collect();
    let trimmed = replaced.trim_matches(|c: char| c.is_whitespace() || c == '.');
    // At most 200 bytes (a folder name may have 255, and " 2" may be added), whole characters.
    let mut name = String::new();
    for c in trimmed.chars() {
        if name.len() + c.len_utf8() > MAX_FOLDER_NAME {
            break;
        }
        name.push(c);
    }
    let name = name.trim_end_matches(|c: char| c.is_whitespace() || c == '.');
    if is_reserved_name(name) { format!("_{name}") } else { name.to_owned() }
}

const MAX_FOLDER_NAME: usize = 200;

/// Names Windows keeps for devices (`CON`, `NUL`, `COM1`, …), also with an extension.
pub fn is_reserved_name(name: &str) -> bool {
    let stem = name.split('.').next().unwrap_or_default().trim_end().to_uppercase();
    let numbered = |prefix: &str| {
        stem.strip_prefix(prefix).is_some_and(|n| {
            let mut chars = n.chars();
            matches!((chars.next(), chars.next()), (Some('0'..='9' | '¹' | '²' | '³'), None))
        })
    };
    matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$") || numbered("COM") || numbered("LPT")
}

/// Writes `bytes` to `path` and waits until they're on the disk.
pub fn write_durably(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    let mut file = fs::File::create(path)?;
    file.write_all(bytes)?;
    file.sync_all()
}

/// Renames a file or folder. Windows refuses while it, or any file in it, is open, which the virus scanner
/// does for a moment with each new file (a page just scanned), so there it's tried again for
/// up to about three seconds.
pub(crate) fn rename_patiently(from: &Path, to: &Path) -> std::io::Result<()> {
    let mut wait = std::time::Duration::from_millis(25);
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    loop {
        match fs::rename(from, to) {
            Err(e)
                if cfg!(windows)
                    && e.kind() == std::io::ErrorKind::PermissionDenied
                    && std::time::Instant::now() + wait < deadline =>
            {
                std::thread::sleep(wait);
                wait = (wait * 2).min(std::time::Duration::from_millis(400));
            }
            result => return result,
        }
    }
}

/// Syncs a folder's entries (a rename in it) to the disk where the system allows it.
fn sync_folder(folder: &Path) {
    #[cfg(unix)]
    if let Ok(dir) = fs::File::open(folder) {
        _ = dir.sync_all();
    }
    #[cfg(not(unix))]
    let _ = folder;
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::bin::FolderBin;
    use crate::geometry::{Quad, Rect};
    use crate::model::{Figure, FitMethod, FittedRect, Issue, IssueKind, PageCheck, Severity};

    pub(crate) struct Fixture {
        pub dir: tempfile::TempDir,
    }

    impl Fixture {
        pub fn new() -> Self {
            Self { dir: tempfile::tempdir().unwrap() }
        }
        pub fn bin(&self) -> Arc<dyn Bin> {
            Arc::new(FolderBin(self.dir.path().join("bin")))
        }
        pub fn binned(&self) -> Vec<String> {
            let mut names: Vec<String> = fs::read_dir(self.dir.path().join("bin"))
                .map(|d| d.map(|e| e.unwrap().file_name().to_string_lossy().into_owned()).collect())
                .unwrap_or_default();
            names.sort();
            names
        }
        /// A made-up "scan" file to add.
        pub fn scan(&self, name: &str) -> PathBuf {
            let path = self.dir.path().join(name);
            fs::write(&path, name).unwrap();
            path
        }
        pub fn open(&self, name: &str) -> DocumentSet {
            DocumentSet::open(&self.dir.path().join(name), TextLanguage::default(), self.bin()).unwrap()
        }
    }

    fn fi() -> TextLanguage {
        TextLanguage::parse("fi-FI").unwrap()
    }

    #[test]
    fn a_new_set_gets_a_manifest_named_after_its_folder() {
        let f = Fixture::new();
        let set = f.open("Kirjeet");
        assert_eq!(set.name(), "Kirjeet");
        assert_eq!(set.text_language().as_str(), "en");
        assert!(set.manifest_path().exists());
        assert!(set.pages_folder().is_dir());
        // No temporary files left behind.
        assert_eq!(fs::read_dir(set.folder()).unwrap().count(), 2);
    }

    #[test]
    fn pages_are_added_moved_and_removed() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let a = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        let b = set.add_page(&f.scan("b.PNG"), Transfer::Copy).unwrap();
        let c = set.add_page(&f.scan("c"), Transfer::Copy).unwrap();
        assert!(!f.dir.path().join("a.png").exists(), "a scan is moved in");
        assert!(f.dir.path().join("b.PNG").exists(), "an import is copied");
        assert!(set.page(b).unwrap().file_name.ends_with(".png"));
        assert!(set.page(c).unwrap().file_name.ends_with(".png"));
        assert_eq!(set.pages().iter().map(|p| p.id).collect::<Vec<_>>(), [a, b, c]);

        set.move_pages(&BTreeSet::from([2]), 0).unwrap();
        assert_eq!(set.pages().iter().map(|p| p.id).collect::<Vec<_>>(), [c, a, b]);
        set.move_pages(&BTreeSet::from([0, 1]), 3).unwrap();
        assert_eq!(set.pages().iter().map(|p| p.id).collect::<Vec<_>>(), [b, c, a]);
        assert_eq!(set.list_number(a), Some(3));

        let file = set.page(c).unwrap().file_name.clone();
        set.remove_page(c).unwrap();
        assert_eq!(f.binned(), [file], "the image went to the bin");
        let reopened = f.open("T");
        assert_eq!(reopened.pages().iter().map(|p| p.id).collect::<Vec<_>>(), [b, a]);
        assert!(matches!(set.remove_page(c), Err(Error::NoPage(_))));
    }

    #[test]
    fn a_rescan_forgets_what_was_read() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        set.update_page(id, |p| {
            p.check = Some(PageCheck::default());
            p.edited_text = Some("Korjattu".into());
        })
        .unwrap();
        let old = set.page(id).unwrap().file_name.clone();
        set.replace_image(id, &f.scan("uusi.png"), Transfer::Move).unwrap();
        let page = set.page(id).unwrap();
        assert_ne!(page.file_name, old);
        assert_eq!(page.image_version, 1);
        assert!(page.check.is_none() && page.edited_text.is_none());
        assert_eq!(f.binned(), [old]);
    }

    #[test]
    fn the_page_rectangle_is_kept_inside_the_scan_and_saved() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        let size = (1000, 1400);
        let wanted = PageRect { x: 0.1, y: 0.5, width: 0.4, height: 0.5, angle: 0.0 };
        set.update_page(id, |p| p.check = Some(PageCheck::default())).unwrap();
        assert!(set.set_crop(id, wanted, size).unwrap());
        assert!(set.page(id).unwrap().check.is_none(), "the old area's warnings go");
        let kept = set.page(id).unwrap().crop.unwrap();
        assert!((kept.x - 0.15).abs() < 1e-9 && (kept.width - 0.3).abs() < 1e-9, "{kept:?}");
        assert!(!set.set_crop(id, kept, size).unwrap(), "unchanged");
        assert_eq!(f.open("T").page(id).unwrap().crop, Some(kept));
        set.update_page(id, |p| p.fitted = Some(FittedRect { rect: PageRect::FULL, method: FitMethod::Whole }))
            .unwrap();
        set.reset_crop(id, size).unwrap();
        let page = set.page(id).unwrap();
        assert!(page.crop.is_none() && page.fitted.is_none(), "fitted again when read");
        set.set_crop(id, wanted, size).unwrap();
        set.replace_image(id, &f.scan("uusi.png"), Transfer::Move).unwrap();
        assert_eq!(set.page(id).unwrap().crop, None, "a rescan starts over");
    }

    #[test]
    fn image_areas_keep_their_place_on_the_scan_when_the_page_area_moves() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        let size = (1000, 1400);
        let whole = Quad::from_rect(Rect::new(0.6, 0.2, 0.3, 0.1));
        set.update_page(id, |p| p.figures = vec![Figure::new("kuva01", whole, FigureSource::User)]).unwrap();
        let near = |a: Rect, b: Rect| {
            (a.x - b.x).abs() < 1e-9
                && (a.y - b.y).abs() < 1e-9
                && (a.width - b.width).abs() < 1e-9
                && (a.height - b.height).abs() < 1e-9
        };
        // The page area now covers the scan's 0.1…0.7 across: the image area is cut at the right edge.
        set.set_crop(id, PageRect { x: 0.4, y: 0.5, width: 0.6, height: 1.0, angle: 0.0 }, size).unwrap();
        let figure = &set.page(id).unwrap().figures[0];
        assert!(near(figure.rect(), Rect::new(0.5 / 0.6, 0.2, 0.1 / 0.6, 0.1)), "{:?}", figure.rect());
        assert!(figure.on_scan.is_some(), "the cut-off part is remembered");
        // Back to the whole scan: the area is whole again where it was.
        set.set_crop(id, PageRect::FULL, size).unwrap();
        let figure = &set.page(id).unwrap().figures[0];
        assert!(near(figure.rect(), whole.bounding_box()), "{:?}", figure.rect());
        assert!(figure.on_scan.is_none());
        // A page area that leaves the image area out entirely keeps it where it was on the page.
        set.set_crop(id, PageRect { x: 0.25, y: 0.5, width: 0.5, height: 1.0, angle: 0.0 }, size).unwrap();
        let figure = &set.page(id).unwrap().figures[0];
        assert_eq!(figure.quad, whole);
        assert!(figure.on_scan.is_some());
        set.reset_crop(id, size).unwrap();
        let figure = &set.page(id).unwrap().figures[0];
        assert!(near(figure.rect(), whole.bounding_box()) && figure.on_scan.is_none());
        // Moving the page area moves the area the other way on the page, keeping it on the scan.
        set.set_crop(id, PageRect { x: 0.6, y: 0.5, width: 0.8, height: 1.0, angle: 0.0 }, size).unwrap();
        let figure = &set.page(id).unwrap().figures[0];
        assert!(near(figure.rect(), Rect::new(0.4 / 0.8, 0.2, 0.3 / 0.8, 0.1)), "{:?}", figure.rect());
        assert!(figure.on_scan.is_none());
        // Editing the area forgets the remembered place.
        set.set_crop(id, PageRect { x: 0.4, y: 0.5, width: 0.6, height: 1.0, angle: 0.0 }, size).unwrap();
        set.update_figure(id, "kuva01", Quad::from_rect(Rect::new(0.1, 0.1, 0.2, 0.2))).unwrap();
        assert!(set.page(id).unwrap().figures[0].on_scan.is_none());
    }

    #[test]
    fn rotating_turns_areas_and_keeps_edited_text() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        set.update_page(id, |p| {
            p.edited_text = Some("Käsin korjattu".into());
            p.check = Some(PageCheck::default());
            p.figures = vec![Figure::new("kuva01", Quad::from_rect(Rect::new(0.1, 0.2, 0.3, 0.1)), FigureSource::User)];
            p.crop = Some(PageRect { x: 0.25, y: 0.4, width: 0.3, height: 0.4, angle: 1.5 });
        })
        .unwrap();
        set.rotate(id, true, (1000, 1000), |from, to| fs::copy(from, to).map(drop)).unwrap();
        let page = set.page(id).unwrap();
        let crop = page.crop.unwrap();
        assert!((crop.x - 0.6).abs() < 1e-9 && (crop.width - 0.4).abs() < 1e-9, "{crop:?}");
        assert_eq!(page.edited_text.as_deref(), Some("Käsin korjattu"));
        assert!(page.check.is_none());
        assert!((page.figures[0].rect().x - 0.7).abs() < 1e-9);
        assert!(set.image_path(page).exists());
        assert_eq!(f.binned().len(), 1);
        // A failed turn changes nothing.
        let before = set.page(id).unwrap().clone();
        assert!(set.rotate(id, true, (1000, 1000), |_, _| Err(std::io::Error::other("no"))).is_err());
        assert_eq!(set.page(id).unwrap(), &before);
    }

    #[test]
    fn a_page_with_a_missing_image_is_kept_and_marked() {
        let f = Fixture::new();
        let folder = f.dir.path().join("T");
        fs::create_dir_all(folder.join("pages")).unwrap();
        fs::write(folder.join("pages/here.png"), "x").unwrap();
        let (here, gone) = (Uuid::new_v4(), Uuid::new_v4());
        let manifest = format!(
            r#"{{"formatVersion":1,"name":"T","createdAt":"2026-11-01T10:00:00Z","textLanguage":"fi","pages":[
              {{"id":"{here}","fileName":"here.png","addedAt":"2026-11-01T10:00:00Z"}},
              {{"id":"{gone}","fileName":"gone.png","addedAt":"2026-11-01T10:00:00Z","editedText":"tärkeä teksti"}},
              {{"id":"{}","fileName":"../muu.png","addedAt":"2026-11-01T10:00:00Z"}}
            ]}}"#,
            Uuid::new_v4()
        );
        fs::write(folder.join(MANIFEST_NAME), manifest).unwrap();
        let mut set = f.open("T");
        assert_eq!(
            set.pages().iter().map(|p| p.id).collect::<Vec<_>>(),
            [here, gone],
            "an unsafe file name is dropped"
        );
        assert_eq!(set.missing_images(), &BTreeSet::from([gone]));
        assert_eq!(set.page(gone).unwrap().edited_text.as_deref(), Some("tärkeä teksti"));
        // The file comes back (e.g. the drive is reconnected).
        fs::write(folder.join("pages/gone.png"), "x").unwrap();
        set.check_images();
        assert!(set.missing_images().is_empty());
    }

    #[test]
    fn ignored_words_are_saved() {
        let f = Fixture::new();
        let mut set = f.open("T");
        set.ignore_word("Virtasalo").unwrap();
        set.ignore_word("Virtasalo").unwrap();
        assert_eq!(f.open("T").ignored_words().iter().collect::<Vec<_>>(), ["Virtasalo"]);
    }

    #[test]
    fn language_details_and_dismissals_are_saved() {
        let f = Fixture::new();
        let mut set = f.open("T");
        set.set_text_language(fi()).unwrap();
        set.set_metadata(DocumentMetadata { author: "Tekijä".into(), ..Default::default() }).unwrap();
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        set.update_page(id, |p| {
            p.check = Some(PageCheck {
                issues: vec![Issue::new(Severity::Warning, IssueKind::Tilted).degrees(3)],
                paper_outline: None,
            })
        })
        .unwrap();
        set.set_issue_dismissed(id, 0, true).unwrap();
        let again = f.open("T");
        assert_eq!(again.text_language(), &fi());
        assert_eq!(again.metadata().author, "Tekijä");
        assert_eq!(again.export_metadata().title, "T");
        set.set_text_language(TextLanguage::detect()).unwrap();
        assert!(f.open("T").text_language().is_detect(), "detect is kept, not replaced by the default");
    }

    #[test]
    fn rename_moves_the_folder() {
        let f = Fixture::new();
        let mut set = f.open("Vanha");
        set.rename("Uusi: nimi").unwrap();
        assert_eq!(set.name(), "Uusi: nimi");
        assert_eq!(set.folder().file_name().unwrap(), "Uusi- nimi");
        assert!(!f.dir.path().join("Vanha").exists());
        assert_eq!(f.open("Uusi- nimi").name(), "Uusi: nimi");
        f.open("Toinen");
        assert!(matches!(set.rename("Toinen"), Err(Error::SetExists(_))));
        set.rename("uusi- NIMI").unwrap();
        assert_eq!(set.name(), "uusi- NIMI", "a change of case only is allowed");
    }

    #[test]
    fn deleting_an_image_tag_dismisses_a_detected_area_and_undo_brings_it_back() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        let area = Figure::new("kuva01", Quad::from_rect(Rect::new(0.2, 0.3, 0.5, 0.3)), FigureSource::Detected);
        set.update_page(id, |p| {
            p.figures = vec![area.clone()];
            p.edited_text = Some("Alku\n![Kuva](figure:kuva01)\nLoppu".into());
        })
        .unwrap();
        set.set_edited_text(id, Some("Alku\nLoppu".into())).unwrap();
        let page = set.page(id).unwrap();
        assert!(page.figures.is_empty());
        assert_eq!(page.dismissed_figures, std::slice::from_ref(&area));
        set.set_edited_text(id, Some("Alku\n![Kuva](figure:kuva01)\nLoppu".into())).unwrap();
        let page = set.page(id).unwrap();
        assert_eq!(page.figures, [area]);
        assert!(page.dismissed_figures.is_empty());
    }

    #[test]
    fn claudes_text_gets_figure_ids_and_replaces_only_unused_ai_figures() {
        let f = Fixture::new();
        let mut set = f.open("T");
        let id = set.add_page(&f.scan("a.png"), Transfer::Move).unwrap();
        let user = Figure::new("oma234", Quad::from_rect(Rect::new(0.0, 0.0, 0.1, 0.1)), FigureSource::User);
        let kept = Figure::new("vanha2", Quad::from_rect(Rect::new(0.5, 0.0, 0.1, 0.1)), FigureSource::Ai);
        let old = Figure::new("vanha3", Quad::from_rect(Rect::new(0.6, 0.0, 0.1, 0.1)), FigureSource::Ai);
        let same = Figure::new("tunn22", Quad::from_rect(Rect::new(0.2, 0.5, 0.4, 0.3)), FigureSource::Detected);
        let other = Figure::new("tunn33", Quad::from_rect(Rect::new(0.0, 0.9, 0.1, 0.1)), FigureSource::Detected);
        set.update_page(id, |p| {
            p.figures = vec![user, kept, old, same, other];
            p.edited_text = Some("Teksti\n![Vanha](figure:vanha2)".into());
            p.typed = true;
        })
        .unwrap();
        let found = [FoundFigure { number: 1, description: " Talo ".into(), rect: Rect::new(0.2, 0.5, 0.4, 0.32) }];
        set.use_transcription(id, "Hyvä päivä\n![Talo](figure:1)\n![Vanha](figure:vanha2)\n![Muu](figure:7)", &found)
            .unwrap();
        let page = set.page(id).unwrap();
        let new = page.figures.iter().find(|f| f.source == FigureSource::Ai && f.id != "vanha2").unwrap();
        assert_eq!(new.caption.as_deref(), Some("Talo"));
        assert_eq!(
            page.text(),
            format!("Hyvä päivä\n![Talo](figure:{})\n![Vanha](figure:vanha2)\n![Muu](figure:7)", new.id)
        );
        assert!(!page.typed, "Claude's text isn't typed");
        let ids: Vec<&str> = page.figures.iter().map(|f| f.id.as_str()).collect();
        assert_eq!(ids, ["oma234", "vanha2", new.id.as_str(), "tunn33"]);
    }

    #[test]
    fn saving_after_the_folder_is_gone_does_nothing() {
        let f = Fixture::new();
        let set = f.open("T");
        fs::remove_dir_all(set.folder()).unwrap();
        set.save().unwrap();
        assert!(!set.folder().exists());
    }

    #[test]
    fn folder_names() {
        assert_eq!(folder_name("Kirjeet 1950/51: osa 2"), "Kirjeet 1950-51- osa 2");
        assert_eq!(folder_name("  .piilo. "), "piilo");
        assert_eq!(folder_name("a*b?c\"d<e>f|g\\h"), "a-b-c-d-e-f-g-h");
        assert_eq!(folder_name("con"), "_con");
        assert_eq!(folder_name("COM1.txt"), "_COM1.txt");
        assert_eq!(folder_name("Console"), "Console");
        let long = folder_name(&"ä".repeat(300));
        assert!(long.len() <= 200 && long.chars().all(|c| c == 'ä'));
        assert!(is_plain_file_name("a.png"));
        for bad in ["", ".", "..", "../a.png", "a/b.png", "a\\b.png", "C:a.png"] {
            assert!(!is_plain_file_name(bad), "{bad:?}");
        }
    }
}
