//! The library: a root folder (by default `LIBRARY_FOLDER` in the user's Documents folder) in which
//! every subfolder is one document set.

use std::cmp::Ordering;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use jiff::Timestamp;

use crate::bin::Bin;
use crate::error::{Error, IoContext, Result};
use crate::language::TextLanguage;
use crate::manifest::{MANIFEST_NAME, SetManifest};
use crate::set::{DocumentSet, folder_name};
use uuid::Uuid;

#[derive(Debug)]
pub struct Library {
    root: PathBuf,
    sets: Vec<DocumentSet>,
    /// Folders that couldn't be opened as sets, with why. Their files are left untouched.
    unreadable: Vec<(String, Error)>,
    bin: Arc<dyn Bin>,
}

/// The library's folder name: the Swift version's too. Its sets there have manifests without
/// a format version, which aren't read: they're left untouched and not listed.
pub const LIBRARY_FOLDER: &str = "Scanman";

impl Library {
    /// Opens the library in `root`, making the folder if needed.
    pub fn open(root: &Path, bin: Arc<dyn Bin>) -> Result<Self> {
        remove_incoming(root);
        let mut library = Self { root: root.to_owned(), sets: Vec::new(), unreadable: Vec::new(), bin };
        library.reload()?;
        Ok(library)
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    /// The sets, by name in natural order ("Kirjeet 2" before "Kirjeet 10").
    pub fn sets(&self) -> &[DocumentSet] {
        &self.sets
    }

    pub fn set_mut(&mut self, folder: &Path) -> Option<&mut DocumentSet> {
        self.sets.iter_mut().find(|s| s.folder() == folder)
    }

    /// The set with lasting id `id`.
    pub fn set_by_id(&self, id: Uuid) -> Option<&DocumentSet> {
        self.sets.iter().find(|s| s.id() == id)
    }

    pub fn set_by_id_mut(&mut self, id: Uuid) -> Option<&mut DocumentSet> {
        self.sets.iter_mut().find(|s| s.id() == id)
    }

    pub fn unreadable(&self) -> &[(String, Error)] {
        &self.unreadable
    }

    /// Reads the sets again from disk. A folder without a manifest becomes a new set.
    pub fn reload(&mut self) -> Result<()> {
        fs::create_dir_all(&self.root).at(&self.root)?;
        self.sets.clear();
        self.unreadable.clear();
        let mut folders: Vec<PathBuf> = fs::read_dir(&self.root)
            .at(&self.root)?
            .filter_map(|e| e.ok())
            .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()) && !e.file_name().to_string_lossy().starts_with('.'))
            .map(|e| e.path())
            .collect();
        folders.sort();
        for folder in folders {
            match DocumentSet::open(&folder, TextLanguage::default(), self.bin.clone()) {
                Ok(mut set) => {
                    // A folder copied in the file manager has its original's id: give it its own.
                    if self.sets.iter().any(|s| s.id() == set.id())
                        && let Err(e) = set.new_id()
                    {
                        self.unreadable.push((folder.file_name().unwrap().to_string_lossy().into_owned(), e));
                        continue;
                    }
                    self.sets.push(set)
                }
                Err(e) => self.unreadable.push((folder.file_name().unwrap().to_string_lossy().into_owned(), e)),
            }
        }
        self.sort();
        Ok(())
    }

    /// Makes a new set. Its folder is a folder-safe version of the name, numbered if taken
    /// ("Kirjeet 2"); the set keeps the typed name unless the folder had to get a number.
    pub fn create_set(&mut self, name: &str, language: TextLanguage, untitled: &str) -> Result<&mut DocumentSet> {
        let (folder, shown) = self.free_folder(name, untitled);
        let mut set = DocumentSet::open(&folder, language, self.bin.clone())?;
        set.rename(&shown)?;
        Ok(self.add(set))
    }

    /// The folder for a new set called `name` (`untitled` when that gives no name), numbered if
    /// taken, and the name the set then shows.
    fn free_folder(&self, name: &str, untitled: &str) -> (PathBuf, String) {
        let mut base = folder_name(name);
        if base.is_empty() {
            base = folder_name(untitled);
        }
        let mut folder = self.root.join(&base);
        let mut n = 2;
        while folder.exists() {
            folder = self.root.join(format!("{base} {n}"));
            n += 1;
        }
        let own = folder.file_name().unwrap().to_string_lossy().into_owned();
        let shown = if name.trim().is_empty() || own != base { own } else { name.trim().to_owned() };
        (folder, shown)
    }

    fn add(&mut self, set: DocumentSet) -> &mut DocumentSet {
        let folder = set.folder().to_owned();
        self.sets.push(set);
        self.sort();
        self.set_mut(&folder).expect("just added")
    }

    /// A new folder's path for unpacking a document file: in the library, so it's then only
    /// renamed, but not one of its sets.
    pub fn incoming_folder(&self) -> PathBuf {
        self.root.join(format!("{INCOMING}{}", Uuid::new_v4().simple()))
    }

    /// Takes in the document file unpacked in `incoming`, last changed at `changed`, as a set
    /// named as `create_set` names them. A set with the same id goes to the bin first.
    pub fn add_from_file(
        &mut self,
        incoming: &Path,
        changed: Option<Timestamp>,
        untitled: &str,
    ) -> Result<&mut DocumentSet> {
        let manifest = incoming.join(MANIFEST_NAME);
        let new = SetManifest::from_json(&fs::read_to_string(&manifest).at(&manifest)?, &manifest)?;
        let old = self.set_by_id(new.id).map(|s| (s.folder().to_owned(), s.manifest().clone()));
        if let Some((folder, _)) = &old {
            self.discard_set(folder)?;
        }
        let (_, shown) = self.free_folder(&new.name, untitled);
        let set = DocumentSet::from_file(incoming, &shown, old.as_ref().map(|(_, m)| m), changed, self.bin.clone())?;
        Ok(self.add(set))
    }

    /// Moves a set's folder to the bin (recoverable there).
    pub fn discard_set(&mut self, folder: &Path) -> Result<()> {
        self.bin.discard(folder)?;
        self.sets.retain(|s| s.folder() != folder);
        Ok(())
    }

    /// Renames a set (and its folder), keeping the list in order.
    pub fn rename_set(&mut self, folder: &Path, name: &str) -> Result<()> {
        if let Some(set) = self.set_mut(folder) {
            set.rename(name)?;
        }
        self.sort();
        Ok(())
    }

    fn sort(&mut self) {
        self.sets.sort_by(|a, b| natural_cmp(a.name(), b.name()));
    }
}

/// How the folders of document files being unpacked start: hidden, so they aren't sets.
const INCOMING: &str = ".incoming-";

/// Removes what was left of document files when the application ended while unpacking them.
fn remove_incoming(root: &Path) {
    for entry in fs::read_dir(root).into_iter().flatten().flatten() {
        if entry.file_name().to_string_lossy().starts_with(INCOMING) && entry.file_type().is_ok_and(|t| t.is_dir()) {
            _ = fs::remove_dir_all(entry.path());
        }
    }
}

/// Compares as people sort names: case-insensitively, and runs of digits by their value.
pub fn natural_cmp(a: &str, b: &str) -> Ordering {
    let (mut x, mut y) = (a.chars().peekable(), b.chars().peekable());
    loop {
        match (x.peek().copied(), y.peek().copied()) {
            (None, None) => return a.cmp(b),
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(c), Some(d)) if c.is_ascii_digit() && d.is_ascii_digit() => {
                let take = |it: &mut std::iter::Peekable<std::str::Chars>| {
                    let mut digits = String::new();
                    while let Some(c) = it.peek().copied().filter(char::is_ascii_digit) {
                        digits.push(c);
                        it.next();
                    }
                    digits
                };
                let (m, n) = (take(&mut x), take(&mut y));
                let (m, n) = (m.trim_start_matches('0'), n.trim_start_matches('0'));
                let order = m.len().cmp(&n.len()).then_with(|| m.cmp(n));
                if order != Ordering::Equal {
                    return order;
                }
            }
            (Some(c), Some(d)) => {
                let order = letter_key(c).cmp(&letter_key(d));
                if order != Ordering::Equal {
                    return order;
                }
                x.next();
                y.next();
            }
        }
    }
}

/// A letter's place in the order: case-insensitive, with å, ä and ö after z as in the Finnish
/// and Swedish alphabets (æ and ø with ä and ö).
fn letter_key(c: char) -> (char, u8) {
    let lower = c.to_lowercase().next().unwrap_or(c);
    match lower {
        'å' => ('z', 1),
        'ä' | 'æ' => ('z', 2),
        'ö' | 'ø' => ('z', 3),
        other => (other, 0),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bin::FolderBin;

    fn library() -> (tempfile::TempDir, Library) {
        let dir = tempfile::tempdir().unwrap();
        let bin: Arc<dyn Bin> = Arc::new(FolderBin(dir.path().join("bin")));
        let library = Library::open(&dir.path().join("Scanman"), bin).unwrap();
        (dir, library)
    }

    fn names(library: &Library) -> Vec<&str> {
        library.sets().iter().map(DocumentSet::name).collect()
    }

    #[test]
    fn sets_are_made_with_safe_unique_folders() {
        let (_dir, mut library) = library();
        let fi = TextLanguage::parse("fi").unwrap();
        let a = library.create_set("Kirjeet 1950/51", fi.clone(), "Nimetön").unwrap();
        assert_eq!(a.name(), "Kirjeet 1950/51", "the typed name is kept");
        assert_eq!(a.folder().file_name().unwrap(), "Kirjeet 1950-51");
        assert_eq!(a.text_language(), &fi);
        let b = library.create_set("Kirjeet 1950-51", fi.clone(), "Nimetön").unwrap();
        assert_eq!(b.name(), "Kirjeet 1950-51 2", "numbered: named after its folder");
        let c = library.create_set("  ", fi, "Nimetön").unwrap();
        assert_eq!(c.name(), "Nimetön");
        assert_eq!(names(&library), ["Kirjeet 1950-51 2", "Kirjeet 1950/51", "Nimetön"]);
    }

    #[test]
    fn reload_reads_the_sets_and_reports_broken_ones() {
        let (_dir, mut library) = library();
        library.create_set("Valokuvat", TextLanguage::default(), "U").unwrap();
        fs::create_dir(library.root().join("Uusi kansio")).unwrap();
        fs::create_dir(library.root().join(".piilotettu")).unwrap();
        fs::create_dir(library.root().join("Rikki")).unwrap();
        fs::write(library.root().join("Rikki/scanman.json"), "{ ei jsonia").unwrap();
        fs::write(library.root().join("tiedosto.txt"), "x").unwrap();
        library.reload().unwrap();
        assert_eq!(names(&library), ["Uusi kansio", "Valokuvat"]);
        assert_eq!(library.unreadable().len(), 1);
        assert_eq!(library.unreadable()[0].0, "Rikki");
        assert_eq!(fs::read_to_string(library.root().join("Rikki/scanman.json")).unwrap(), "{ ei jsonia", "untouched");
    }

    #[test]
    fn the_swift_versions_sets_are_left_alone() {
        let (_dir, mut library) = library();
        let old = library.root().join("Kirjeet");
        fs::create_dir_all(old.join("pages")).unwrap();
        let manifest =
            r#"{"version":1,"name":"Kirjeet","createdAt":"2026-11-01T10:00:00Z","ocrLanguage":"fi-FI","pages":[]}"#;
        fs::write(old.join("scanman.json"), manifest).unwrap();
        library.reload().unwrap();
        assert!(library.sets().is_empty(), "not listed");
        let new = library.create_set("Kirjeet", TextLanguage::default(), "U").unwrap().folder().to_owned();
        assert_eq!(new.file_name().unwrap(), "Kirjeet 2", "its folder isn't reused");
        assert!(library.rename_set(&new, "Kirjeet").is_err(), "nor renamed into");
        library.reload().unwrap();
        assert_eq!(fs::read_to_string(old.join("scanman.json")).unwrap(), manifest, "untouched");
        assert_eq!(fs::read_dir(&old).unwrap().count(), 2);
    }

    #[test]
    fn a_set_is_discarded_to_the_bin_and_renamed_in_order() {
        let (dir, mut library) = library();
        let a = library.create_set("B-kirjeet", TextLanguage::default(), "U").unwrap().folder().to_owned();
        library.create_set("C-kortit", TextLanguage::default(), "U").unwrap();
        library.rename_set(&a, "D-kirjeet").unwrap();
        assert_eq!(names(&library), ["C-kortit", "D-kirjeet"]);
        let d = library.root().join("D-kirjeet");
        library.discard_set(&d).unwrap();
        assert_eq!(names(&library), ["C-kortit"]);
        assert!(dir.path().join("bin/D-kirjeet/scanman.json").exists());
    }

    #[test]
    fn a_copied_set_folder_gets_its_own_id() {
        let (_dir, mut library) = library();
        let a = library.create_set("Kirjeet", TextLanguage::default(), "U").unwrap();
        let (id, folder) = (a.id(), a.folder().to_owned());
        let copy = library.root().join("Kirjeet kopio");
        fs::create_dir(&copy).unwrap();
        fs::copy(folder.join("scanman.json"), copy.join("scanman.json")).unwrap();
        library.reload().unwrap();
        let ids: std::collections::HashSet<Uuid> = library.sets().iter().map(DocumentSet::id).collect();
        assert_eq!(ids.len(), 2);
        assert_eq!(library.set_by_id(id).unwrap().folder(), folder, "the original keeps its id");
    }

    /// `set` with a page, written to a file and unpacked again for `library`, changed by
    /// `change` on the way as if by someone else.
    fn received(library: &Library, id: Uuid, change: impl FnOnce(&mut SetManifest, &Path)) -> PathBuf {
        let set = library.set_by_id(id).unwrap();
        let file = library.root().join("jaettu.scanman");
        crate::document_file::write(set.manifest(), set.folder(), set.changed(), &file).unwrap();
        let incoming = library.incoming_folder();
        let mut document = crate::DocumentFile::open(&file).unwrap();
        document.unpack(&incoming).unwrap();
        let mut manifest = document.manifest().clone();
        change(&mut manifest, &incoming.join("pages"));
        fs::write(incoming.join(MANIFEST_NAME), manifest.to_json()).unwrap();
        incoming
    }

    fn with_page(library: &mut Library) -> (Uuid, Uuid) {
        let image = library.root().join("kuva.png");
        fs::write(&image, "kuva").unwrap();
        let set = library.create_set("Kirjeet", TextLanguage::default(), "U").unwrap();
        let page = set.add_page(&image, crate::set::Transfer::Move).unwrap();
        (set.id(), page)
    }

    #[test]
    fn a_returned_document_takes_the_place_of_its_old_version() {
        let (dir, mut library) = library();
        let (id, page) = with_page(&mut library);
        library.create_set("Kortit", TextLanguage::default(), "U").unwrap();
        let changed: Timestamp = "2026-12-01T12:00:00Z".parse().unwrap();
        // Its page turned by the other person: another image, the same version as here.
        let incoming = received(&library, id, |m, pages| {
            let new = format!("{}.png", Uuid::new_v4());
            fs::rename(pages.join(&m.pages[0].file_name), pages.join(&new)).unwrap();
            m.pages[0].file_name = new;
            m.pages[0].edited_text = Some("Korjattu".into());
        });
        let set = library.add_from_file(&incoming, Some(changed), "U").unwrap();
        assert_eq!((set.id(), set.name()), (id, "Kirjeet"));
        assert_eq!(set.folder().file_name().unwrap(), "Kirjeet", "not numbered");
        assert_eq!(set.page(page).unwrap().text(), "Korjattu");
        assert_eq!(set.page(page).unwrap().image_version, 1, "the old image isn't shown for it");
        assert_eq!(set.changed(), Some(changed));
        assert!(!set.is_image_missing(page));
        assert_eq!(names(&library), ["Kirjeet", "Kortit"]);
        assert!(!incoming.exists());
        assert!(dir.path().join("bin/Kirjeet/scanman.json").exists(), "the old one can be got back");
        // The same image: its version stays.
        let incoming = received(&library, id, |m, _| m.pages[0].image_version = 0);
        assert_eq!(library.add_from_file(&incoming, None, "U").unwrap().page(page).unwrap().image_version, 1);
    }

    #[test]
    fn another_document_of_the_same_name_is_numbered() {
        let (_dir, mut library) = library();
        let (id, _) = with_page(&mut library);
        let incoming = received(&library, id, |m, _| m.id = Uuid::new_v4());
        assert_eq!(library.add_from_file(&incoming, None, "U").unwrap().name(), "Kirjeet 2");
        let incoming = received(&library, id, |m, _| (m.id, m.name) = (Uuid::new_v4(), "../..".into()));
        let set = library.add_from_file(&incoming, None, "U").unwrap();
        let folder = set.folder().to_owned();
        assert_eq!(folder.parent().unwrap(), library.root(), "a name is never a path");
    }

    #[test]
    fn half_unpacked_documents_are_removed_at_the_next_start() {
        let (dir, library) = library();
        let incoming = library.incoming_folder();
        fs::create_dir(&incoming).unwrap();
        let library = Library::open(library.root(), Arc::new(FolderBin(dir.path().join("bin")))).unwrap();
        assert!(!incoming.exists() && library.sets().is_empty() && library.unreadable().is_empty());
    }

    #[test]
    fn natural_order() {
        let mut v = vec!["kirjeet 10", "Kirjeet 2", "kirjeet 1", "Albumi", "älä", "Kirjeet 02b"];
        v.sort_by(|a, b| natural_cmp(a, b));
        assert_eq!(v, ["Albumi", "kirjeet 1", "Kirjeet 2", "Kirjeet 02b", "kirjeet 10", "älä"]);
        let mut nordic = vec!["Örkki", "Äiti", "Åbo", "Zeta"];
        nordic.sort_by(|a, b| natural_cmp(a, b));
        assert_eq!(nordic, ["Zeta", "Åbo", "Äiti", "Örkki"]);
    }
}
