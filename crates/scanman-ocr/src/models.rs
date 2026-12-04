//! Where the models are: each language's pack, downloaded when the user asks into the
//! application's data folder, and the two Tesseract detection models (script and
//! orientation, Latin quick pass) bundled with the application.
//!
//! A language pack has three parts, downloaded and removed together: the Tesseract model,
//! the `lingua` detection data, and (once the spelling helper exists) the spelling
//! dictionary.
//!
//! Every download comes from a pinned release and is checked against a SHA-256 kept here, so
//! a changed or broken file is refused. Downloads resume after an interruption and are put in
//! place in one step (a `.part` file, then a rename).

use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use sha2::{Digest, Sha256};

use crate::languages::{DetectionData, OcrLanguage};

/// lingua's model files in each language's folder.
pub const DETECTION_FILES: [&str; 3] = ["ngrams.fst", "unique-ngrams.fst", "mostcommon-ngrams.fst"];

/// Tesseract's orientation and script model (the same file in `tessdata_fast` and
/// `tessdata_best`), bundled.
pub const OSD: BundledModel = BundledModel {
    name: "osd",
    url: "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/4.1.0/osd.traineddata",
    sha256: "9cf5d576fcc47564f11265841e5ca839001e7e6f38ff7f7aacf46d15a96b00ff",
    size: 10_562_727,
};

/// The `tessdata_fast` model of the whole Latin script, for the quick first pass of language
/// detection. Bundled without its 89 MB word list (`strip_word_list`): the quick pass only
/// needs letters, and the model itself is about 0.6 MB without it.
pub const LATIN: BundledModel = BundledModel {
    name: "Latin",
    url: "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/4.1.0/script/Latin.traineddata",
    sha256: "6dbdaf8ecc6c40f025c2648bf3b3f3fbffe073e1fd2df2047fde2e2b2f020d53",
    size: 89_384_811,
};

#[derive(Debug, Clone, Copy)]
pub struct BundledModel {
    /// Tesseract's name for it, and the file name without `.traineddata`.
    pub name: &'static str,
    pub url: &'static str,
    pub sha256: &'static str,
    pub size: u64,
}

impl BundledModel {
    pub fn file_name(&self) -> String {
        format!("{}.traineddata", self.name)
    }
}

#[derive(Debug, thiserror::Error)]
pub enum DownloadError {
    #[error("{}: {source}", path.display())]
    Io { path: PathBuf, source: std::io::Error },
    #[error("couldn't download {url}: {message}")]
    Http { url: String, message: String },
    #[error("{url} isn't the expected file (SHA-256 {found})")]
    Checksum { url: String, found: String },
    #[error("download cancelled")]
    Cancelled,
    #[error("not a traineddata file")]
    NotTraineddata,
    #[error("{0} doesn't hold lingua's model files")]
    NotDetectionData(String),
}

fn io(path: &Path) -> impl FnOnce(std::io::Error) -> DownloadError + '_ {
    move |source| DownloadError::Io { path: path.to_owned(), source }
}

/// The language models on this machine.
#[derive(Debug, Clone)]
pub struct ModelStore {
    downloads: PathBuf,
    bundled: Option<PathBuf>,
}

impl ModelStore {
    /// `downloads`: the folder language models are downloaded to (made when needed).
    /// `bundled`: the folder holding `osd.traineddata` and `Latin.traineddata`, if any.
    pub fn new(downloads: PathBuf, bundled: Option<PathBuf>) -> Self {
        Self { downloads, bundled }
    }

    pub fn downloads_dir(&self) -> &Path {
        &self.downloads
    }

    pub fn bundled_dir(&self) -> Option<&Path> {
        self.bundled.as_deref()
    }

    /// The folder `lingua` reads detection data from: one subfolder per language.
    pub fn detection_dir(&self) -> PathBuf {
        self.downloads.join("lingua")
    }

    /// Whether `language` can be read: its Tesseract model is there.
    pub fn has_text_model(&self, language: &OcrLanguage) -> bool {
        self.downloads.join(language.file_name()).is_file()
    }

    /// Whether `language` can be detected: its `lingua` data is there.
    pub fn has_detection(&self, language: &OcrLanguage) -> bool {
        let folder = self.detection_dir().join(language.detection().folder());
        DETECTION_FILES.iter().all(|f| folder.join(f).is_file())
    }

    /// The folder of the spelling part of language packs.
    pub fn spelling_dir(&self) -> PathBuf {
        self.downloads.join("spelling")
    }

    /// Whether `language`'s spelling dictionary is there.
    // TODO(spelling helper, plan 4.5): the spelling part is still empty. When scanman-spell
    // exists, download the language's dictionary in `download` (pinned and checked like the
    // other parts) into `spelling_dir()/<tag>/`, check it here, and count it in
    // `download_size`. `remove` already deletes that folder.
    pub fn has_spelling(&self, _language: &OcrLanguage) -> bool {
        true
    }

    /// The whole pack is there: the language can be read and detected.
    pub fn is_downloaded(&self, language: &OcrLanguage) -> bool {
        self.has_text_model(language) && self.has_detection(language) && self.has_spelling(language)
    }

    /// What's left to download for `language`, in bytes.
    pub fn download_size(&self, language: &OcrLanguage) -> u64 {
        let text = if self.has_text_model(language) { 0 } else { language.size };
        let detection = if self.has_detection(language) { 0 } else { language.detection().size };
        text + detection
    }

    /// Whether the bundled models for "Detect automatically" are there (script detection and
    /// the Latin quick pass). Choosing the language also needs a downloaded language.
    pub fn can_detect(&self) -> bool {
        self.bundled.as_ref().is_some_and(|b| b.join(OSD.file_name()).is_file() && b.join(LATIN.file_name()).is_file())
    }

    /// Downloads what's missing of `language`'s pack, calling
    /// `progress(done, total)` as bytes arrive. Does nothing if both are there.
    pub fn download(
        &self,
        language: &OcrLanguage,
        progress: &mut dyn FnMut(u64, u64),
        cancel: &AtomicBool,
    ) -> Result<(), DownloadError> {
        let total = self.download_size(language);
        let mut before = 0;
        if !self.has_text_model(language) {
            let target = self.downloads.join(language.file_name());
            fs::create_dir_all(&self.downloads).map_err(io(&self.downloads))?;
            let part = self.downloads.join(format!(".{}.part", language.file_name()));
            fetch(&language.url(), &part, language.size, &mut |done, _| progress(done, total), cancel)?;
            verify(&part, &language.url(), language.sha256)?;
            fs::rename(&part, &target).map_err(io(&target))?;
            before = language.size;
        }
        if !self.has_detection(language) {
            self.download_detection(language.detection(), &mut |done, _| progress(before + done, total), cancel)?;
        }
        Ok(())
    }

    fn download_detection(
        &self,
        data: &DetectionData,
        progress: &mut dyn FnMut(u64, u64),
        cancel: &AtomicBool,
    ) -> Result<(), DownloadError> {
        let dir = self.detection_dir();
        fs::create_dir_all(&dir).map_err(io(&dir))?;
        let part = dir.join(format!(".{}.crate.part", data.folder()));
        fetch(&data.url(), &part, data.size, progress, cancel)?;
        verify(&part, &data.url(), data.sha256)?;
        let unpacked = dir.join(format!(".{}.unpacked", data.folder()));
        _ = fs::remove_dir_all(&unpacked);
        let result = unpack_detection(&part, &unpacked, &data.url());
        _ = fs::remove_file(&part);
        result?;
        let target = dir.join(data.folder());
        _ = fs::remove_dir_all(&target);
        fs::rename(&unpacked, &target).map_err(io(&target))
    }

    /// Removes a language pack: all of its parts.
    pub fn remove(&self, language: &OcrLanguage) -> Result<(), DownloadError> {
        let target = self.downloads.join(language.file_name());
        match fs::remove_file(&target) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(io(&target)(e)),
            _ => {}
        }
        for folder in [self.detection_dir().join(language.detection().folder()), self.spelling_dir().join(language.tag)]
        {
            match fs::remove_dir_all(&folder) {
                Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(io(&folder)(e)),
                _ => {}
            }
        }
        Ok(())
    }
}

/// Takes lingua's model files out of a language model crate (a `.tar.gz` holding
/// `<crate>-<version>/models/*.fst`) into `dir`.
fn unpack_detection(archive: &Path, dir: &Path, url: &str) -> Result<(), DownloadError> {
    let file = File::open(archive).map_err(io(archive))?;
    let mut tar = tar::Archive::new(flate2::read::GzDecoder::new(file));
    fs::create_dir_all(dir).map_err(io(dir))?;
    let broken = |_| DownloadError::NotDetectionData(url.to_owned());
    for entry in tar.entries().map_err(broken)? {
        let mut entry = entry.map_err(broken)?;
        let path = entry.path().map_err(broken)?.into_owned();
        let mut parts = path.components().skip(1);
        let (Some(folder), Some(name), None) = (parts.next(), parts.next(), parts.next()) else { continue };
        let name = name.as_os_str().to_string_lossy().into_owned();
        if folder.as_os_str() == "models" && DETECTION_FILES.contains(&name.as_str()) {
            let target = dir.join(&name);
            let mut out = File::create(&target).map_err(io(&target))?;
            std::io::copy(&mut entry, &mut out).map_err(io(&target))?;
        }
    }
    if DETECTION_FILES.iter().all(|f| dir.join(f).is_file()) {
        Ok(())
    } else {
        _ = fs::remove_dir_all(dir);
        Err(DownloadError::NotDetectionData(url.to_owned()))
    }
}

/// Downloads `url` into `part`, resuming what's already there.
fn fetch(
    url: &str,
    part: &Path,
    expected: u64,
    progress: &mut dyn FnMut(u64, u64),
    cancel: &AtomicBool,
) -> Result<(), DownloadError> {
    let http = |message: String| DownloadError::Http { url: url.to_owned(), message };
    let have = fs::metadata(part).map(|m| m.len()).unwrap_or(0);
    if have >= expected && expected > 0 {
        return Ok(());
    }
    let agent = ureq::Agent::new_with_defaults();
    let mut request = agent.get(url);
    if have > 0 {
        request = request.header("Range", &format!("bytes={have}-"));
    }
    let response = request.call().map_err(|e| http(e.to_string()))?;
    let resumed = response.status() == 206;
    let mut file = if resumed {
        OpenOptions::new().append(true).open(part).map_err(io(part))?
    } else {
        File::create(part).map_err(io(part))?
    };
    let mut done = if resumed { have } else { 0 };
    let total = expected.max(done);
    progress(done, total);
    let mut body = response.into_body().into_reader();
    let mut buffer = vec![0u8; 64 * 1024];
    loop {
        if cancel.load(Ordering::Relaxed) {
            return Err(DownloadError::Cancelled);
        }
        let n = body.read(&mut buffer).map_err(|e| http(e.to_string()))?;
        if n == 0 {
            break;
        }
        file.write_all(&buffer[..n]).map_err(io(part))?;
        done += n as u64;
        progress(done, total.max(done));
    }
    file.sync_all().map_err(io(part))
}

fn verify(path: &Path, url: &str, sha256: &str) -> Result<(), DownloadError> {
    let found = sha256_of(path)?;
    if found != sha256 {
        _ = fs::remove_file(path);
        return Err(DownloadError::Checksum { url: url.to_owned(), found });
    }
    Ok(())
}

pub fn sha256_of(path: &Path) -> Result<String, DownloadError> {
    let mut file = File::open(path).map_err(io(path))?;
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; 256 * 1024];
    loop {
        let n = file.read(&mut buffer).map_err(io(path))?;
        if n == 0 {
            break;
        }
        hasher.update(&buffer[..n]);
    }
    Ok(hasher.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

/// Downloads a bundled model into `dir` (for building the application), checking it, and
/// for `LATIN` dropping the word list.
pub fn fetch_bundled(model: &BundledModel, dir: &Path, cancel: &AtomicBool) -> Result<PathBuf, DownloadError> {
    fs::create_dir_all(dir).map_err(io(dir))?;
    let target = dir.join(model.file_name());
    let part = dir.join(format!(".{}.part", model.file_name()));
    fetch(model.url, &part, model.size, &mut |_, _| {}, cancel)?;
    verify(&part, model.url, model.sha256)?;
    if model.name == LATIN.name {
        let bytes = fs::read(&part).map_err(io(&part))?;
        let stripped = strip_word_list(&bytes).ok_or(DownloadError::NotTraineddata)?;
        fs::write(&target, stripped).map_err(io(&target))?;
        _ = fs::remove_file(&part);
    } else {
        fs::rename(&part, &target).map_err(io(&target))?;
    }
    Ok(target)
}

/// Index of the LSTM word list (`lstm-word-dawg`) in a traineddata file's table.
const LSTM_WORD_DAWG: usize = 19;

/// The traineddata file without its LSTM word list. The format: a little-endian `i32` entry
/// count, then an `i64` offset for each entry (-1 when absent), then the entries in order.
pub fn strip_word_list(bytes: &[u8]) -> Option<Vec<u8>> {
    let count = i32::from_le_bytes(bytes.get(0..4)?.try_into().ok()?);
    let count = usize::try_from(count).ok().filter(|&c| (1..=64).contains(&c))?;
    let header = 4 + 8 * count;
    let offsets: Vec<i64> = (0..count)
        .map(|i| bytes.get(4 + 8 * i..12 + 8 * i).map(|b| i64::from_le_bytes(b.try_into().unwrap())))
        .collect::<Option<_>>()?;
    let present: Vec<(usize, usize)> =
        offsets.iter().enumerate().filter(|(_, o)| **o >= 0).map(|(i, &o)| (i, o as usize)).collect();
    let mut entries: Vec<(usize, &[u8])> = Vec::new();
    for (k, &(i, start)) in present.iter().enumerate() {
        let end = present.get(k + 1).map_or(bytes.len(), |&(_, next)| next);
        if start < header || end < start || end > bytes.len() {
            return None;
        }
        if i != LSTM_WORD_DAWG {
            entries.push((i, &bytes[start..end]));
        }
    }
    let mut out = Vec::with_capacity(header + entries.iter().map(|e| e.1.len()).sum::<usize>());
    out.extend_from_slice(&(count as i32).to_le_bytes());
    let mut table = vec![-1i64; count];
    let mut at = header as i64;
    for (i, data) in &entries {
        table[*i] = at;
        at += data.len() as i64;
    }
    for offset in table {
        out.extend_from_slice(&offset.to_le_bytes());
    }
    for (_, data) in entries {
        out.extend_from_slice(data);
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A made-up traineddata file with entries 17, 19 and 23.
    fn traineddata() -> Vec<u8> {
        let count = 24usize;
        let parts: [(usize, &[u8]); 3] = [(17, b"lstm-model"), (19, b"word-list-that-is-big"), (23, b"4.0")];
        let mut table = vec![-1i64; count];
        let mut at = (4 + 8 * count) as i64;
        for (i, d) in parts {
            table[i] = at;
            at += d.len() as i64;
        }
        let mut out = (count as i32).to_le_bytes().to_vec();
        table.iter().for_each(|o| out.extend_from_slice(&o.to_le_bytes()));
        parts.iter().for_each(|(_, d)| out.extend_from_slice(d));
        out
    }

    #[test]
    fn the_word_list_is_dropped_and_the_rest_kept() {
        let stripped = strip_word_list(&traineddata()).unwrap();
        let header = 4 + 8 * 24;
        let offset = |i: usize| i64::from_le_bytes(stripped[4 + 8 * i..12 + 8 * i].try_into().unwrap());
        assert_eq!(offset(17), header as i64);
        assert_eq!(offset(19), -1);
        assert_eq!(offset(23), header as i64 + 10);
        assert_eq!(&stripped[header..], b"lstm-model4.0");
        assert_eq!(strip_word_list(&stripped).unwrap(), stripped, "nothing more to drop");
        assert!(strip_word_list(b"nonsense").is_none());
        assert!(strip_word_list(&[]).is_none());
    }

    #[test]
    fn a_wrong_file_is_refused_and_removed() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("x.part");
        fs::write(&path, b"not a model").unwrap();
        assert!(matches!(verify(&path, "u", OSD.sha256), Err(DownloadError::Checksum { .. })));
        assert!(!path.exists());
        fs::write(&path, b"abc").unwrap();
        assert_eq!(sha256_of(&path).unwrap(), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    }

    /// A made-up language model crate: lingua's three files plus others that are left out.
    fn model_crate(path: &Path, with_all: bool) {
        let file = File::create(path).unwrap();
        let mut tar = tar::Builder::new(flate2::write::GzEncoder::new(file, flate2::Compression::fast()));
        let mut add = |name: &str, data: &[u8]| {
            let mut header = tar::Header::new_gnu();
            header.set_size(data.len() as u64);
            header.set_mode(0o644);
            header.set_cksum();
            tar.append_data(&mut header, format!("lingua-x-language-model-1.3.0/{name}"), data).unwrap();
        };
        add("Cargo.toml", b"[package]");
        add("testdata/sentences.txt", b"Tama on lause.");
        add("models/ngrams.fst", b"n");
        add("models/unique-ngrams.fst", b"u");
        if with_all {
            add("models/mostcommon-ngrams.fst", b"m");
        }
        tar.into_inner().unwrap().finish().unwrap();
    }

    #[test]
    fn detection_data_is_taken_out_of_the_crate() {
        let dir = tempfile::tempdir().unwrap();
        let archive = dir.path().join("x.crate");
        model_crate(&archive, true);
        let out = dir.path().join("fi");
        unpack_detection(&archive, &out, "u").unwrap();
        assert_eq!(fs::read(out.join("unique-ngrams.fst")).unwrap(), b"u");
        let mut names: Vec<_> = fs::read_dir(&out).unwrap().map(|e| e.unwrap().file_name()).collect();
        names.sort();
        assert_eq!(names, ["mostcommon-ngrams.fst", "ngrams.fst", "unique-ngrams.fst"]);
        model_crate(&archive, false);
        let out = dir.path().join("sv");
        assert!(matches!(unpack_detection(&archive, &out, "u"), Err(DownloadError::NotDetectionData(_))));
        assert!(!out.exists(), "an incomplete folder isn't left behind");
    }

    #[test]
    fn store_paths() {
        let dir = tempfile::tempdir().unwrap();
        let store = ModelStore::new(dir.path().join("dl"), Some(dir.path().join("bundled")));
        let fin = crate::languages::for_code("fin").unwrap();
        assert!(!store.is_downloaded(fin));
        assert!(!store.can_detect());
        fs::create_dir_all(store.downloads_dir()).unwrap();
        fs::write(store.downloads_dir().join("fin.traineddata"), b"x").unwrap();
        assert!(store.has_text_model(fin));
        assert!(!store.is_downloaded(fin), "no detection data yet");
        assert_eq!(store.download_size(fin), fin.detection().size);
        let lingua = store.detection_dir().join("fi");
        fs::create_dir_all(&lingua).unwrap();
        DETECTION_FILES.iter().for_each(|f| fs::write(lingua.join(f), b"x").unwrap());
        assert!(store.is_downloaded(fin));
        assert_eq!(store.download_size(fin), 0);
        // Already there: nothing is fetched.
        store.download(fin, &mut |_, _| panic!("no download"), &AtomicBool::new(false)).unwrap();
        store.remove(fin).unwrap();
        store.remove(fin).unwrap();
        assert!(!store.has_text_model(fin) && !store.has_detection(fin));
        assert_eq!(store.download_size(fin), fin.download_size());
    }
}
