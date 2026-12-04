# Phase 2 notes: Pages stage on macOS

Decisions made while building Phase 2, and what was left for later. The plan
(`rust-rewrite-plan.md`) stays the reference; this file only records the choices it left open.

## scanman-image

- Images are loaded with the `image` crate (PNG, JPEG, TIFF) and turned upright from their
  EXIF orientation, as the Swift version does.
- Resolution is read from PNG `pHYs`, JPEG JFIF or EXIF, and TIFF tags. A quarter turn
  always writes a PNG (written with the `png` crate, since `image` can't write `pHYs`) with
  the old file's resolution, keeping 8/16-bit grey as grey.
- Thumbnails are JPEG (quality 82), kept in memory only (400 by default), keyed by page id,
  image version and size; an older version of a page is dropped when a newer one is made.
- The page check measures on a grey copy at most 1200 px on its longest side, as today.
- **Tilt** comes from a projection profile (no Vision line angles any more): ink inside the
  OCR lines' boxes is summed along lines of each slope from −15° to 15° (0.5° steps, then
  0.05° around the best); the sharpest profile wins. No estimate when there's too little
  ink or no angle stands out (a photo, a smudge), and, as today, only with at least three
  recognized lines. Positive means the lines go down to the right.
- The paper outline (Vision's document segmentation in Swift) isn't measured yet: the
  check's `paperOutline` stays empty. It's only drawn on the scan view and isn't part of any
  rule, so it waits for the image-area work in Phase 4.

## scanman-ocr

- `trait Ocr { fn read(&self, image, dpi, language) -> Result<Reading, OcrError> }`; a
  `Reading` is the lines (normalized, top-left origin, confidence 0…1) and, for `und`, the
  detected language. Stroke thickness isn't measured yet (Phase 4, headings).
- Tesseract through `tesseract-rs` 0.6.1, LSTM engine, automatic page segmentation, the
  scan's own resolution passed on (300 dpi when the file doesn't say). Up to six
  initialized engines are kept for reuse; several pages can be read at once.
- Lines with no letter or digit are dropped: they're Tesseract reading the lid's shadow,
  ruled lines or specks, and would otherwise trigger "text at the edge".
- **Languages offered** (BCP 47 → Tesseract): en eng, fi fin, sv swe, de deu, fr fra,
  es spa, it ita, nl nld, da dan, no/nb/nn nor, et est, pt por, pl pol. Latin script only
  for now, since the bundled detection model reads Latin script; `lingua` is built with
  just these 13 languages.
- **Models**: `tessdata_best` at tag **4.1.0** (its files are identical to the repository's
  head; checked by GitHub blob id), SHA-256 of each kept in `languages.rs` (taken from
  tesseract-rs's pinned table, verified by downloading fin, eng and swe). Downloaded into the
  application's data folder (`.part` file, resumed with a Range request, checked, renamed).
- **Bundled detection models**: `osd` (10.6 MB) and `tessdata_fast` `script/Latin`. The
  plan expected 10–20 MB for both, but `script/Latin` is 89 MB, almost all of it its word
  list (`lstm-word-dawg`, 88.8 MB); the LSTM model itself is 0.45 MB. The quick pass only
  needs the letters, so the bundled copy has the word list dropped: **0.57 MB**
  (byte-identical to what `combine_tessdata` makes). `scanman-tessdata bundled DIR` fetches,
  checks and strips both; `scanman-tessdata download DIR fin …` fetches language models.
- **Detection for `und`**: OSD (legacy engine) gives the script; a non-Latin script with
  confidence ≥ 2 stops with "script not supported". Then the quick Latin pass, `lingua` on
  its text (at least 20 letters, else the quick pass's lines are kept and no language is
  set), then the real pass. A second language with ≥ 30 % of `lingua`'s confidence is read
  along (`fin+swe`) only when its model is already downloaded; a missing first model makes
  the page wait (`OcrError::ModelMissing`). The detected language is stored on the page
  (`Page::detected_language`, new optional field, no format change). OSD's page
  orientation isn't used yet: there's no check for an upside-down page.
- **Hard-to-read threshold recalibrated to 0.75** (was 0.5 for Vision). From generated
  copies of a made-up Finnish page (`tests/read.rs`, mean line confidence → character
  error rate): clean 0.96 → 0 %, 75 dpi 0.93 → 0.4 %, speckled 0.85 → 4 %, smudged
  0.81 → 3 %, speckled 2 % 0.69 → 9 %, broken 0.60 → 16 %, blotted 0.34 → 78 %. Very
  thin or very blurred copies give no lines at all ("no text found"). To check against
  Hannu's real pages on his Mac.
- Tests with real models skip themselves when `target/tessdata` is empty (see
  `tests/read.rs` for the two commands that fill it).

## scanman-scan

- The plan's traits (4.1), with two small differences: `scan` returns the scanner's file
  (`ScannedImage { path, dpi }`, a PNG in a temporary folder that the set then moves in)
  rather than decoded pixels, so nothing is decoded and encoded again and the file keeps
  its resolution; and it takes a `progress` callback. `ScanSession::device()` was added.
- **ImageCaptureCore** (`ica`, the only module allowed `unsafe`; the crate denies it
  otherwise): the device browser, the delegate and the scanner objects live on the main
  thread in a thread-local table and are reached through `dispatch2::run_on_main`; the
  delegate passes what happens to the waiting worker thread over channels. In the
  application the main thread runs Tauri's event loop; the CLI turns the run loop itself
  while its work runs on another thread. Whoever calls the backend must not hold anything
  the main thread could be waiting for (so the Tauri commands that reach it are async).
- Progress comes from polling `scanProgressPercentDone` every 0.4 s; cancel calls
  `cancelScan` and the half-received file is removed.
- A **fake scanner** (`fake`) "scans" the OCR tests' generated pages on an A4 sheet at the
  chosen resolution and colour, with a configurable delay, removable device and injectable
  failures. `SCANMAN_FAKE_SCANNER=1` makes the CLI and the application use it, so the
  application can be tried, and tested here, without touching the real scanner.
- CLI: `scanman-scan list [--open]` and `scanman-scan scan [--dpi N] [--gray|--colour] OUT`.
  `list` without `--open` only lists, without opening a session.

## scanman-app

- `App` (cheap to clone) holds the library, settings and queues behind one mutex; slow work
  (reading, scanning, turning an image, downloading) runs outside it on its own threads:
  two readers, one scanner thread, an autosave ticker, a thread per download.
- **Events** are "this changed, ask again": `Library`, `Set`, `Page`, `Scanned` (with
  `select` for a set's first page or a rescan), plus `Scanner` and `Reading` with their
  views inline, and `Error` with a code the UI words in its language, the page number and
  the technical detail. View models are in `views` (camelCase JSON).
- A set's id is its folder name. Renaming re-points queued work and unsaved typing; a page
  read while its set was renamed finds the set by its new name.
- **Reading queue**: a scanned, turned or rescanned page is queued; opening a set queues its
  unread pages. A result for an image that changed meanwhile is dropped and the page read
  again; a removed page's result is dropped. A page whose language model is missing waits
  ("waiting for fi") and is queued once the download finishes. Scanning never waits for
  reading.
- **Scanner**: "looking" for 8 seconds after start, then "no scanner" until one appears; the
  chosen scanner (settings) or the first found. The session stays open between scans and is
  reopened after a failure. One scan at a time; cancel; a set's first page is selected
  when scanned.
- **Text editing**: the editor sends every change (`edit_page_text`); it's saved by
  `scanman-core`'s `Autosave` rule (0.8 s after typing stops, at most every 10 s), and at
  once when the page is turned, the set renamed, or the application quits. Text equal to
  the recognized text clears the edit.
- **Turning** writes the turned image outside the lock, then swaps it in only if the page
  didn't change meanwhile. Rescan and turn don't ask; the UI asks first, using the page's
  `edited` and `hasAiText` flags.
- Settings for now: resolution, colour, the scanner, and the last language chosen for a
  set, as JSON in the application's configuration folder.
- Tests (`tests/app.rs`) run the whole application with the fake scanner, a fake reader that
  can be held back, and fake models.

## Step 5: the window (`app/`)

- **Name and place**: product "Scanman 2", bundle id `me.hleinone.Scanman2`, library
  `~/Documents/Scanman 2`, so it never touches the Swift version's `~/Documents/Scanman`
  library or settings (plan risk 8). `SCANMAN_LIBRARY` points it elsewhere, and
  `SCANMAN_FAKE_SCANNER=1` uses the fake scanner.
- `src-tauri` is a thin adapter: one async command per `App` method, so none runs on
  the main thread that ImageCaptureCore needs. It forwards every `Event` to the webview as
  `scanman`, and serves page images and thumbnails through the `scanman:` URI scheme.
  Addresses carry the image version, so cached copies are never stale. The detection models
  come from the bundle's `tessdata` resources. In a source checkout they come from
  `target/tessdata/bundled`; run `scanman-tessdata bundled target/tessdata/bundled` first.
- The UI asks for the view models again whenever an event names what changed. It keeps no
  state of its own beyond the selection.
- **Layout**: sets | pages | scan with its check | text.
  - Set menu: Rename and Delete; Delete moves the set to the Trash, after a question.
  - Page menu: Read Again, Rotate Left and Right, Rescan, Move to First or Last, Remove Page.
- **Page reordering** uses pointer events, not HTML drag and drop. Tauri keeps HTML drag and
  drop for file drops on Windows. ⌘-click and ⇧-click select several pages to move together.
- **Edge marks** are drawn in screen pixels just outside the scan, so they show at any zoom.
- **Confirmations**: rescanning a page with hand-corrected text asks first, and so do removing
  a page and deleting a set. Turning a page doesn't ask, because corrected text stays.
- **Text editor** (CodeMirror): text that arrives from outside (a new reading) replaces the
  document only while the editor isn't focused, so typing is never overwritten.
- **Text language**: choosing a language that isn't downloaded shows a Download button with its
  size. Pages that wait for a model are listed under the sets, each with a Download button.
  `LanguageChoice` gained `model` (Tesseract's name) for that. Language names come from
  `Intl.DisplayNames` in the UI's language.
- **Colours** are fixed: blue for the main buttons and the selection, orange for warnings and red
  for errors. They don't follow the system accent (Hannu's Mac uses Graphite).
- **Translations**: `locales/en.ftl` and `fi.ftl` are read with `@fluent/bundle`. The UI's
  language is the first of the system's preferred languages that has a translation, with English
  behind it for anything missing. The wording is taken from the Swift version's
  `Localizable.strings`. `npm run check` runs svelte-check and `scripts/check-locales.mjs`,
  which checks that every translation has the same messages and variables as English.
- The menu bar is Tauri's default macOS menu, in English, for now. It provides Edit (copy and
  paste) for the editor. The plan rebuilds the menus from our own strings in Phase 6.

## Step 6: universal build

- `app/scripts/universal.sh` fetches the two detection models if needed, runs the checks,
  and builds `target/universal-apple-darwin/release/bundle/macos/Scanman 2.app` with
  `tauri build --target universal-apple-darwin`. From a warm cache it takes about 2 minutes.
  It has no Voikko, since spelling comes later as its own helper program.
- Only system libraries are linked (`otool -L`), and the bundle holds both architectures.
- **Size**: 180 MiB. Of that, the binary is 169 MiB and the detection models are 11 MiB.
  Most of the binary is lingua's 13 language models (about 5 MB each, for each
  architecture). Options for later:
  - Load lingua's models from files that are downloaded with each language.
  - Detect from fewer languages.
  - Ship separate arm64 and x86_64 downloads.
  Compression in a zip or DMG makes the download smaller than the bundle.
