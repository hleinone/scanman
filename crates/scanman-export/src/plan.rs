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
}

impl Format {
    /// In the order they're listed and written.
    pub const ALL: [Format; 4] = [Format::ScansPdf, Format::TextPdf, Format::Markdown, Format::Website];

    /// Markdown and the web page link to crops in the images folder.
    pub fn uses_images(self) -> bool {
        matches!(self, Format::Markdown | Format::Website)
    }
}

/// The folder the Markdown and the web page take their images from.
pub const IMAGES_FOLDER: &str = "images";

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

    /// The file a format is written to.
    pub fn file(&self, format: Format) -> PathBuf {
        let name = match format {
            Format::ScansPdf => {
                let original = if self.words.original.contains("{name}") {
                    self.words.original.replace("{name}", &self.name)
                } else {
                    format!("{} (original)", self.name)
                };
                format!("{}.pdf", file_name(&original))
            }
            Format::TextPdf => format!("{}.pdf", self.name),
            Format::Markdown => format!("{}.md", self.name),
            Format::Website => "index.html".to_owned(),
        };
        self.folder.join(name)
    }

    /// The shared images folder, when a chosen format links to images.
    pub fn images_folder(&self) -> Option<PathBuf> {
        self.formats.iter().any(|f| f.uses_images()).then(|| self.folder.join(IMAGES_FOLDER))
    }
}

/// Longest name kept, in characters: well under every file system's limit with ".pdf" and a
/// suffix added.
const MAX_NAME: usize = 120;

/// A safe file name for `title`: no path separators, characters Windows refuses or control
/// characters (each becomes "-"), one line, no leading or trailing dots and spaces, no name
/// Windows reserves, and not too long.
pub fn file_name(title: &str) -> String {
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
    let mut name: String = spaced.chars().take(MAX_NAME).collect();
    name = name.trim_matches(|c: char| c.is_whitespace() || c == '.').to_owned();
    let stem = name.split('.').next().unwrap_or_default().to_ascii_uppercase();
    let reserved = matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || (stem.len() == 4
            && (stem.starts_with("COM") || stem.starts_with("LPT"))
            && stem.as_bytes()[3].is_ascii_digit());
    if reserved {
        name.insert(0, '_');
    }
    name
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
        assert_eq!(file_name("con"), "_con");
        assert_eq!(file_name("COM1.txt"), "_COM1.txt");
        assert_eq!(file_name("Comet"), "Comet");
        assert_eq!(file_name(&"ä".repeat(300)).chars().count(), MAX_NAME);
        assert_eq!(Plan::new(&[Format::Markdown], Path::new("/x"), " / ", &words()).name, "-");
        assert_eq!(Plan::new(&[Format::Markdown], Path::new("/x"), "  ", &words()).name, "Nimetön");
    }
}
