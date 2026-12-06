//! Exports (Finishing): the combined document's text as the chosen formats, all in one folder
//! named after the title. What's needed is gathered from the set first; the files are written
//! without holding the lock.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use image::DynamicImage;
use scanman_core::document_text::page_sections;
use scanman_core::geometry::{PageRect, Quad, Rect};
use scanman_core::metadata::DocumentMetadata;
use scanman_core::model::Severity;
use scanman_export::scan_pdf::{ScanPage, page_size, scan_pdf};
use scanman_export::text_pdf::{Picture, text_pdf};
use scanman_export::{Existing, Format, Plan, Resolved, Words};
use serde::Serialize;

use super::{App, Job};
use crate::events::{AppError, AppResult, ErrorCode};

/// What the export dialog shows.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportInfo {
    /// The document's title (its details' title, or the set's name).
    pub title: String,
    /// Where the folder goes: the folder last exported into while it's there, else the set's.
    pub destination: String,
    /// The formats last chosen.
    pub formats: Vec<Format>,
    /// What needs attention, page by page in the document's order.
    pub warnings: Vec<ExportWarning>,
    /// The details' date (stored form) and source, for the PDFs' subject line.
    pub date: String,
    pub source: String,
}

/// A page that needs attention before exporting; `page` is its number in the document.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum ExportWarning {
    /// Its image file is gone: the scans' PDF leaves it out.
    ImageMissing { page: usize },
    /// It's still being read.
    Reading { page: usize },
    /// Its check found text or ink cut off at an edge, not dismissed.
    CutOff { page: usize },
}

/// Where an export's folder goes, as the dialog shows it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportFolder {
    /// The whole path of the folder.
    pub path: String,
    /// The path up to it, the home folder as "~", ending in a separator.
    pub parent: String,
    /// The folder's own name, exactly as it will be.
    pub name: String,
    /// Whether it's made, reused or numbered.
    pub existing: Existing,
    /// The name the title gives, when the folder is numbered instead.
    pub taken: Option<String>,
}

/// One page of the document, as the exports need it.
pub(crate) struct ExportPage {
    pub image: Option<PathBuf>,
    pub rect: PageRect,
    pub figures: Vec<(String, Quad)>,
    /// The lines read off its straightened page.
    pub lines: Vec<(String, Rect)>,
    /// Its section of the document text; empty when its marker was deleted (its text is in
    /// the page before it).
    pub text: String,
}

/// Everything an export is made from.
pub(crate) struct ExportSource {
    pub text: String,
    pub metadata: DocumentMetadata,
    pub pages: Vec<ExportPage>,
}

impl App {
    pub fn export_info(&self, set: &str) -> AppResult<ExportInfo> {
        let mut state = self.lock();
        state.set_mut(set)?.check_images();
        let s = state.set(set)?;
        if !s.is_combined() {
            return Err(AppError::new(ErrorCode::NotCombined, set));
        }
        let ids = s.document_page_ids();
        let mut warnings = Vec::new();
        for (index, &id) in ids.iter().enumerate() {
            let Some(page) = s.page(id) else { continue };
            let number = index + 1;
            if s.is_image_missing(id) {
                warnings.push(ExportWarning::ImageMissing { page: number });
            } else if state.is_reading(&Job { set: set.to_owned(), page: id }) {
                warnings.push(ExportWarning::Reading { page: number });
            } else if page.check.as_ref().is_some_and(|c| c.worst() == Severity::Error) {
                warnings.push(ExportWarning::CutOff { page: number });
            }
        }
        let last = state.settings.export_destination.clone().filter(|d| d.is_dir());
        let metadata = s.export_metadata();
        Ok(ExportInfo {
            date: metadata.document_date().stored(),
            source: metadata.source.clone(),
            title: metadata.title,
            destination: last.unwrap_or_else(|| s.folder().to_owned()).to_string_lossy().into_owned(),
            formats: state.settings.export_formats.clone(),
            warnings,
        })
    }

    /// The folder an export into `destination` would write; `untitled` names it when the
    /// title gives no name.
    pub fn export_folder(&self, set: &str, destination: &Path, untitled: &str) -> AppResult<ExportFolder> {
        let title = self.lock().set(set)?.export_metadata().title;
        let words = Words { untitled: untitled.to_owned(), ..Words::default() };
        let mut plan = Plan::new(&[], destination, &title, &words);
        let existing = plan.settle();
        let name = plan.folder.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let parent = plan.folder.parent().map(shown).unwrap_or_default();
        let separator = std::path::MAIN_SEPARATOR_STR;
        Ok(ExportFolder {
            path: plan.folder.to_string_lossy().into_owned(),
            parent: if parent.ends_with(separator) { parent } else { format!("{parent}{separator}") },
            taken: (existing == Existing::Numbered).then(|| plan.name.clone()),
            name,
            existing,
        })
    }

    /// Writes the chosen formats into a folder named after the title in `destination` (or a
    /// numbered one when that holds something else), and remembers the choices. Returns the
    /// folder.
    pub fn export(&self, set: &str, formats: &[Format], destination: &Path, words: &Words) -> AppResult<PathBuf> {
        self.flush_drafts();
        let (source, plan) = {
            let mut state = self.lock();
            state.set_mut(set)?.check_images();
            let s = state.set(set)?;
            let doc = s.document().ok_or_else(|| AppError::new(ErrorCode::NotCombined, set))?;
            let mut sections = page_sections(&doc.text, &doc.page_ids);
            let pages = doc
                .page_ids
                .iter()
                .filter_map(|&id| s.page(id))
                .map(|p| ExportPage {
                    image: (!s.is_image_missing(p.id)).then(|| s.image_path(p)),
                    rect: p.page_rect(),
                    figures: p.figures.iter().map(|f| (f.id.clone(), f.quad)).collect(),
                    lines: p.ocr_lines.iter().flatten().map(|l| (l.text.clone(), l.bbox)).collect(),
                    text: sections.remove(&p.id).unwrap_or_default(),
                })
                .collect();
            let metadata = s.export_metadata();
            let mut plan = Plan::new(formats, destination, &metadata.title, words);
            plan.settle();
            let source = ExportSource { text: doc.text.clone(), metadata, pages };
            if plan.formats.is_empty() {
                return Err(AppError::new(ErrorCode::ExportFailed, "no formats"));
            }
            state.settings.export_formats = plan.formats.clone();
            state.settings.export_destination = Some(destination.to_owned());
            let settings = state.settings.clone();
            drop(state);
            self.save_settings(&settings);
            (source, plan)
        };
        write(&source, &plan, words).map_err(|e| AppError::new(ErrorCode::ExportFailed, e))?;
        Ok(plan.folder)
    }
}

/// `path` with the home folder as "~".
fn shown(path: &Path) -> String {
    match dirs::home_dir().and_then(|home| path.strip_prefix(&home).ok().map(Path::to_owned)) {
        Some(rest) if rest.as_os_str().is_empty() => "~".to_owned(),
        Some(rest) => format!("~{}{}", std::path::MAIN_SEPARATOR, rest.display()),
        None => path.to_string_lossy().into_owned(),
    }
}

/// The longest side of an image in the text's PDF, in pixels.
const PDF_IMAGE_SIDE: u32 = 1800;

/// Writes every chosen format; the first failure stops it.
fn write(source: &ExportSource, plan: &Plan, words: &Words) -> Result<(), String> {
    let failed = |what: &Path, e: &dyn std::fmt::Display| format!("{}: {e}", what.display());
    std::fs::create_dir_all(&plan.folder).map_err(|e| failed(&plan.folder, &e))?;
    let figure_ids: Vec<Vec<&str>> =
        source.pages.iter().map(|p| p.figures.iter().map(|(id, _)| id.as_str()).collect()).collect();
    // Only areas whose page image is there can be cut out.
    let resolved: BTreeMap<String, Resolved> = scanman_export::resolve(&source.text, &figure_ids)
        .into_iter()
        .filter(|(_, r)| source.pages[r.page].image.is_some())
        .collect();
    let cut = if resolved.is_empty() { Vec::new() } else { crops(source, &resolved)? };
    if let Some(images) = plan.images_folder() {
        // Only this export's crops: earlier ones may be of areas since removed.
        if images.exists() {
            std::fs::remove_dir_all(&images).map_err(|e| failed(&images, &e))?;
        }
        if !cut.is_empty() {
            std::fs::create_dir_all(&images).map_err(|e| failed(&images, &e))?;
        }
        for (id, picture, from) in &cut {
            let path = images.join(&resolved[id].file_name);
            let jpeg = scanman_image::jpeg(picture, 90, from).map_err(|e| e.to_string())?;
            std::fs::write(&path, jpeg).map_err(|e| failed(&path, &e))?;
        }
    }
    for &format in &plan.formats {
        let file = plan.file(format);
        let bytes = match format {
            Format::Markdown => {
                scanman_export::markdown::markdown(&source.text, &resolved, &source.metadata.yaml_front_matter())
                    .into_bytes()
            }
            Format::Website => {
                scanman_export::website::html(&source.text, &resolved, &source.metadata, &words.default_caption)
                    .into_bytes()
            }
            Format::TextPdf => {
                let mut pictures = BTreeMap::new();
                for (id, picture, from) in &cut {
                    // Enough for print at the size the PDF shows it, without the scan's bulk.
                    let small = if picture.width().max(picture.height()) > PDF_IMAGE_SIDE {
                        picture.resize(PDF_IMAGE_SIDE, PDF_IMAGE_SIDE, image::imageops::FilterType::Lanczos3)
                    } else {
                        picture.clone()
                    };
                    let jpeg = scanman_image::jpeg(&small, 85, from).map_err(|e| e.to_string())?;
                    pictures.insert(id.clone(), Picture { jpeg, width: small.width(), height: small.height() });
                }
                text_pdf(&source.text, &resolved, &pictures, &source.metadata, words)?
            }
            Format::ScansPdf => scan_pdf(&scan_pages(source)?, &source.metadata, words)?,
        };
        std::fs::write(&file, bytes).map_err(|e| failed(&file, &e))?;
    }
    Ok(())
}

/// The pages whose image is there, straightened, for the scans' PDF.
fn scan_pages(source: &ExportSource) -> Result<Vec<ScanPage>, String> {
    let mut out = Vec::new();
    for page in &source.pages {
        let Some(path) = &page.image else { continue };
        let image = scanman_image::load(path).map_err(|e| e.to_string())?;
        let straight = scanman_image::straighten(&image, page.rect);
        drop(image);
        let (width, height) = page_size(straight.width(), straight.height(), scanman_image::dpi(path));
        out.push(ScanPage {
            jpeg: scanman_image::jpeg(&straight, 80, path).map_err(|e| e.to_string())?,
            width,
            height,
            lines: page.lines.clone(),
            text: page.text.clone(),
        });
    }
    if out.is_empty() {
        return Err("none of the pages' images are there".to_owned());
    }
    Ok(out)
}

/// The resolved areas cut out of their straightened pages, by area id, with the file each
/// came from; each page is loaded once.
fn crops(
    source: &ExportSource,
    resolved: &BTreeMap<String, Resolved>,
) -> Result<Vec<(String, DynamicImage, PathBuf)>, String> {
    let mut by_page: BTreeMap<usize, Vec<&str>> = BTreeMap::new();
    for (id, r) in resolved {
        by_page.entry(r.page).or_default().push(id);
    }
    let mut out = Vec::new();
    for (index, ids) in by_page {
        let page = &source.pages[index];
        let Some(path) = &page.image else { continue };
        let image = scanman_image::load(path).map_err(|e| e.to_string())?;
        let straight = scanman_image::straighten(&image, page.rect);
        for id in ids {
            let Some((_, quad)) = page.figures.iter().find(|(f, _)| f == id) else { continue };
            out.push((id.to_owned(), scanman_image::figure_image(&straight, quad), path.clone()));
        }
    }
    Ok(out)
}
