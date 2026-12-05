//! Fill Gaps: where a "[?]" Claude left is on the page, for zooming there while it's filled.

use std::sync::Arc;

use scanman_core::gaps::{self, Gap};
use scanman_core::geometry::Rect;
use uuid::Uuid;

use super::App;
use crate::events::{AppError, AppResult, ErrorCode};
use crate::views::GapLocation;

/// Rows of writing are looked for on the page area scaled to this on its long side.
pub(super) const ROWS_SIDE: u32 = 1400;

impl App {
    /// The page's rows of writing: found the first time (slow: the image is loaded), then
    /// kept until its image or area changes.
    pub(super) fn page_rows(&self, set: &str, page: Uuid) -> AppResult<Arc<Vec<Rect>>> {
        let (path, version, rect, cached) = {
            let state = self.lock();
            let (s, p) = state.page(set, page)?;
            let cached = state
                .rows
                .get(&page)
                .filter(|(v, r, _)| *v == p.image_version && *r == p.page_rect())
                .map(|(_, _, rows)| rows.clone());
            (s.image_path(p), p.image_version, p.page_rect(), cached)
        };
        if let Some(rows) = cached {
            return Ok(rows);
        }
        let image = scanman_image::load(&path).map_err(|e| AppError::new(ErrorCode::ImageFailed, e))?;
        let gray = scanman_image::grayscale(&scanman_image::straighten(&image, rect), ROWS_SIDE);
        let rows =
            Arc::new(scanman_core::scan_rows::detect(gray.as_raw(), gray.width() as usize, gray.height() as usize));
        self.lock().rows.insert(page, (version, rect, rows.clone()));
        Ok(rows)
    }

    /// Where the gap at `line`, `column` of `text` (the page's text as being filled) probably
    /// is on the page area. The page's rows of writing are found the first time (slow: the
    /// image is loaded), then kept until its image or area changes.
    pub fn locate_gap(&self, set: &str, page: Uuid, text: &str, line: usize, column: usize) -> AppResult<GapLocation> {
        let ocr: Vec<(String, Rect)> = {
            let state = self.lock();
            let (_, p) = state.page(set, page)?;
            p.ocr_lines.iter().flatten().map(|l| (l.text.clone(), l.bbox)).collect()
        };
        let rows = self.page_rows(set, page)?;
        let lines: Vec<&str> = text.split('\n').collect();
        let gap =
            gaps::find(text).into_iter().find(|g| g.line_index == line && g.column == column).unwrap_or_else(|| Gap {
                number: 0,
                line_index: line,
                line: lines.get(line).copied().unwrap_or_default().to_owned(),
                column,
            });
        let at = gaps::locate(&gap, &lines, &ocr, &rows);
        Ok(GapLocation { row: at.row, focus: at.focus, approximate: at.approximate })
    }
}
