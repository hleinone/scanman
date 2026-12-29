//! A document as one file (`.scanman`), to hand to someone who goes on editing it: a ZIP with
//! the set's manifest and its page images as they are, nothing compressed (the images already
//! are).
//!
//! Such a file comes from someone else, so nothing in it is trusted when it's opened: only the
//! manifest and the images it names are taken, under names checked here, never a path from the
//! ZIP; what's written can't be more than the file's own size; and a manifest with impossible
//! contents is refused. Whether the images are images is for the caller to check.

use std::collections::HashSet;
use std::fs::{self, File};
use std::io::{self, BufReader, BufWriter, Read, Write};
use std::path::{Path, PathBuf};

use jiff::Timestamp;
use serde::{Deserialize, Serialize};
use uuid::Uuid;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipArchive, ZipWriter};

use crate::error::{Error, IoContext, Result};
use crate::geometry::{PageRect, Quad, Rect};
use crate::manifest::{MANIFEST_NAME, SetManifest};
use crate::model::Page;
use crate::set::{PAGES_FOLDER, rename_patiently, write_durably};

/// The file name extension of document files.
pub const EXTENSION: &str = "scanman";

/// Next to the manifest in the file: what the manifest itself doesn't say.
const ABOUT_NAME: &str = "about.json";

/// Far more than any manifest needs (one of a few hundred pages takes a few megabytes).
const MAX_MANIFEST: u64 = 256 * 1024 * 1024;

/// The kinds of image files a page can have.
const IMAGES: &[&str] = &["png", "jpg", "jpeg", "tif", "tiff"];

#[derive(Default, Serialize, Deserialize)]
struct About {
    /// When the document was last changed.
    changed: Option<Timestamp>,
}

/// Whether `path` is named as a document file.
pub fn is_document_file(path: &Path) -> bool {
    path.extension().is_some_and(|e| e.eq_ignore_ascii_case(EXTENSION))
}

/// Writes the set of `manifest` in `folder`, last changed at `changed`, as the file `to`,
/// replacing one there only once the new one is whole. Pages whose image is missing go without.
pub fn write(manifest: &SetManifest, folder: &Path, changed: Option<Timestamp>, to: &Path) -> Result<()> {
    // A short name of its own: the document's may already be as long as names can be.
    let temporary = to.with_file_name(format!(".{}.tmp", Uuid::new_v4().simple()));
    write_to(manifest, folder, changed, &temporary)
        .and_then(|()| rename_patiently(&temporary, to).at(to))
        .inspect_err(|_| _ = fs::remove_file(&temporary))
}

fn write_to(manifest: &SetManifest, folder: &Path, changed: Option<Timestamp>, to: &Path) -> Result<()> {
    let failed = |e: zip::result::ZipError| Error::Io { path: to.to_owned(), source: io::Error::other(e) };
    let mut manifest = manifest.clone();
    let mut images = Vec::new();
    for page in &mut manifest.pages {
        let image = folder.join(PAGES_FOLDER).join(&page.file_name);
        if !is_image_name(&page.file_name) {
            page.file_name = format!("{}.{}", Uuid::new_v4(), extension(&page.file_name));
        }
        if image.exists() {
            images.push((image, page.file_name.clone()));
        }
    }
    let stored = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
    let mut zip = ZipWriter::new(BufWriter::new(File::create(to).at(to)?));
    let about = serde_json::to_vec(&About { changed }).expect("a time always serializes");
    for (name, bytes) in [(MANIFEST_NAME, manifest.to_json().into_bytes()), (ABOUT_NAME, about)] {
        zip.start_file(name, stored).map_err(failed)?;
        zip.write_all(&bytes).at(to)?;
    }
    for (image, name) in images {
        let mut file = File::open(&image).at(&image)?;
        zip.start_file(format!("{PAGES_FOLDER}/{name}"), stored.large_file(true)).map_err(failed)?;
        io::copy(&mut file, &mut zip).at(&image)?;
    }
    let file = zip.finish().map_err(failed)?.into_inner().map_err(|e| e.into_error()).at(to)?;
    file.sync_all().at(to)
}

/// A document file opened for reading: its manifest is read and checked, its images aren't
/// yet.
pub struct DocumentFile {
    path: PathBuf,
    archive: ZipArchive<BufReader<File>>,
    manifest: SetManifest,
    changed: Option<Timestamp>,
    /// The file's size: all that's taken from it can't be more.
    size: u64,
}

impl DocumentFile {
    pub fn open(path: &Path) -> Result<Self> {
        let file = File::open(path).at(path)?;
        let size = file.metadata().at(path)?.len();
        let mut archive = ZipArchive::new(BufReader::new(file)).map_err(|e| invalid(path, e))?;
        let json = read(&mut archive, MANIFEST_NAME, path)?
            .ok_or_else(|| invalid(path, format!("there's no {MANIFEST_NAME} in it")))?;
        let json = String::from_utf8(json).map_err(|e| invalid(path, e))?;
        let manifest = SetManifest::from_json(&json, path)?;
        check(&manifest).map_err(|e| invalid(path, e))?;
        let about: About = read(&mut archive, ABOUT_NAME, path)?
            .and_then(|json| serde_json::from_slice(&json).ok())
            .unwrap_or_default();
        Ok(Self { path: path.to_owned(), archive, manifest, changed: about.changed, size })
    }

    pub fn manifest(&self) -> &SetManifest {
        &self.manifest
    }

    /// When the document was last changed, as the file says.
    pub fn changed(&self) -> Option<Timestamp> {
        self.changed
    }

    /// Makes it a document of its own: with a new id and new pages' ids.
    pub fn make_copy(&mut self) {
        self.manifest.id = Uuid::new_v4();
        let ids: std::collections::HashMap<Uuid, Uuid> =
            self.manifest.pages.iter().map(|p| (p.id, Uuid::new_v4())).collect();
        for page in &mut self.manifest.pages {
            page.id = ids[&page.id];
            if let Some(setting) = &mut page.break_before {
                setting.after = ids.get(&setting.after).copied().unwrap_or(setting.after);
            }
        }
    }

    /// Writes the document into the new folder `folder`, as a set's folder. An image that isn't
    /// in the file is left missing.
    pub fn unpack(&mut self, folder: &Path) -> Result<()> {
        let pages = folder.join(PAGES_FOLDER);
        fs::create_dir_all(&pages).at(&pages)?;
        let mut left = self.size;
        for page in &self.manifest.pages {
            let name = format!("{PAGES_FOLDER}/{}", page.file_name);
            let Some(entry) = entry(&mut self.archive, &name, &self.path)? else { continue };
            let target = pages.join(&page.file_name);
            let mut file = File::create_new(&target).at(&target)?;
            // One byte more than may be left shows that there's too much.
            let mut entry = entry.take(left + 1);
            let mut buffer = vec![0; 256 * 1024];
            loop {
                let n = entry.read(&mut buffer).map_err(|e| invalid(&self.path, e))?;
                if n == 0 {
                    break;
                }
                left =
                    left.checked_sub(n as u64).ok_or_else(|| invalid(&self.path, "its images overlap in the file"))?;
                file.write_all(&buffer[..n]).at(&target)?;
            }
            file.sync_all().at(&target)?;
        }
        let path = folder.join(MANIFEST_NAME);
        write_durably(&path, self.manifest.to_json().as_bytes()).at(&path)
    }
}

fn invalid(path: &Path, why: impl ToString) -> Error {
    Error::DocumentFile { path: path.to_owned(), message: why.to_string() }
}

/// File `name` in the ZIP, if it's there; it has to be stored as it is, as `write` does.
fn entry<'a>(
    archive: &'a mut ZipArchive<BufReader<File>>,
    name: &str,
    path: &Path,
) -> Result<Option<impl Read + use<'a>>> {
    match archive.by_name(name) {
        Ok(file) if file.compression() != CompressionMethod::Stored => {
            Err(invalid(path, format!("{name} is compressed")))
        }
        Ok(file) => Ok(Some(file)),
        Err(zip::result::ZipError::FileNotFound) => Ok(None),
        Err(e) => Err(invalid(path, e)),
    }
}

fn read(archive: &mut ZipArchive<BufReader<File>>, name: &str, path: &Path) -> Result<Option<Vec<u8>>> {
    let Some(entry) = entry(archive, name, path)? else { return Ok(None) };
    let mut bytes = Vec::new();
    entry.take(MAX_MANIFEST + 1).read_to_end(&mut bytes).map_err(|e| invalid(path, e))?;
    if bytes.len() as u64 > MAX_MANIFEST {
        return Err(invalid(path, format!("{name} is too long")));
    }
    Ok(Some(bytes))
}

/// An image name as sets give them: a UUID and an image's extension. No such name is a path, a
/// device or a program on any system.
fn is_image_name(name: &str) -> bool {
    name.split_once('.').is_some_and(|(stem, ext)| {
        stem.len() == 36 && Uuid::try_parse(stem).is_ok() && IMAGES.contains(&ext.to_lowercase().as_str())
    })
}

/// The extension of image `name`, or `png` when it isn't an image's.
fn extension(name: &str) -> String {
    let ext = name.rsplit('.').next().unwrap_or_default().to_lowercase();
    if IMAGES.contains(&ext.as_str()) { ext } else { "png".into() }
}

/// Whether a manifest from elsewhere can be used: its pages are told apart, their images have
/// names of images, and everything on them is about where their page is (an area a thousand
/// pages wide would take all memory to cut out).
fn check(manifest: &SetManifest) -> Result<(), String> {
    let mut ids = HashSet::new();
    let mut names = HashSet::new();
    for (i, page) in manifest.pages.iter().enumerate() {
        let wrong = |what: &str| Err(format!("page {}: {what}", i + 1));
        if !is_image_name(&page.file_name) {
            return wrong("not a name of an image");
        }
        if !ids.insert(page.id) || !names.insert(page.file_name.to_lowercase()) {
            return wrong("the same as another page");
        }
        if !is_placed(page) {
            return wrong("something on it is far off the page");
        }
    }
    Ok(())
}

fn is_placed(page: &Page) -> bool {
    let within = |v: f64, most: f64| (-most..=most).contains(&v);
    let area = |r: &PageRect| {
        within(r.x, 2.0)
            && within(r.y, 2.0)
            && within(r.angle, 360.0)
            && [r.width, r.height].iter().all(|s| (0.0..=2.0).contains(s))
    };
    let quad = |q: &Quad, most| q.points().iter().all(|p| within(p.x, most) && within(p.y, most));
    let line = |r: &Rect| [r.x, r.y, r.width, r.height].iter().all(|v| within(*v, 10.0));
    page.crop.iter().chain(page.fitted.iter().map(|f| &f.rect)).all(area)
        && page
            .figures
            .iter()
            .chain(&page.dismissed_figures)
            .all(|f| quad(&f.quad, 2.0) && f.on_scan.is_none_or(|q| quad(&q, 10.0)))
        && page.ocr_lines.iter().flatten().all(|l| line(&l.bbox))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::language::TextLanguage;
    use crate::model::{BreakSetting, Figure, FigureSource};

    /// A set's folder with two pages, and its manifest.
    fn set(dir: &Path) -> (PathBuf, SetManifest) {
        let folder = dir.join("Kirjeet");
        fs::create_dir_all(folder.join(PAGES_FOLDER)).unwrap();
        let mut manifest = SetManifest::new("Kirjeet", TextLanguage::parse("fi").unwrap());
        for n in 0..2u8 {
            let mut page = Page::new(format!("{}.png", Uuid::new_v4()));
            page.edited_text = Some(format!("Sivu {n}"));
            fs::write(folder.join(PAGES_FOLDER).join(&page.file_name), vec![n; 5000]).unwrap();
            manifest.pages.push(page);
        }
        let after = manifest.pages[0].id;
        manifest.pages[1].break_before = Some(BreakSetting { continues: true, after });
        (folder, manifest)
    }

    /// A ZIP with `entries`, each compressed or not.
    fn zip(path: &Path, entries: &[(&str, &[u8])]) {
        let mut zip = ZipWriter::new(File::create(path).unwrap());
        for (name, bytes) in entries {
            let options = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
            zip.start_file(*name, options).unwrap();
            zip.write_all(bytes).unwrap();
        }
        zip.finish().unwrap();
    }

    fn refused(path: &Path) -> String {
        match DocumentFile::open(path) {
            Err(Error::DocumentFile { message, .. }) => message,
            Err(e) => panic!("another error: {e}"),
            Ok(_) => panic!("opened"),
        }
    }

    #[test]
    fn a_document_goes_through_a_file_unchanged() {
        let dir = tempfile::tempdir().unwrap();
        let (folder, manifest) = set(dir.path());
        let file = dir.path().join("Kirjeet.scanman");
        fs::write(&file, "an earlier one").unwrap();
        let changed: Timestamp = "2026-12-28T10:00:00Z".parse().unwrap();
        write(&manifest, &folder, Some(changed), &file).unwrap();
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 2, "nothing left besides the folder and the file");

        let mut document = DocumentFile::open(&file).unwrap();
        assert_eq!(document.manifest(), &manifest);
        assert_eq!(document.changed(), Some(changed));
        let out = dir.path().join("out");
        document.unpack(&out).unwrap();
        assert_eq!(
            SetManifest::from_json(&fs::read_to_string(out.join(MANIFEST_NAME)).unwrap(), &out).unwrap(),
            manifest
        );
        for page in &manifest.pages {
            let image = |folder: &Path| fs::read(folder.join(PAGES_FOLDER).join(&page.file_name)).unwrap();
            assert_eq!(image(&out), image(&folder));
        }
    }

    #[test]
    fn a_missing_image_stays_missing_and_an_odd_name_becomes_a_usual_one() {
        let dir = tempfile::tempdir().unwrap();
        let (folder, mut manifest) = set(dir.path());
        let pages = folder.join(PAGES_FOLDER);
        fs::remove_file(pages.join(&manifest.pages[0].file_name)).unwrap();
        fs::rename(pages.join(&manifest.pages[1].file_name), pages.join("oma kuva.JPG")).unwrap();
        manifest.pages[1].file_name = "oma kuva.JPG".into();
        let file = dir.path().join("a.scanman");
        write(&manifest, &folder, None, &file).unwrap();
        let mut document = DocumentFile::open(&file).unwrap();
        let out = dir.path().join("out");
        document.unpack(&out).unwrap();
        let name = &document.manifest().pages[1].file_name;
        assert!(is_image_name(name) && name.ends_with(".jpg"), "{name}");
        let files: Vec<_> = fs::read_dir(out.join(PAGES_FOLDER)).unwrap().map(|e| e.unwrap().file_name()).collect();
        assert_eq!(files, [name.as_str()]);
    }

    #[test]
    fn a_copy_has_ids_of_its_own_and_keeps_its_breaks() {
        let dir = tempfile::tempdir().unwrap();
        let (folder, manifest) = set(dir.path());
        let file = dir.path().join("a.scanman");
        write(&manifest, &folder, None, &file).unwrap();
        let mut document = DocumentFile::open(&file).unwrap();
        document.make_copy();
        let copy = document.manifest();
        assert_ne!(copy.id, manifest.id);
        assert!(copy.pages.iter().all(|p| manifest.pages.iter().all(|q| q.id != p.id)));
        assert_eq!(copy.pages[1].break_before.unwrap().after, copy.pages[0].id);
    }

    #[test]
    fn other_files_and_damaged_ones_are_refused() {
        let dir = tempfile::tempdir().unwrap();
        let (folder, manifest) = set(dir.path());
        let file = dir.path().join("a.scanman");
        fs::write(&file, "not a ZIP").unwrap();
        refused(&file);
        zip(&file, &[("something.txt", b"x")]);
        assert!(refused(&file).contains(MANIFEST_NAME));

        write(&manifest, &folder, None, &file).unwrap();
        let whole = fs::read(&file).unwrap();
        fs::write(&file, &whole[..whole.len() / 2]).unwrap();
        refused(&file);
        // A changed byte in an image: its checksum tells.
        let mut changed = whole.clone();
        let at = whole.windows(100).position(|w| w == [1; 100]).unwrap();
        changed[at + 50] = 7;
        fs::write(&file, changed).unwrap();
        let unpacked = DocumentFile::open(&file).unwrap().unpack(&dir.path().join("out"));
        assert!(matches!(unpacked, Err(Error::DocumentFile { .. })), "{unpacked:?}");

        let newer = manifest.to_json().replace("\"formatVersion\": 2", "\"formatVersion\": 99");
        zip(&file, &[(MANIFEST_NAME, newer.as_bytes())]);
        assert!(matches!(DocumentFile::open(&file), Err(Error::NewerFormat { found: 99, .. })));
    }

    #[test]
    fn nothing_is_written_outside_the_folder() {
        let dir = tempfile::tempdir().unwrap();
        let (_, manifest) = set(dir.path());
        let file = dir.path().join("a.scanman");
        let id = Uuid::new_v4();
        for name in [
            "../../evil.png".to_owned(),
            "/tmp/evil.png".into(),
            "C:\\evil.png".into(),
            "evil.png".into(),
            "NUL.png".into(),
            format!("{id}.exe"),
            format!("{id}.png.exe"),
            format!("{id}.png:evil"),
            format!("../{id}.png"),
        ] {
            let mut bad = manifest.clone();
            bad.pages[0].file_name = name.clone();
            zip(&file, &[(MANIFEST_NAME, bad.to_json().as_bytes()), (&format!("pages/{name}"), b"x")]);
            assert!(refused(&file).contains("name of an image"), "{name}");
        }
        // What the manifest doesn't name stays in the ZIP.
        let page = format!("pages/{}", manifest.pages[0].file_name);
        zip(
            &file,
            &[(MANIFEST_NAME, manifest.to_json().as_bytes()), (&page, b"x"), ("../evil.txt", b"x"), ("more.txt", b"x")],
        );
        let out = dir.path().join("in/out");
        DocumentFile::open(&file).unwrap().unpack(&out).unwrap();
        assert_eq!(fs::read_dir(dir.path().join("in")).unwrap().count(), 1);
        assert_eq!(fs::read_dir(&out).unwrap().count(), 2, "the manifest and pages/");
    }

    #[test]
    fn impossible_contents_are_refused() {
        let dir = tempfile::tempdir().unwrap();
        let (_, manifest) = set(dir.path());
        let file = dir.path().join("a.scanman");
        let try_with = |change: &dyn Fn(&mut SetManifest)| {
            let mut bad = manifest.clone();
            change(&mut bad);
            zip(&file, &[(MANIFEST_NAME, bad.to_json().as_bytes())]);
            refused(&file)
        };
        assert!(try_with(&|m| m.pages[1].file_name = m.pages[0].file_name.to_uppercase()).contains("page 2"));
        assert!(try_with(&|m| m.pages[1].id = m.pages[0].id).contains("page 2"));
        try_with(&|m| m.pages[0].crop = Some(PageRect { width: 1e6, angle: 3.0, ..PageRect::FULL }));
        try_with(&|m| {
            let quad = Quad::from_rect(Rect::new(0.0, 0.0, 1e6, 1e6));
            m.pages[0].figures.push(Figure::new("a", quad, FigureSource::User));
        });
    }

    #[test]
    fn a_compressed_file_or_overlapping_images_cant_grow() {
        let dir = tempfile::tempdir().unwrap();
        let (folder, manifest) = set(dir.path());
        let file = dir.path().join("a.scanman");
        write(&manifest, &folder, None, &file).unwrap();
        // As if the images took more than the file has.
        let mut document = DocumentFile::open(&file).unwrap();
        document.size = 6000;
        let grown = document.unpack(&dir.path().join("out"));
        assert!(matches!(grown, Err(Error::DocumentFile { .. })), "{grown:?}");
        // The method field of the first entry's headers (local and central) set to Deflate.
        let mut bytes = fs::read(&file).unwrap();
        bytes[8] = 8;
        let central = bytes.windows(4).position(|w| w == b"PK\x01\x02").unwrap();
        bytes[central + 10] = 8;
        fs::write(&file, bytes).unwrap();
        refused(&file);
    }
}
