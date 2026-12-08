# Scanman in Rust: cross-platform rewrite plan

> **History.** Written while Scanman's Rust version was planned and built (December 2026),
> and not kept up to date since. The README describes the application as it is now.

Status: draft for Hannu's review, 2026-12-03. No code yet.
Scope: rewrite Scanman (Swift/SwiftUI, macOS 14+, version 0.3.1, about 14,800 lines of
source and 5,800 lines of tests) as one application for macOS, Linux and Windows, with a
Rust core.

Wording rule carried over: UI strings say "application" / "sovellus", never "app" / "appi".

---

## 1. Summary of the recommendation

| Area | Recommendation |
|---|---|
| UI | **Tauri 2** (currently 2.13) with a Svelte 5 + TypeScript frontend, CodeMirror 6 for the Markdown editor |
| Core | Cargo workspace of plain Rust crates, no UI dependency, unit tested like today's pure Swift modules |
| Scanning | `Scanner` trait with three backends: ImageCaptureCore (macOS, `objc2-image-capture-core`), SANE (Linux, `pixma` backend), WIA 2.0 (Windows, `windows` crate), plus eSCL for network scanners on all three |
| OCR, print | Tesseract 5 with `tessdata_best` models (`fin` first), via `tesseract-rs` built statically |
| OCR, handwriting | Claude vision, as today (Improve with AI), same prompt and structured output |
| Scan PDF (searchable) | `krilla` or `pdf-writer` directly: scan image plus invisible text (render mode 3) |
| Text PDF (typeset) | **Typst** embedded as a library: Markdown → Typst markup → PDF, with metadata |
| Markdown | `comrak` (CommonMark + GFM, same model as swift-markdown/cmark-gfm) |
| Images | `image` + `imageproc` (rotate, crop, perspective warp, edge and ink analysis) |
| Spelling / hyphens | A separate GPL helper program, `scanman-spell`, downloaded on demand: Voikko for Finnish, `spellbook` + Hunspell dictionaries for the others. Scanman itself stays MIT |
| Language detection | `lingua` (accurate on short text, knows Finnish), limited to the OCR languages offered |
| API key | `keyring` (macOS Keychain, Windows Credential Manager, Linux Secret Service) |
| Settings | `tauri-plugin-store` (JSON in the platform config folder) |
| Localization | Fluent (`.ftl`) files, converted once from today's `Localizable.strings` |
| Packaging | Tauri bundler: signed + notarized `.app`/`.dmg` (Homebrew cask kept), NSIS/MSI on Windows, AppImage + `.deb` + `.rpm` on Linux |
| CI | GitHub Actions matrix: macos-26 (arm64 + x86_64), windows-latest, ubuntu-22.04 |
| Data | A fresh on-disk format of its own (folder per set, JSON manifest + `pages/`), versioned from day one; no compatibility with the Swift version's sets (Hannu's decision) |

---

## 2. What has to carry over (feature inventory)

Taken from the current code (`Sources/Scanman`) and the README. Each row says what replaces
the Apple-only piece.

### 2.1 Library and document sets
- Library root folder, default `~/Documents/Scanman` (Windows: `Documents\Scanman`, Linux:
  `$XDG_DOCUMENTS_DIR/Scanman`), changeable in Settings. Every subfolder is a set.
- Set = folder with `scanman.json` (name, createdAt, text language under the key
  `ocrLanguage`, pages in order, combined document, metadata) and `pages/`.
- New set dialog with text language preselected to the last one chosen (English first, Hannu's choice; today it's Finnish).
  Edit Set (rename, language) with "read all pages again" offer; edited pages keep their text.
- Removing pages/sets and replaced scans go to the Trash/Recycle Bin (`trash` crate).
- Missing image files: page kept, marked **Image missing**.
- Autosave: page edits, document text (shortly after typing stops), details as typed.
- **Text language:** stored as a standard **BCP 47 tag** (`fi-FI`, `sv-SE`, `zh-Hant`, …),
  with `und` ("undetermined") for automatic detection, parsed and validated with a BCP 47
  crate (`icu_locale` or `oxilangtag`), and mapped to Tesseract codes (`fin`, `swe`, …) only
  inside `scanman-ocr`. No compatibility with Apple Vision's codes (`""`, `vi-VT`): Hannu
  decided none is needed.
- **On-disk format:** the Rust version doesn't need to open the Swift version's sets
  (Hannu: still in development, nothing promised). Same idea (one folder per set, a JSON
  manifest and a `pages/` folder) but designed afresh: a `formatVersion` field and
  migrations in Rust from the first release, and one coordinate convention throughout
  (normalized, top-left origin) instead of today's mix of bottom-left for text lines and
  top-left for image areas; PDF drawing flips at export.

### 2.2 Scanning
- Find scanners, pick one, flatbed only, one page per scan, whole glass scanned.
- Resolution (nearest supported to 300/600 dpi) and colour/greyscale from Settings.
- States: looking for scanners, connecting, ready, scanning, failed; cancel; disconnect handling.
- New page goes to the end; a finished scan selects the page only for a set's first page.
- Rescan and Rotate replace the image (old one to Trash) and ask first when the page has
  hand-corrected or AI text.
- Keep scanning while OCR runs (scan and read are independent queues).

### 2.3 Page check ("was the whole page captured?")
Today `PageAnalyzer.evaluate` turns measurements into issues; the measurements come from Vision.

| Check | Today | Rust |
|---|---|---|
| Text at an edge (error) | Vision line boxes | Tesseract line boxes (same rule) |
| Ink at an edge (warning) | own pixel stats | same code, ported |
| Tilt > 2° (warning) | Vision line angles | Tesseract baselines, or a projection-profile deskew estimate |
| Blank / no text / hard to read | dark ratio, Vision confidence | same; Tesseract confidence is 0–100, recalibrate the 0.5 threshold |
| Paper outline | `VNDetectDocumentSegmentationRequest` | own: threshold + largest contour + polygon fit (`imageproc`) |

Dismiss/restore issues, red/orange edge marks on the preview, status in the page list,
export check. The evaluation rules and their tests port 1:1.

### 2.4 Page order and page operations
Drag to reorder, context menu (move, rescan, rotate, remove), thumbnails with a cache.
After combining: pages keep their place in the document until **Reorder Document**; new
pages offered with **Add to Document**; removed pages' sections stay until **Remove from Document**.

### 2.5 Reading (OCR) and structure
- OCR per page in the set's language, results as lines with boxes and confidences.
- `RecognizedText`: lines laid out as Markdown around image areas.
- `HeadingDetection` (short, set apart, bold or larger), `TableDetection` (rows/columns from
  boxes), `TextStyleAnalysis` (stroke thickness, kept only for heading detection),
  `FigureDetection` (dense non-text ink blocks only; Vision saliency is dropped, Hannu's
  decision), `QuadImage` (photo corners: `VNDetectRectanglesRequest` → own
  edge/contour finder; `CIPerspectiveCorrection` → `imageproc` projective warp).
- All of these are pure functions over boxes and pixels today and port well.

### 2.6 AI assist (Claude)
- Settings > AI assist: step-by-step key instructions with links, Save, Remove, **Test Key**.
- **Improve with AI** (page) and **Improve All with AI** (queue, limited concurrency).
- Same system prompt and JSON schema (Markdown text + figures with boxes); same model id and
  headers as `ClaudeAPI.swift` (Messages API via `reqwest` + `serde`).
- **Compare with AI** side by side, **Use AI Text**, sparkles mark in the list.
- **Fill Gaps** for `[?]`: zooms to the estimated row (`ScanRows` + `Gaps.locate`), editor
  with the gap selected, Return = next, Leave as [?], Done (Ctrl/⌘S), Cancel.
- **Suggest details** (`DetailsSuggester`): description, keywords, author and date with
  quoted evidence checked against the text; language from `NLLanguageRecognizer` → `lingua`.
- With Apple Vision gone, the AI step is the only good path for handwriting. That makes it
  more central than today. It stays a manual step (Hannu's decision): such pages are
  suggested, never sent automatically.

### 2.7 Two stages: Pages | Finishing
- Toolbar switch; first switch to Finishing combines after a confirmation.
- `LineJoining`: lines → paragraphs over the whole set, de-hyphenation with real hyphens kept
  (uppercase after, abbreviation before, or the spell checker knows the hyphenated word).
  Today the last rule uses `NSSpellChecker`; it becomes the spelling helper (Voikko for Finnish)
  (it knows compounds like "linja-auto" far better than Hunspell) and Hunspell dictionaries
  for the other languages.
- Page markers "— Page N —", read-only page texts after combining, **Edit in Document**.
- Read Again / Improve with AI / Rescan replace only that page's section, with Undo.
- **Combine Again** (always confirms, undoable).

### 2.8 Editor and preview
- Markdown editor: per-line restyling while typing, headings, emphasis, lists, image tags
  (red when the area isn't marked), Find & Replace, spell checking in the set's language,
  Undo across whole-document changes, Add Image at cursor.
- Markdown preview (full GFM: tables with alignment, task lists, strikethrough, `<u>`),
  "Preview opens where the Markdown was", click in preview selects the image.
- Scroll sync: the scan follows the reading line in the text (`ScrollSync`, `TextPlaces`,
  `DocumentViewSync`, easing with a testable clock); clicking a page goes to its place.
- Zoomable scan view: drag to pan, scroll/pinch to zoom, Fit Page / Fit Width (remembered),
  placement kept between pages (`ScanPlacement`).
- Image areas as four-corner quads: select, move, resize each corner, fit to photo corners,
  remove (✕/Delete), draw new (Escape cancels), one `FigureSelection` state shared by scan,
  text and preview.

### 2.9 Details (metadata)
Title, author, date (`DocumentDate`: day, month or year precision, shown in the UI language),
description, keywords, source, written into every export's metadata, never its text.

### 2.10 Export
One dialog: checkbox per format plus a location (the set's folder by default; both
remembered); everything goes into one folder named after the title.
1. **Searchable PDF of the scans**: scans in document order, each page's section of the
   document text (as plain text, `PlainText`) as an invisible layer. "<title> (original).pdf",
   localized suffix.
2. **PDF from the document text**: typeset A4 with headings, lists, tables, images, page numbers.
3. **Markdown** with a shared `images/` folder (`p3-fig1.jpg`), crops from full-resolution scans.
4. **Web page** (`index.html`) with the same `images/` folder.

### 2.11 Settings, About, localization
- Settings: General (application language, library location), Scanning
  (resolution, colour), AI assist.
- Application language: System Default (the OS's preferred languages, in order) or one of the
  six. When none of the OS's languages is one we have, the UI falls back to **English**; a
  string missing in a translation also falls back to English.
- Application language changes live, without a restart, on all three OSes: the UI strings
  come from Fluent in the frontend, and the menus are rebuilt from our own strings
  (`Menu::set_menu`). Only parts drawn by the OS follow the OS language instead: native file
  dialogs everywhere, and on macOS the Services submenu and the standard About panel's
  fixed labels (our own About window avoids the latter).
- About: name, icon, version, copyright naming the author, MIT License link, website link.
- UI in en, fi, sv, de, fr, es (321 keys each today), with the test that every language has
  the same keys and placeholders. Language names from the OS locale → ICU via `icu_experimental`
  display names, or a small table for the ~10 OCR languages we ship.

### 2.12 Build, signing and release
Today: `build-app.sh` signs with the local "Apple Development" identity so the Documents
permission sticks; `package-release.sh` signs with Developer ID, notarizes with an App Store
Connect API key, staples, zips; the tag-triggered workflow uploads the zip and prints the
cask's `version`/`sha256` for `hleinone/homebrew-tap`.

---

## 3. UI framework: why Tauri

The hard parts of Scanman's UI are a serious text editor (Markdown, spell checking, IME,
undo, find/replace, decorations per line, scroll position mapping), a rendered preview with
tables, and a zoomable image with draggable overlays, all in six languages.

| | Tauri 2 | Slint | egui | Iced | Dioxus (desktop) |
|---|---|---|---|---|---|
| Text editor quality | CodeMirror 6: mature, spell-check hooks, IME, undo, search | basic TextEdit | basic, weak IME | basic (`text_editor` widget) | webview like Tauri, younger |
| Rich preview (tables, images) | HTML/CSS, trivial | manual layout | manual | manual | HTML |
| Zoom/pan image + quad handles | Canvas/SVG, straightforward | possible | possible | possible | possible |
| Native menus, About panel | yes (predefined About item) | partial | no | no | via Tauri-like wry |
| Accessibility | browser engine's | good | limited (AccessKit) | in progress | browser engine's |
| Look | web, can be made native-ish | native-ish | tool-like | custom | web |
| Risk | WebKitGTK quirks on Linux; two languages (Rust + TS) | editor would have to be written | not suited to document editing | editor would have to be written | smaller ecosystem |

**Recommendation: Tauri 2.** The editor and preview decide it: CodeMirror plus HTML gives
today's editor features without writing a text engine, and the preview, website export and
typeset PDF can all come from the same comrak AST. The cost is a TypeScript layer and some
care on Linux (WebKitGTK).

Frontend: Svelte 5 + TypeScript (Hannu's decision: simpler and lighter than React).

The whole window would be Tauri, not only the editor. Mixing a native Rust toolkit with an
embedded webview just for the editor is possible (Slint or egui with a `wry` child view), but
two UI systems in one window double the focus, keyboard, menu, theming and localization work.

### 3.1 Keeping the UI replaceable

The goal is that a later move to another toolkit (for example Slint, once its text editing
matures) means rewriting the views and nothing else:

- **`scanman-app` crate (no UI dependency):** the application's state and behaviour: the open
  library and set, the selected page, the stage, the scan/OCR/AI queues, undo for
  whole-document operations, settings, and every action as a plain Rust method
  (`scan_page`, `read_page`, `combine`, `export`, …). It sends change events and exposes view
  models (serializable structs: page list rows, check marks, export options). Tested with
  `cargo test` and a fake scanner, without any window.
- **Tauri is a thin adapter** (`app/src-tauri`): each command forwards to `scanman-app`, each
  event is forwarded to the webview, plus the Tauri-only parts (menus, windows, dialogs,
  image protocol). Rough target: a few hundred lines, no logic.
- **The frontend only draws and forwards input.** No business rules in Svelte components.
- **View geometry in Rust too:** `ScrollSync`, `TextPlaces`, `ScanPlacement`,
  `FigureEditing` and `FigureSelection` go into a `scanman-view` crate, compiled to
  WebAssembly for the Tauri frontend (called synchronously, so scrolling has no IPC delay)
  and natively for any later Rust UI. They keep UTF-16 offsets, which CodeMirror also uses.
  *Decided in Phase 4 (Hannu, December 2026): the light way for scroll sync. Rust works out
  once per page where each paragraph, heading and image of the page sits on its scan (in
  `scanman-app`, tested), and a small piece of TypeScript moves the scan while the text
  scrolls. No `scanman-view` crate and no WebAssembly for now.*
- **Translations in Fluent** (`.ftl`), read by `fluent-rs` in Rust and `@fluent/bundle` in the
  frontend, so the same files serve any UI.

What a switch would still cost: the views themselves, and above all the Markdown editor
(CodeMirror's features would have to be found or built in the new toolkit). Everything else
stays.

---

## 4. Architecture

```
scanman/
  Cargo.toml                 workspace
  crates/
    scanman-core/            model (Page, PageCheck, Figure, Quad, SetManifest, CombinedDocument,
                             DocumentMetadata, DocumentDate), library + set I/O, autosave,
                             line joining, gaps, page markers, table/heading detection
    scanman-image/           load/rotate/thumbnail, ink stats, paper outline, quad crop/warp,
                             figure detection, stroke analysis
    scanman-ocr/             trait Ocr { fn read(&self, img, lang) -> Vec<TextLine> } + Tesseract impl,
                             language code mapping, tessdata location/download
    scanman-scan/            trait Scanner + backends (cfg(target_os)): ica.rs, sane.rs, wia.rs,
                             escl.rs; a small CLI for hardware testing
    scanman-ai/              Claude client: transcribe, suggest details, test key
    scanman-text/            spelling client (talks to the helper), language detection
    scanman-spell/           the spelling helper program (GPL-2.0-or-later, own licence file):
                             Voikko + spellbook, JSON lines over stdin/stdout
    scanman-export/          comrak AST → HTML, Markdown + images, Typst PDF, scan PDF
    scanman-app/             UI-independent application state, actions, events, view models
    scanman-view/            view geometry (scroll sync, text places, scan placement, image
                             area editing), native and WebAssembly
  app/
    src-tauri/               thin Tauri adapter: commands/events, menus, dialogs, About
    src/                     Svelte + TS: views, CodeMirror editor, scan view, i18n
  locales/                   en.ftl fi.ftl sv.ftl de.ftl fr.ftl es.ftl
  .github/workflows/         ci.yml (all OSes), release.yml
```

### 4.1 Scanner trait

```rust
pub trait ScannerBackend: Send + Sync {
    fn devices(&self) -> Result<Vec<DeviceInfo>>;              // id, name, transport (USB/network)
    fn open(&self, id: &DeviceId) -> Result<Box<dyn ScanSession>>;
    fn watch(&self, tx: Sender<DeviceEvent>);                   // added/removed, where supported
}
pub trait ScanSession: Send {
    fn capabilities(&self) -> Result<Capabilities>;             // resolutions, colour modes, bed size
    fn scan(&mut self, opts: &ScanOptions, cancel: CancelToken) -> Result<RgbImage>;
}
```

- **macOS, ImageCaptureCore** via `objc2-image-capture-core`: same flow as
  `ScannerService.swift` (browser → open session → select flatbed → file-based transfer to a
  temp folder). Delegates need an NSObject subclass with `objc2::define_class!` and must run
  on the main thread's run loop; the session runs there and hands the file over a channel.
- **Linux, SANE** via `libsane` (bindgen over `sane.h`, or the small `sane-scan` crate,
  which is old and would likely be vendored). Device `pixma:04A918A2_…`; options `mode`,
  `resolution`, `tl-x/tl-y/br-x/br-y` set to the full glass. SANE calls block, so they run on
  a worker thread. Hot-plug: poll `sane_get_devices` every few seconds while the scanner
  list is open.
- **Windows, WIA 2.0** via the `windows` crate (`Win32::Devices::ImageAcquisition`:
  `IWiaDevMgr2`, `IWiaItem2`, `IWiaTransfer`), flatbed item, `WIA_IPS_XRES/YRES`,
  `WIA_IPA_DATATYPE`, extent = full bed, PNG/BMP transfer to a stream. Device events via
  `RegisterEventCallbackInterface`. TWAIN is the fallback if WIA turns out flaky with the
  Canon driver (it needs a 32/64-bit DSM and a window handle; more work).
- **eSCL** (all OSes, network scanners): pure Rust, `reqwest` + `quick-xml` + `mdns-sd`.
  Discovery via mDNS `_uscan._tcp` / `_uscans._tcp`; `GET ScannerCapabilities` (resolutions,
  colour modes, platen size), `POST ScanJobs` (flatbed, full platen, resolution, colour,
  PNG or JPEG) → job URL, `GET NextDocument` for the image, `DELETE` to end the job; HTTP 503
  retried while the scanner warms up. Network scanners show up in the same scanner list as
  local ones; when the OS backend and eSCL both find the same device, the OS one is preferred.
  **Tested only against a fake eSCL server in the test suite** (Hannu's TS3300 is USB-only),
  until someone tries it on a real network scanner. Size: S.

### 4.2 Canon TS3300 support (checked)
- **Linux:** SANE's `pixma` backend lists "PIXMA TS3300 Series", USB id `04a9:18a2`,
  status **good**, all resolutions up to 1200 dpi; its note says WiFi isn't working, which
  doesn't matter for USB. Needs sane-backends 1.0.30 or newer (any current distro).
- **Windows:** Canon publishes "TS3300 series MP Drivers" for Windows, which include the
  scanner driver (WIA, plus TWAIN through ScanGear). To be confirmed on a real Windows
  machine in Phase 0, since some Canon users report the TWAIN source missing until the full
  MP Drivers package is installed.
- **macOS:** works today through ImageCaptureCore (Canon's ICA driver or AirScan).

### 4.3 OCR
- `tesseract-rs` with built-in compilation (static Tesseract + Leptonica), so users don't
  install anything. Fallback: `leptess` against a system Tesseract (Linux packages depend on
  `tesseract-ocr`).
- Models: `tessdata_best` for quality (fin ≈ 10–15 MB). **No language models ship with the
  bundle; every language is downloaded** (Hannu's decision); only the two detection models
  are bundled (below) into the application data folder:
  - Source: the `tesseract-ocr/tessdata_best` repository at a pinned release tag, each file
    checked against a SHA-256 kept in the application, so a changed or broken download is
    rejected. Downloads resume and are written atomically (temp file, then rename).
  - When: choosing a language for a set (new set, Edit Set, the toolbar menu) offers the
    download with its size, before any page is read. Settings > Text recognition lists all
    languages with download and remove.
  - The detection models for "Detect automatically" are **bundled**: `osd` and the
    `tessdata_fast` build of `script/Latin` (fast is enough for a rough first pass and much
    smaller than the best build; exact sizes checked in Phase 0, expected around
    10–20 MB together).
  - Without the model (offline, download failed) pages wait in the reading queue marked
    "Language not downloaded", and scanning still works; reading starts once it's there.
  - First launch: the welcome screen offers English (the default text language) right away,
    with a choice to pick another language instead.
- Result level: lines with word boxes and confidences (`ResultIterator`), converted to
  `TextLine` (normalized, top-left origin).
- "Detect automatically" **detects first, then reads** (Hannu's choice), per page:
  1. Tesseract OSD (`osd.traineddata`) finds the script (Latin, Cyrillic, …) and the page's
     orientation.
  2. A quick pass with that script's model (`script/Latin` reads ä, ö, å and the other
     Latin letters of every language) gives rough text.
  3. `lingua`, limited to the languages Scanman offers, picks the language from that text.
  4. The real pass runs with that language's model. If it isn't downloaded yet, the page
     waits and the download is offered. If two languages score close (a mixed page), both
     models are used together (`fin+swe`).
  The detected language is stored with the page and shown next to its text, so a wrong
  guess is easy to see and fix with Read Again in a chosen language.
- `ocrs` (pure Rust) was considered; its models are Latin/English only today, so it isn't
  an option for Finnish yet. Worth re-checking later because it would remove the C++ build.
- Expectation to verify in Phase 0: Tesseract is good on clean Finnish print and
  typewriter text, somewhat weaker than Vision on poor copies, and useless on handwriting.
  Handwriting **and poor copies** go to Claude (Hannu's decision). A poor copy is found
  from Tesseract's own result: low mean word confidence (the page check's "hard to read"),
  many words not in the spelling dictionary, or little text on a page with a lot of ink.
  Such pages get an **Improve with AI** suggestion in their check, and **Improve All with
  AI** includes them; the thresholds are tuned on the Phase 0 pages.

### 4.4 PDF
- **Scan PDF:** per page, the scan image at its physical size plus the page's text drawn
  invisibly (PDF text render mode 3), each line scaled horizontally to its OCR box as
  `PDFExporter.swift` does. `krilla` (0.8) handles fonts, subsetting, images and metadata but
  doesn't expose render mode 3 publicly; options are a tiny patch/upstream PR to krilla, or
  `pdf-writer` + `subsetter` directly for this one export (about 300 lines). Decide in Phase 0.
- **Text PDF:** Typst as a library (`typst` 0.15 + `typst-pdf`; `typst-as-lib` simplifies the
  `World`). The comrak AST is converted to Typst markup (headings, lists, tables with
  alignment, quotes, code, images from cropped figures, page numbers, A4), with title,
  author, keywords and date set via `#set document(...)`. Fonts bundled (for example
  Source Serif 4 + Source Sans 3) so output looks the same on every OS.

### 4.5 Spelling (Hannu's decision: a separate, downloaded GPL helper)
- **`scanman-spell`**: a small separate program, GPL-2.0-or-later, its own crate with its
  own licence file, published as its own download in the GitHub releases (built per
  platform, signed and notarized on macOS). Scanman starts it as a child process and talks
  JSON lines over stdin/stdout: `check(words)`, `suggest(word)`, and `known_hyphenated(word)`
  for line joining. Separate programs talking over pipes are separate works, so Scanman
  stays MIT; nothing GPL is in Scanman's bundle.
- Engines inside the helper: Voikko (libvoikko + the Finnish dictionary, linked statically)
  for Finnish; `spellbook` with Hunspell dictionaries for sv/de/fr/es/en and others.
- **Downloads:** the helper and each language's dictionary are fetched the first time
  spelling in that language is turned on (Settings > Spelling, or a prompt in the editor),
  like the OCR models: pinned versions, SHA-256 checked. Dictionary licences vary
  (German GPL, Swedish LGPL, French MPL, Spanish GPL/LGPL/MPL, English permissive; to be
  verified one by one) and are shown with each download.
- **Without the helper:** no squiggles; line joining keeps only the rules that need no
  dictionary (uppercase after the hyphen, abbreviation before it).
- The webview's own spell checker is off, so all three OSes behave the same.
- Own small libvoikko binding inside the helper (voikko-rs 1.1.0 has a dictionary-path bug,
  see Phase 0); `unsafe` stays confined to that crate.

### 4.6 Frontend ↔ core
- Tauri commands for actions (`scan_page`, `read_page`, `improve_with_ai`, `combine`,
  `export`, …) and events for progress (scan state, OCR queue, AI queue).
- Images served through a custom protocol (`scanman://page/<set>/<page>?v=<imageVersion>`)
  so the webview streams them without base64.
- Undo: CodeMirror's history for text; whole-document operations (Combine Again, replace a
  section) as single transactions, matching today's "one recursive undo".

---

## 5. Phases and milestones

Sizes are relative (S < M < L), not calendar promises.

**Phase 0: Spikes (M).** Each ends with a short note and a yes/no.
1. Scan CLI on all three OSes with the TS3300 over USB (ICA, SANE, WIA), set up as in 5.1.
2. Tesseract vs. today's Vision on ~10 of Hannu's typical printed pages, compared locally
   on his Mac (no document text leaves the machine or enters the repo).
3. Scan PDF with invisible text: searchable and copyable in Preview, Acrobat, Firefox, Edge.
4. Typst PDF from a sample Markdown with a table and an image.
5. Tauri window with CodeMirror (Finnish spelling via Voikko) and a pan/zoom scan view with a
   draggable quad, on macOS, Windows and Ubuntu (WebKitGTK).
6. Universal macOS build: Tesseract, Leptonica and libvoikko for arm64 + x86_64, joined
   with `lipo`, launched under Rosetta.

**Phase 1: Core and data (M).** Workspace, model types, manifest read/write with a format
version and migration hook (round-trip tests on fixtures with made-up text), library,
set create/rename/delete-to-trash, page add/move/remove/rotate, autosave. Port the pure
tests (`MetadataTests`, `DocumentDateTests`, `PageCheckTests`, `LineJoiningTests`,
`GapsTests`, `TableTests`, `HeadingTests`, …).

**Phase 2: Pages stage on macOS (L).** Tauri shell, set list, page list with thumbnails and
drag reorder, scan view, ImageCaptureCore backend, page check with edge marks and dismiss,
Tesseract reading queue, page text editing. Milestone: Hannu can scan and read a set on his
Mac with the Rust version.

**Phase 3: AI assist (M).** Key in keyring, Settings section, Test Key, Improve with AI
(single and queue), compare, Use AI Text, Fill Gaps, details suggestion.

**Phase 4: Finishing stage (L).** Spelling helper and its downloads; combine + line joining, page markers, editor
with styling, find/replace, spelling, preview, scroll sync, image areas (detect, draw, edit,
fit to photo corners), section replace with undo, Add/Remove from Document, Reorder Document.
The Details sheet (§2.9) with its ✦ Suggest button, on the engine Phase 3 built (Hannu's choice).

**Phase 5: Exports (M).** Export dialog, the four formats, metadata, localized file names.

**Phase 6: Localization, Settings, About (S).** `.strings` → `.ftl` conversion script, key
parity test, application language switched live (no restart), About window, menus.

**Phase 7: Linux and Windows (L).** SANE, WIA and eSCL backends (eSCL with a fake-server
test suite), platform paths, tessdata and
dictionary locations, the spelling helper built for each OS, WebKitGTK fixes, installers.

**Phase 8: Release pipeline (M).** CI on all three OSes, signed/notarized macOS build,
Homebrew cask switched to the Tauri `.app` (same bundle id `me.hleinone.Scanman`, so
settings and permissions carry over), Windows and Linux artifacts on the GitHub release.

**Phase 9: Parity check and switch-over (S).** Walk through this inventory, Hannu tests on
real sets, then the Swift sources are removed (kept in git history) and 1.0 is tagged.

During the rewrite the Swift version stays the one Hannu uses; it gets fixes only.


### 5.1 Test setup

| Need | Where | Why |
|---|---|---|
| Linux UI and scanning | **ARM64 Linux VM on the Mac** (UTM, free, or Parallels/VMware Fusion) with the TS3300 passed through over USB; a real Linux machine for a final check | SANE's `pixma` driver is open source and runs on ARM64, so a VM is enough day to day |
| Windows UI | ARM64 Windows 11 VM on the Mac | WebView2 and the UI behave the same as on x64 |
| Windows scanning | **real x64 Windows PC** | Canon's MP Drivers are x86/x64 only and don't install on Windows on ARM (Canon's forums have many such reports), and Apple silicon can't run an x64 Windows VM at usable speed |
| Release builds | GitHub's x64/arm64 runners | |

USB passthrough to a VM sometimes trips on scanners' long bulk transfers; if scans stall in
the VM, the real Linux machine is the fallback.

---

## 6. Packaging and CI

| | macOS | Windows | Linux |
|---|---|---|---|
| Bundle | `.app` in `.zip` for the cask, `.dmg` optional; universal (arm64 + x86_64), arm64 only as the fallback | NSIS `.exe` (and/or MSI), WebView2 bootstrapper | AppImage + `.deb` (Hannu's decision); `.rpm`/Flatpak/AUR only if asked |
| Signing | Developer ID + hardened runtime + notarization (Tauri reads `APPLE_SIGNING_IDENTITY`, `APPLE_API_KEY`, `APPLE_API_ISSUER`); the existing secrets are reused | unsigned at first (Hannu's decision; SmartScreen warning), Azure Trusted Signing (about $10/month) later if wanted | none needed (optional GPG for repos) |
| Native deps | Tesseract static | Tesseract static | libsane from the distro; Tesseract static |
| Spelling helper | separate signed + notarized download (libvoikko static inside) | separate download | separate download |
| Distribution | Homebrew cask in `hleinone/tap` (workflow can open the bump PR itself) | GitHub release; winget later | GitHub release |

CI: `cargo test` + `cargo clippy` + Vitest on all three runners for every push; release on
`v*` tags builds all bundles, signs, notarizes, uploads, and prints the cask values as today.


---

## 7. Risks

1. **OCR quality drop on print.** Tesseract is likely weaker than Vision on poor copies.
   Mitigation: Phase 0 comparison on real pages; preprocessing (deskew, binarize at 300 dpi);
   `tessdata_best`; pages Tesseract reads poorly are suggested for Claude, as handwriting is.
2. **Handwriting depends on a paid API.** Vision was poor anyway, but now there's no free
   offline fallback at all. Mitigation: clear cost hints, queue limits; revisit local
   handwriting models later (TrOCR-class models are too weak for Finnish today).
3. **Scanner backends are the least testable part.** Three APIs, one physical scanner.
   Mitigation: a scan CLI per backend, a fake backend for UI tests, Phase 0 on real hardware.
4. **Windows Canon driver behaviour** (WIA vs. TWAIN availability). Mitigation: Phase 0
   check; TWAIN backend as plan B.
5. **WebKitGTK** on Linux: rendering and performance quirks, older WebKit on old distros.
   Mitigation: test on Ubuntu 22.04/24.04 and Fedora early; target recent distros only.
6. **Native C/C++ dependencies** (Tesseract, Leptonica, libvoikko, libsane) complicate
   builds and licences. Mitigation: static Tesseract via `tesseract-rs` (Apache-2.0),
   libvoikko only inside the separate GPL spelling helper (open question 12), documented third-party licences in
   About/README.
7. **Editor parity.** Today's NSTextView editor has many small behaviours (per-line
   restyling, page markers drawn differently, scroll sync). Mitigation: CodeMirror
   decorations and the ported view-geometry modules (`scanman-view`) with their tests.
8. **Two code bases during the transition.** Mitigation: freeze Swift features. The two
   versions keep separate libraries (separate default folders, `Scanman` vs. a new name
   such as `Scanman 2` until 1.0), so neither can damage the other's sets.
9. **Privacy rule.** No text from Hannu's documents in the repo, fixtures, docs or commit
   messages; Phase 0 OCR comparisons stay on his machine.

---

## 8. Open questions for Hannu

1. ~~Test machines~~ Answered: both a Windows PC and a Linux machine can be arranged. Test
   setup in section 5.1. Linux target: Ubuntu 24.04 LTS (fits the `.deb`), unless Hannu
   prefers another.
2. ~~Repository~~ Decided: same repository, on a `rust` branch (Cargo workspace next to the
   Swift package; Swift removed at 1.0).
3. ~~Existing libraries~~ Decided: not needed; the Rust version gets its own format (2.1).
4. ~~Windows signing~~ Decided: unsigned Windows builds at first (SmartScreen warns on
   install; the README says how to get past it). Signing can be added to the release
   workflow later without other changes.
5. ~~Intel Macs~~ Decided: universal binary unless it complicates things too much. Tauri
   builds it directly (`--target universal-apple-darwin`); the extra work is the native
   libraries: static Tesseract/Leptonica and libvoikko built for both architectures and
   joined with `lipo`. Checked in Phase 0 on an Apple silicon runner (cross-compiling to
   x86_64) and smoke-tested under Rosetta. If the C++ cross-build turns out fragile, ship
   arm64 only and revisit.
6. ~~AI by default~~ Decided: Improve with AI stays a manual step; pages that need it are
   only suggested, never sent automatically.
7. ~~OCR languages~~ Decided: no models in the bundle, all downloadable (section 4.3).
8. ~~Linux formats~~ Decided: AppImage + `.deb` only. `.rpm`, Flatpak and AUR later, if
   anyone asks.
9. ~~Frontend framework~~ Decided: Svelte 5 + TypeScript.
10. ~~Experimental emphasis detection~~ Decided: dropped. Stroke thickness stays for headings;
    emphasis in body text comes from Improve with AI.
11. ~~Vision-only extras~~ Decided: image areas come from the ink-block finder and Claude's
    figures only; no saliency detector.
12. ~~Voikko's licence~~ Decided (revised 2026-12-03): Voikko and all spelling dictionaries
    live in a separate GPL helper program downloaded on demand (4.5). Scanman stays MIT and
    its bundle carries nothing GPL.

---

## 9. Not carried over (on purpose)
- Apple Vision OCR, saliency and document segmentation (replaced as above).
- The experimental emphasis detection setting (bold, italic and underline from pixels).
- `NSSpellChecker`, `NaturalLanguage`, Core Image, Core Text/TextKit PDF layout.
- Reading the Swift version's sets and settings (`scanman.json` of today, `UserDefaults`,
  the Keychain item): not needed. The API key is entered again once.
