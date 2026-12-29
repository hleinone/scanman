//! What an export writes and where: the chosen formats, each a file in one folder named after
//! the document's title, with one `images` folder that Markdown and the web page share.

use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

/// What a set can be exported as.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Format {
    /// The scanned pages (their straightened page areas) as a PDF, with their text as an
    /// invisible layer to search and copy.
    ScansPdf,
    /// The document text typeset anew on A4 pages, with its images and tables.
    TextPdf,
    /// The document text as Markdown, its images in the shared images folder.
    Markdown,
    /// The document text as a web page (`index.html`), its images in the shared images folder.
    Website,
    /// The whole document as one file, for someone else to go on editing in their Scanman.
    ScanmanDocument,
}

impl Format {
    /// In the order they're listed and written.
    pub const ALL: [Format; 5] =
        [Format::ScansPdf, Format::TextPdf, Format::Markdown, Format::Website, Format::ScanmanDocument];

    /// Markdown and the web page link to crops in the images folder.
    pub fn uses_images(self) -> bool {
        matches!(self, Format::Markdown | Format::Website)
    }
}

/// The folder the Markdown and the web page take their images from.
pub const IMAGES_FOLDER: &str = "images";

/// Left in every export's folder, so exporting again knows the folder is its own.
pub const EXPORT_MARKER: &str = ".scanman-export";

/// The UI's words for what an export names and writes, in its language.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Words {
    /// The folder's name when the title gives none.
    pub untitled: String,
    /// The scans' PDF's name, with `{name}` for the document's: "{name} (original)".
    pub original: String,
    /// The caption image tags get by default ("Image"): not shown as a caption.
    pub default_caption: String,
    /// "Date: {date}", with the date as the UI shows it, for the PDFs' subject; empty when
    /// the document has no date.
    pub date: String,
    /// "Source: {source}", for the PDFs' subject; empty when it has none.
    pub source: String,
}

/// One export: the chosen formats, written into a folder named after the title.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Plan {
    pub formats: Vec<Format>,
    /// The document's title as a file name, never empty.
    pub name: String,
    /// The folder all the files go into.
    pub folder: PathBuf,
    words: Words,
}

/// What's already where an export's folder goes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Existing {
    /// No folder of that name: it's made.
    New,
    /// The folder is there, empty or with an earlier export of this name in it: the export
    /// goes into it, replacing the files it writes.
    Update,
    /// A folder of that name is there with other things in it: the export goes into a new
    /// folder with a number added ("Title 2").
    Numbered,
}

impl Plan {
    /// `destination`: where the folder goes. The formats are kept in their listed order.
    pub fn new(formats: &[Format], destination: &Path, title: &str, words: &Words) -> Plan {
        let name = file_name(title);
        let name = if name.is_empty() { file_name(&words.untitled) } else { name };
        let name = if name.is_empty() { "Scanman".to_owned() } else { name };
        Plan {
            formats: Format::ALL.into_iter().filter(|f| formats.contains(f)).collect(),
            folder: destination.join(&name),
            name,
            words: words.clone(),
        }
    }

    /// Looks at what's already on the disk and moves the folder to a numbered one when a
    /// folder of its name holds something else, so nothing that isn't an export of this name
    /// is replaced or removed.
    pub fn settle(&mut self) -> Existing {
        self.settle_besides(&[])
    }

    /// `settle`, with `claimed` (the folders of the other documents exported together) taken
    /// as holding something else: two documents of the same title get folders of their own.
    pub fn settle_besides(&mut self, claimed: &[PathBuf]) -> Existing {
        let Some(destination) = self.folder.parent().map(Path::to_owned) else { return Existing::New };
        let free = !claimed.iter().any(|c| same_folder(c, &self.folder));
        if free && !self.folder.exists() {
            return Existing::New;
        }
        if free && self.is_ours(&self.folder) {
            return Existing::Update;
        }
        for n in 2.. {
            let folder = destination.join(format!("{} {n}", self.name));
            if claimed.iter().any(|c| same_folder(c, &folder)) {
                continue;
            }
            if !folder.exists() || self.is_ours(&folder) {
                self.folder = folder;
                return Existing::Numbered;
            }
        }
        unreachable!()
    }

    /// An empty folder, or one an export made: it holds the marker an export leaves, or
    /// nothing but an export's own files. A folder with anything else in it is left alone,
    /// as exporting into it again replaces its `images` folder.
    fn is_ours(&self, folder: &Path) -> bool {
        if !folder.is_dir() {
            return false;
        }
        if folder.join(EXPORT_MARKER).is_file() {
            return true;
        }
        let Ok(entries) = std::fs::read_dir(folder) else { return false };
        let names: Vec<String> =
            entries.filter_map(Result::ok).map(|e| e.file_name().to_string_lossy().into_owned()).collect();
        let ours: Vec<String> = Format::ALL.into_iter().map(|f| self.file_name(f)).collect();
        let only_ours = names.iter().all(|n| ours.contains(n) || n == IMAGES_FOLDER || n == ".DS_Store");
        let any_file = names.iter().any(|n| ours.contains(n));
        names.is_empty() || (only_ours && any_file)
    }

    /// The file a format is written to.
    pub fn file(&self, format: Format) -> PathBuf {
        self.folder.join(self.file_name(format))
    }

    fn file_name(&self, format: Format) -> String {
        match format {
            Format::ScansPdf => {
                let original = if self.words.original.contains("{name}") {
                    self.words.original.replace("{name}", &self.name)
                } else {
                    format!("{} (original)", self.name)
                };
                // The name is short enough already; cutting again could make it the text's.
                format!("{}.pdf", tidy(&original))
            }
            Format::TextPdf => format!("{}.pdf", self.name),
            Format::Markdown => format!("{}.md", self.name),
            Format::Website => "index.html".to_owned(),
            Format::ScanmanDocument => format!("{}.{}", self.name, scanman_core::document_file::EXTENSION),
        }
    }

    /// The shared images folder, when a chosen format links to images.
    pub fn images_folder(&self) -> Option<PathBuf> {
        self.formats.iter().any(|f| f.uses_images()).then(|| self.folder.join(IMAGES_FOLDER))
    }
}

/// Longest name kept, in UTF-8 bytes: file systems allow 255 (macOS, Linux) or 255 UTF-16
/// units (Windows), and this leaves room for " (original).pdf" in any language and a number.
const MAX_NAME: usize = 150;

/// A safe file and folder name for `title` on macOS, Linux and Windows: no path separators,
/// characters Windows refuses or control characters (each becomes "-"), one line, no leading
/// or trailing dots and spaces, no name Windows reserves, and at most `MAX_NAME` bytes.
/// Letters of any language are kept. Empty when nothing is left.
pub fn file_name(title: &str) -> String {
    let mut name = String::new();
    for c in tidy(title).chars() {
        if name.len() + c.len_utf8() > MAX_NAME {
            break;
        }
        name.push(c);
    }
    let name = trim(&name).to_owned();
    if is_reserved(&name) { format!("_{name}") } else { name }
}

/// `file_name` without the length cap.
fn tidy(title: &str) -> String {
    let replaced: String = title
        .chars()
        .map(|c| match c {
            '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' => '-',
            '\n' | '\r' | '\t' => ' ',
            c if c.is_control() => '-',
            c => c,
        })
        .collect();
    let spaced = replaced.split(' ').filter(|w| !w.is_empty()).collect::<Vec<_>>().join(" ");
    let name = trim(&spaced);
    if is_reserved(name) { format!("_{name}") } else { name.to_owned() }
}

fn trim(name: &str) -> &str {
    name.trim_matches(|c: char| c.is_whitespace() || c == '.')
}

/// Names Windows keeps for devices, with or without an extension ("CON", "com1.txt").
fn is_reserved(name: &str) -> bool {
    scanman_core::set::is_reserved_name(name)
}

/// Whether two folders are the same one on a disk that, as macOS's and Windows's do by
/// default, ignores case and how an accented letter is written ("Kirje" and "kirje").
fn same_folder(a: &Path, b: &Path) -> bool {
    use unicode_normalization::UnicodeNormalization;
    let key = |p: &Path| p.to_string_lossy().nfc().flat_map(char::to_lowercase).collect::<String>();
    a == b || key(a) == key(b)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn words() -> Words {
        Words { untitled: "Nimetön".into(), original: "{name} (alkuperäinen)".into(), ..Words::default() }
    }

    #[test]
    fn files_in_one_folder_named_after_the_title() {
        let plan =
            Plan::new(&[Format::Website, Format::ScansPdf], Path::new("/tmp/vienti"), "Kirjeitä: 1950/60", &words());
        assert_eq!(plan.formats, [Format::ScansPdf, Format::Website], "in the listed order");
        assert_eq!(plan.folder, Path::new("/tmp/vienti/Kirjeitä- 1950-60"));
        assert_eq!(
            plan.file(Format::ScansPdf),
            Path::new("/tmp/vienti/Kirjeitä- 1950-60/Kirjeitä- 1950-60 (alkuperäinen).pdf")
        );
        assert_eq!(plan.file(Format::TextPdf), Path::new("/tmp/vienti/Kirjeitä- 1950-60/Kirjeitä- 1950-60.pdf"));
        assert_eq!(plan.file(Format::Website), Path::new("/tmp/vienti/Kirjeitä- 1950-60/index.html"));
        assert_eq!(plan.images_folder(), Some(PathBuf::from("/tmp/vienti/Kirjeitä- 1950-60/images")));
        let pdf_only = Plan::new(&[Format::TextPdf], Path::new("/tmp"), "A", &words());
        assert_eq!(pdf_only.images_folder(), None);
    }

    #[test]
    fn safe_names() {
        assert_eq!(file_name("  ..Muistio.  "), "Muistio");
        assert_eq!(file_name("rivi\nkaksi\ttab"), "rivi kaksi tab");
        assert_eq!(file_name(r#"a/b\c:d*e?f"g<h>i|j"#), "a-b-c-d-e-f-g-h-i-j");
        assert_eq!(file_name("Äidin ja Öljyn kirjeet – 1950"), "Äidin ja Öljyn kirjeet – 1950", "letters kept");
        assert_eq!(file_name(".piilo"), "piilo", "not hidden");
        assert_eq!(file_name("Loppu... "), "Loppu");
        assert_eq!(file_name("..."), "");
        assert_eq!(file_name("con"), "_con");
        assert_eq!(file_name("COM1.txt"), "_COM1.txt");
        assert_eq!(file_name("lpt9"), "_lpt9");
        assert_eq!(file_name("CONOUT$"), "_CONOUT$");
        assert_eq!(file_name("com²"), "_com²");
        assert_eq!(file_name("Comet"), "Comet");
        assert_eq!(file_name("COM10"), "COM10");
        assert_eq!(Plan::new(&[Format::Markdown], Path::new("/x"), " / ", &words()).name, "-");
        assert_eq!(Plan::new(&[Format::Markdown], Path::new("/x"), "  ", &words()).name, "Nimetön");
        assert_eq!(Plan::new(&[Format::Markdown], Path::new("/x"), "?", &Words::default()).name, "-");
        assert_eq!(Plan::new(&[Format::Markdown], Path::new("/x"), "", &Words::default()).name, "Scanman");
    }

    #[test]
    fn long_names_fit_in_bytes_and_stay_apart() {
        let long = file_name(&"ä".repeat(300));
        assert_eq!(long.len(), MAX_NAME, "cut at a letter's edge");
        assert_eq!(
            file_name(&format!("{} loppu", "a".repeat(MAX_NAME - 1))),
            "a".repeat(MAX_NAME - 1),
            "no trailing space"
        );
        let plan = Plan::new(&[Format::ScansPdf, Format::TextPdf], Path::new("/x"), &"ö".repeat(300), &words());
        let scans = plan.file(Format::ScansPdf);
        let text = plan.file(Format::TextPdf);
        assert_ne!(scans, text);
        for file in [scans, text] {
            assert!(file.file_name().unwrap().len() <= 255, "{}", file.display());
        }
    }

    #[test]
    fn an_existing_folder_is_reused_only_when_it_is_an_export() {
        let root = std::env::temp_dir().join(format!("scanman-plan-{}", std::process::id()));
        _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        let plan = || Plan::new(&[Format::Markdown], &root, "Muistio", &words());

        let mut p = plan();
        assert_eq!(p.settle(), Existing::New);
        assert_eq!(p.folder, root.join("Muistio"));

        std::fs::create_dir(root.join("Muistio")).unwrap();
        let mut p = plan();
        assert_eq!(p.settle(), Existing::Update, "empty");

        std::fs::write(root.join("Muistio/index.html"), "").unwrap();
        let mut p = plan();
        assert_eq!(p.settle(), Existing::Update, "an earlier export");
        assert_eq!(p.folder, root.join("Muistio"));

        std::fs::create_dir(root.join("Muut")).unwrap();
        std::fs::write(root.join("Muut/lista.txt"), "").unwrap();
        let mut p = Plan::new(&[Format::Markdown], &root, "Muut", &words());
        assert_eq!(p.settle(), Existing::Numbered);
        assert_eq!(p.folder, root.join("Muut 2"));
        std::fs::create_dir(root.join("Muut 2")).unwrap();
        std::fs::write(root.join("Muut 2/Muut.md"), "").unwrap();
        let mut p = Plan::new(&[Format::Markdown], &root, "Muut", &words());
        assert_eq!(p.settle(), Existing::Numbered, "its earlier numbered export");
        assert_eq!(p.folder, root.join("Muut 2"));

        // A website of someone else's with the same name: its index.html isn't enough.
        std::fs::create_dir_all(root.join("Sivut/images")).unwrap();
        std::fs::write(root.join("Sivut/index.html"), "").unwrap();
        std::fs::write(root.join("Sivut/style.css"), "").unwrap();
        let mut p = Plan::new(&[Format::Website], &root, "Sivut", &words());
        assert_eq!(p.settle(), Existing::Numbered, "not ours: other files beside it");
        std::fs::write(root.join("Sivut/.scanman-export"), "").unwrap();
        let mut p = Plan::new(&[Format::Website], &root, "Sivut", &words());
        assert_eq!(p.settle(), Existing::Update, "the marker says it's an export");
        std::fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn documents_of_the_same_title_exported_together_get_folders_of_their_own() {
        let root = std::env::temp_dir().join(format!("scanman-plan-together-{}", std::process::id()));
        _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("Kirje")).unwrap();
        std::fs::write(root.join("Kirje/.scanman-export"), "").unwrap();
        let plan = || Plan::new(&[Format::Markdown], &root, "Kirje", &words());
        let mut first = plan();
        assert_eq!(first.settle_besides(&[]), Existing::Update);
        let mut second = plan();
        assert_eq!(second.settle_besides(std::slice::from_ref(&first.folder)), Existing::Numbered);
        assert_eq!(second.folder, root.join("Kirje 2"));
        let mut third = plan();
        third.settle_besides(&[first.folder.clone(), second.folder.clone()]);
        assert_eq!(third.folder, root.join("Kirje 3"));
        // The same folder on macOS: another case, an accent written as two characters.
        let mut other_case = Plan::new(&[Format::Markdown], &root, "kirje", &words());
        other_case.settle_besides(std::slice::from_ref(&first.folder));
        assert_eq!(other_case.folder, root.join("kirje 2"));
        let composed = Plan::new(&[Format::Markdown], &root, "Kirjé", &words());
        let mut decomposed = Plan::new(&[Format::Markdown], &root, "Kirje\u{301}", &words());
        assert_eq!(decomposed.settle_besides(std::slice::from_ref(&composed.folder)), Existing::Numbered);
        std::fs::remove_dir_all(&root).unwrap();
    }
}
