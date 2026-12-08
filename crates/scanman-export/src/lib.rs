//! The document text out of Scanman: rendered as HTML for the preview, and the exports
//! (a searchable PDF of the scans, a typeset PDF of the text, Markdown with its images, and
//! a web page), all on the same comrak parse. Pure: the application gathers the set's text,
//! pages and crops and writes the files.

pub mod figures;
mod fonts;
pub mod markdown;
pub mod plan;
pub mod preview;
pub mod scan_pdf;
pub mod text_pdf;
pub mod website;

pub use figures::{Resolved, resolve};
pub use plan::{Existing, Format, Plan, Words};

/// The comrak options every export parses the document text with: CommonMark with GitHub's
/// tables, task lists, strikethrough and autolinks, raw HTML kept as text.
pub(crate) fn options() -> comrak::Options<'static> {
    let mut options = comrak::Options::default();
    options.extension.strikethrough = true;
    options.extension.table = true;
    options.extension.autolink = true;
    options.extension.tasklist = true;
    options.render.escape = true;
    options
}
