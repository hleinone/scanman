//! Scanman's application, without any UI: the open library and its sets, the scanner and its
//! queue, the reading queue (scanning goes on while pages are read), page checks, text
//! editing with autosave, and every action as a plain method. Changes are announced as
//! `Event`s; the UI then asks for the view models in `views`. A UI (Tauri today) only draws
//! and forwards input.

mod app;
pub mod events;
pub mod settings;
pub mod views;

pub use app::{App, AppConfig, ExportFolder, ExportInfo, ExportWarning, IfThere, ImportedDocument, Models, Sink};
pub use events::{AppError, AppResult, ErrorCode, Event};
pub use settings::{Appearance, Settings};
