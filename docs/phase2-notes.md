# Phase 2 notes: Pages stage on macOS

> **History.** Written while Scanman's Rust version was planned and built (December 2026),
> and not kept up to date since. The README describes the application as it is now.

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
  for now, since the bundled detection model reads Latin script; `lingua` knows
  just these 13 languages, and reads each one's data once it's downloaded (see "Detection
  data per language" below).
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
  set), then the real pass. `lingua` chooses only among downloaded languages, so the models
  for the result are always there. A second language with ≥ 30 % of `lingua`'s confidence is
  read along (`fin+swe`). The detected language is stored on the page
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

- **Name and place**: product "Scanman", bundle id `me.hleinone.Scanman` (the Swift
  version's, since 0.4.0 replaces it; until 2026-12-08 it was "Scanman 2" with an id of its
  own), library `~/Documents/Scanman` (`~/Documents/Scanman 2` until 2026-12-08). The Swift
  version's sets there have manifests without a format version: they're refused, left
  untouched and not listed (plan risk 8). `SCANMAN_LIBRARY` points it elsewhere, and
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
- **Text language**: one menu; missing languages download when a page needs them (see "One
  language control" below). Language names come from `Intl.DisplayNames` in the UI's language.
  `LanguageChoice` has `model` (Tesseract's name) for downloads.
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
  and builds `target/universal-apple-darwin/release/bundle/macos/Scanman.app` with
  `tauri build --target universal-apple-darwin`. From a warm cache it takes about 2 minutes.
  It has no Voikko, since spelling comes later as its own helper program.
- Only system libraries are linked (`otool -L`), and the bundle holds both architectures.
- **Size**: 54 MiB now (21 MB zipped). The first build was 180 MiB; most of that was
  lingua's 13 language models, about 5 MB each, compiled in once for each architecture. Hannu chose to download them with each
  language instead (below).

## Detection data per language (Hannu's choice)

- `vendor/lingua` is lingua 1.8.0 (Apache-2.0) changed to read its models from a folder
  instead of compiling them in. `lingua::set_models_directory` names the folder, which holds
  one subfolder per language (`fi/ngrams.fst`, …). Only `src/file.rs`, `src/lib.rs` and
  `Cargo.toml` differ from upstream; `vendor/lingua/README-SCANMAN.md` lists the changes. It
  is outside the workspace, so the workspace lints don't apply to it.
- **The download**: each language's data is the `models` folder of its
  `lingua-<language>-language-model` 1.3.0 crate.
  - The crate comes from static.crates.io, pinned, and is checked against the SHA-256 that
    crates.io and `Cargo.lock` record (`languages::DETECTION`). Its three `.fst` files are
    unpacked into `<downloads>/lingua/<ISO 639-1>/`, then put in place with a rename.
  - Each download is 2.2–3.8 MB compressed and about 5 MB unpacked. The files match the ones
    the crate compiled in byte for byte.
- **One download per language**: downloading a language fetches whatever is missing of its
  Tesseract model and its detection data. A language counts as downloaded only when both are
  there. The sizes shown are what's left to download. A Tesseract model downloaded before this
  change (only on the development machine) gets its detection data the next time the language
  is downloaded.
- **"Detect automatically"** chooses among the downloaded languages: the quick Latin pass,
  then lingua restricted to those languages.
  - With one language downloaded, every page is read in it.
  - With none, reading stops with `NoDetectionLanguages`. If a download is running, the page
    waits for it instead.
  - A detector is cached per set of downloaded languages and rebuilt when the set changes.

## Language packs (Hannu's choice)

This replaces the earlier "one language control, downloads on demand" design.

- **A language pack** is everything a language needs:
  - its Tesseract model
  - its lingua detection data
  - a spelling part
- Downloading a pack fetches the parts that are missing, each one pinned and checked by
  SHA-256. Removing a pack deletes all of its parts (`ModelStore::remove`). A pack counts as
  downloaded only when every part is there.
- **Spelling is a placeholder for now.** `scanman-spell` doesn't exist yet.
  - `ModelStore::spelling_dir()` (`<downloads>/spelling/<tag>/`) is where dictionaries will go.
  - `has_spelling()` returns true and is marked as a TODO for the spell-helper phase
    (plan 4.5).
  - When that phase adds dictionaries, they come with the same download, and packs downloaded
    before then get their spelling part the next time they're downloaded.
- **Nothing is downloaded without being asked.**
  - A page whose pack is missing waits. It's never fetched by itself; `finish_reading` only
    puts it in the waiting list.
  - The reading list on the left says "Pages wait for the Finnish language pack" and offers a
    **Download (14 MB)** button.
  - The toolbar says the same next to the language menu.
  - A failed download shows **Retry**.
- **The Text language menu** lists:
  - "Detect automatically", which chooses among all downloaded packs. It's disabled with a
    hint below two packs.
  - the downloaded languages only. A set whose pack was removed keeps its language, shown
    disabled as "Finnish (not downloaded)".
  - after a separator, **Manage languages…**
- **Manage languages** is a window listing every supported language.
  - Each row shows its state: size, downloading with progress, downloaded with **Remove**, or
    failed with **Retry**.
  - Ticking languages and pressing **Download** fetches them all.
  - It opens from the language menu and from the application menu (**Manage Languages…**, after
    About). The application menu item is in English for now; menus get translated with the
    Settings work in Phase 6.
  - Removing a pack that a set uses is allowed. That set's new pages then wait until it's
    downloaded again.
- **A fresh install** opens Manage languages on first launch with the UI's language ticked
  (English if Scanman has no translation for it). A new set starts in the last language used
  if its pack is still downloaded, else the first downloaded one. With none, the New Set dialog
  points to Manage languages.

## The page area, pan limit and editor font (Hannu's feedback after a real scan)

- **Pan limit**:
  - A scan smaller than the view stays wholly inside it.
  - A larger one can be pulled at most 40 px past its edges.
  - The limit applies to dragging, scrolling and trackpad panning, zoom at the cursor, and
    resizing the window.
- **The page area** (`Page.crop`, `Page.fitted`; `PageRect` in `scanman-core::geometry`) is a
  rectangle on the scan that may be turned. Its stored values:
  - the centre (normalized, top-left origin)
  - the size along its own sides, as shares of the scan's width and height
  - `angle`, in degrees clockwise
  Both fields are additive with serde defaults, so `formatVersion` stays 1: an older manifest
  just has no area yet.
  - **Non-destructive.** The scan is kept whole. Reading, the page check and the thumbnail use
    the straightened inside (`scanman_image::straighten`, bilinear; unturned areas are cut out
    exactly). Exports will too when they arrive.
  - OCR line boxes and the check's edges are relative to the straightened area. A Text-at-edge
    error can now also mean the area cuts through text, so its wording says "Widen the page
    area, or move the page and rescan".
  - **Changing the area re-reads the page by itself**; hand-edited text stays. A reading that
    started before the change is thrown away and run again.
  - **Turning the page a quarter turn turns the area with it.** A rescan starts it over.
  - The area is kept inside the scan (`PageRect::clamped`) and is at least 5 % of the scan's
    shorter side; the angle is limited to ±45°.
- **Fitting** (`scanman_image::fit_page`) runs the first time a page is read, and again after
  **Reset to Detected**. It works on a grey copy whose longest side is 1000 px, ignoring a rim
  1.2 % wide along the scan's edges, where the lid's shadow often is.
  1. **Paper edge**: cells that differ from the lid's grey by more than 14 levels.
     - When they cover at least 10 % of the scan and fill at least 80 % of their outline, they
       are the paper.
     - The area is the smallest turned rectangle around them.
  2. **Around the text**: used when white paper on a white lid doesn't stand out.
     - The angle comes from the text lines (the page check's projection profile).
     - The area is fitted around the ink with a 3 % margin. 0.1 % of the ink is trimmed at
       each end, so dust doesn't stretch it.
  3. **Whole scan**: when neither finds anything.
  - The method used is stored with the area and shown in the view, so it can say "Fitted to the
    paper edge", "Fitted to the text; check the edges" or "Set by hand".
  - Tests use made-up scans: grey paper on a white lid and white paper on a white lid, each at
    several angles, plus a blank scan and a straightening check.
  - Pages read before this change get fitted the next time they're read (Read Again).
- **In the view**:
  - Outside the area is dimmed.
  - The edge marks run along the area's sides.
  - **Page Area** in the zoom bar shows handles: corners and side midpoints resize, dragging
    inside moves, and the round handle above turns it.
  - Turning finely: type the angle, or press Option-←/→ (0.1°, with Shift 1°). With Shift while
    dragging the round handle, the angle snaps to half degrees.
  - Each change is saved when the drag ends.
  - When the area was fitted to the text, the Page Area button carries a ⚠︎.
- **Dev profile**: `scanman-image` and `image` are built optimized in dev and tests too. The fit
  took 2 s unoptimized, 70 ms optimized.
- **Text editor**: it uses the system monospace font, and the pointer is a text cursor over the
  text.
- **"No scanners found"**: the Canon was neither on USB nor on the network, and Bonjour showed
  no printer or scanner at all. It had been unplugged. The application picks a scanner up by
  itself when it appears, so nothing changed here.

## Zooming with ⌘ and scroll (Hannu's choice)

- **Scrolling pans**, with a mouse wheel and with a trackpad's two fingers alike.
- **⌘ held (Ctrl on Windows and Linux) zooms at the pointer**, within the pan limit, and so does
  a pinch, which arrives as a wheel event with ctrlKey. Hannu preferred this to a plain wheel
  zooming. That was tried in f72c6cd, which this replaces.
- With the key held:
  - A mouse wheel notch zooms ×1.2 (at most 4 notches an event).
  - A notch is deltaMode line or page, or WebKit/Chromium's legacy `wheelDeltaY` as a whole
    multiple of 120 with no deltaX.
  - Anything else (a pinch, a trackpad) zooms smoothly by its pixel delta.
- The logic is in `app/src/lib/wheel.ts`, tested with `node --test tests/` (part of
  `npm run check`).
- The hint, on the scan and on the zoom percentage, names the key for the platform.

## Room to edit the page area (Hannu's feedback)

- **The pan limit is looser now.**
  - A scan smaller than the view can go anywhere inside it.
  - A larger one can be pulled past each edge by the bar on that side (the page-area bar at the
    top while editing, the zoom bar at the bottom) plus 48 px, so its edges and the page area's
    handles can be brought clear of the bars.
  - While Page Area is on, the scan can be pulled as far as half the view on every side.
  - It still can't be lost.
- **Fit Page fits the scan between the bars**, and does so again when Page Area is switched on
  or off.
- **Dragging a handle within 32 px of the view's edge** (or of a bar) scrolls the scan along, up
  to 12 px a frame, so the handle can be taken past what was in view.

## Only the page outside Page Area (Hannu's suggestion)

- **Outside Page Area, the view shows only the page**: the straightened inside of its area, as
  reading sees it.
  - The scan is turned back and moved under a clipping box: a scan point P is drawn at
    R(−angle)(P − the area's top-left corner).
  - Fit Page, Fit Width, the zoom percentage and the pan limit all go by the page.
  - The edge marks run along the page's sides.
- **Page Area shows the whole scan with the area on it**, as before.
  - Switching keeps the point in the middle of the view where it was, on the page or the scan.
  - Fit Page and Fit Width fit again when they were chosen.
  - A new or reset area is fitted again.

## Why a small turn changed the recognized text (diagnosis)

Hannu's test page, read locally at several angles and areas (counts only, nothing kept), is
mostly a picture with a little print.

**What it showed:**
- The main line of print was read in every case.
- What changed from angle to angle were small fragments: small print, sideways print and
  barcode digits, and junk lines from the picture and barcode, often at low confidence. Each
  read found 1–9 lines.

**No bug in the pipeline was found:**
- 0° and 0.001° give identical results, so bilinear resampling isn't the cause (an unturned
  area is cut out exactly).
- Nothing is scaled down.
- The scan's 300 dpi is passed to Tesseract for the cut-out too.
- Lines are dropped only when they have no letter or digit, and nothing is filtered by the
  area.

**The cause is inherent to the page:**
- On such a page, Tesseract's automatic layout analysis (PSM_AUTO) decides by small margins
  which bits are text and which are picture, so turning by a fraction of a degree tips some
  of them either way.
- A line that runs into a dark paper edge left inside the area also picks up stray `|`/`=`
  characters.
- Pages of ordinary text don't behave like this.

**Possible follow-ups:**
- Drop very short low-confidence lines as picture noise. Hannu: "Not yet", a later idea.
- Fit to the paper's edge on dark covers: this page's paper wasn't found, because its white
  parts don't stand out from the lid, so it was fitted around the ink.

## Edges: only where the scanner may have cut the page off (Hannu's feedback)

The ink-at-edge warning showed on most edges of most pages: the lid's shadow, a dark scanner
rim and pictures printed to the paper's edge all counted. Its point is to catch a page the
scanner cut off, so:
- **An edge can warn only where the page area reaches the scan's border** on that side,
  within 0.4% of the scan's shorter side (about 10 px at 300 dpi). Where the area sits inside
  the scan with a margin, the whole page is on the glass, and that edge never warns, for text
  or for ink.
- **Real ink across a meaningful length:** the share of the side's length with dark pixels in
  a band just inside the edge, past a 1.2% rim (the scanner's dark rim, the lid's shadow),
  must be over 5%.
- Text from OCR touching such an edge is still the stronger warning (error).
- Wording: "The page may continue past the scanner's {edge} edge. Check that nothing is cut
  off, and move the page if needed." The "widen the page area" advice is gone: widening the
  area can't bring back what the scanner never saw.
- Only edges that warn get marks in the view (as before: marks come from the issues).
- Existing pages get the new check on Read Again.
- Tests (made-up images): a page inside the glass with a picture running to its edge gives no
  warning; print running off the glass is flagged on that side.

## Editing the page area: one Done, ⌥ to turn, Reset (Hannu's feedback)

- **No moving by dragging inside the area:** it got in the way. Dragging anywhere pans the
  scan, inside the area too; the area changes only by its handles.
- **One way to confirm:** while editing, the zoom bar's Page Area button becomes a filled
  "Done" (fixed accent colour), and the Done in the page-area bar is gone. Esc cancels: an
  area set by hand goes back to how it was, an area that was fitted is fitted again.
- **Turning:** drag a corner with ⌥ (Option; Alt elsewhere) held to turn the area around its
  centre; Shift as well snaps to half degrees. The round turn handle is gone. The Angle field
  and ⌥-←/→ stay. The bar says "Drag a corner with ⌥ held to turn".
- **Reset** is a real (bordered) button in the page-area bar, with the tooltip "Fit to the
  detected page again". "Set by hand." stays as status text.

### Why edge warnings showed with the area inside the scan

Hannu's hand-set area on the dark cover (numbers only were read):
- **Left:** stale. The page's check was kept while it was read again with the new area, so
  the warning from the fitted area (which reached the scan's left border) showed meanwhile.
  Now setting or resetting the area forgets the check; the new one comes with the reading.
- **Top:** the hand-set area's top was about 10 px from the scan's top, turned −0.6°, so one
  corner touched the border, and the old rule counted the nearest corner within 0.4%
  (10 px). The dark cover then counted as ink there. Now a side counts by its middle, within
  0.2% (about 5 px at 300 dpi): a turned area whose corner alone touches the border is
  inside. Checked against that area: neither side reaches the border now.

**Turn cursor (Hannu's request):** with ⌥ held, a corner handle shows its own turn cursor: a
quarter-circle arrow round the outside of that corner, pointing both ways (one inline SVG drawn
for the top-left corner, turned 90° per corner and by the area's angle in 15° steps; black,
outlined in white with a soft shadow, 1x and 2x, the resize cursor as fallback). It follows ⌥
being pressed or released while hovering (keys and the pointer's modifier state) and stays
for the whole ⌥-drag, even off the handle.

# Phase 3: AI assist

## (a) The key in Settings

- **Crate `scanman-ai`:** the Claude API over plain HTTP (no official Rust SDK). It uses
  `ureq` (blocking) rather than `reqwest`: `ureq` is already used for the language pack
  downloads, and the application calls the API from its own worker threads, so an async
  client would add a runtime for nothing. Same request shape either way.
- **Constants as in the Swift version:** model `claude-opus-5-5`, `anthropic-version`
  `2026-10-21`, `anthropic-beta: server-side-fallback-2026-07-01` on Messages requests.
- **Errors are typed:** 401 bad key, 403 not allowed, 429 rate limited, 5xx/529 busy, other
  HTTP, connection, refusal (with its category), cut off at `max_tokens`, unreadable reply,
  cancelled, keyring. Each has en/fi wording; the API's own message goes along as detail.
- **Retries:** 429 and 5xx (529 included) are tried again at most twice, after the server's
  `retry-after` (else 2 s, then 4 s; at most 60 s), and a cancel stops the wait.
- **Test Key** looks the model up (`GET /v1/models/claude-opus-5-5`): no generation, no cost,
  and it shows the key may use the model. (The Swift version sent a tiny generation.)
- **The key** is kept with the `keyring` crate (Keychain, Credential Manager, Secret Service),
  service "Scanman", account `anthropic-api-key` (the Swift version's was service
  `me.hleinone.Scanman`, so they don't share it); never in files, settings, manifests or
  logs. It's read once and kept in memory. Whether one is saved is found without reading the
  secret (Keychain attributes only), so opening Settings asks no permission.
- **No taking over the Swift version's key.** An earlier build offered "Use the Key from
  Scanman"; Hannu had it removed: the key is added in Settings like any new one.
- **Backwards compatibility needs Hannu's OK first.** Features that carry things over from
  the Swift version (keys, settings, data) aren't added without asking him.
- **Keychain prompts on new builds:** the builds are signed ad hoc, so each new build is a
  different application to the Keychain, and reading the saved key asks permission again
  ("Always Allow" lasts until the next build). Signed releases won't have this.
- **Settings** opens from the application menu (Settings…, ⌘,), a sheet with only AI assist
  for now (the full Settings window is Phase 6). Links to the Console open in the browser
  through a command that knows only those three addresses. The AI purple is `--ai` #af52de.
- **Tests** use a small mock HTTP server in `scanman-ai` (feature `mock`) with made-up keys
  and replies; no test calls the real API.

## (b) Improve with AI, compare, Use AI Text

- **The request** is the Swift version's: its system prompt and JSON schema (`output_config`
  with `effort: high` and `format: json_schema`), the page's current text as a hint and the
  language by name ("detect it" for `und`, the detected language when there is one). No
  thinking, temperature, prefill or `output_format`. `fallbacks: "default"` with the
  server-side fallback beta.
- **What is sent:** the page area straightened (as reading uses it), scaled to at most 2000 px
  on its long side, as JPEG quality 85. The scan file itself never goes.
- **Streamed** with `max_tokens` 64000. The UI shows the characters written so far (at most
  four times a second). A mid-stream fallback block keeps the text so far and goes on; if
  the joined text isn't valid JSON, the text after the last fallback block is tried.
- **`stop_reason` is looked at before the text:** a refusal tells its category (cyber, bio,
  other) in words; `max_tokens` says the page was too long; a stream that ends early is an
  unreadable reply. Errors are told with the page number.
- **The AI text is kept apart** (`Page.ai_text`). The page's text changes only with Use AI
  Text, which asks first when the text was corrected by hand. The earlier AI text stays if
  a new try fails.
- **Figures:** Claude's `figure:N` tags become figure ids and its boxes the page's AI figures,
  as the Swift version's `applying`. Boxes are shares of the page area (what Claude saw).
  Earlier AI figures go unless the edited text or the combined document still uses them; a
  detected area goes if one of Claude's overlaps it by more than 0.3. The figures join the
  page at once, so the OCR text shows their tags too, as in the Swift version.
- **A page that changes while Claude reads it** (turned, rescanned, area moved) gets nothing:
  the boxes would be off. The user is told to try again.
- **Compare with AI** shows the page's text (still editable) next to Claude's, and opens by
  itself when Claude's text arrives for the page shown. A ✦ in the page list marks pages
  with AI text (pulsing while Claude reads).
- **Never automatic:** "Hard to read" warnings offer an Improve with AI button; nothing is sent
  without a press. Cancel stops the request and keeps nothing.

## (c) Improve All with AI

- **The toolbar button** sends the set's pages with no AI text yet, after a confirmation that
  says how many images go and that each costs a little. With pages that already have AI text,
  the sheet offers to read those again too; by default they're skipped.
- **Two at a time** (`QUEUE_LIMIT`, as the Swift version's `aiQueueLimit`). The other pages
  wait in a queue and show "Waiting for Claude…"; the toolbar shows how many are left with
  a Stop button, which empties the set's queue and cancels the pages being read. Cancel on
  one page takes just that page out. Pressing Improve with AI on a waiting page starts it.
- **A key that doesn't work** (missing, rejected, not allowed) fails for every page, so the
  rest of the queue isn't sent after the first such error. Other errors are told per page and
  the queue goes on.
- The queue follows a renamed set, and forgets deleted sets and removed pages.

## (d) Fill Gaps

- **Where:** "Fill Gaps (N)" in the text pane's bar when the page's text has `[?]` marks, and
  "Use and Fill Gaps (N)" next to Use AI Text when Claude's text has them (it uses the AI
  text first, asking as Use AI Text does). The combined document's own Fill Gaps comes with
  the document (Phase 4/5).
- **The sheet** shows the page area (the straightened page, from a 2400 px thumbnail) zoomed
  so the gap's row fills the view, the row outlined and the gap circled in AI purple. Drag
  or scroll moves it, ⌘-scroll or a pinch zooms, a double-click switches between the whole
  page and the gap. "Approximate location" shows when the gap's line wasn't matched to
  recognized text.
- **Editing:** the line before, the gap's line and the line after, with the `[?]` selected
  so typing replaces it. Return goes to the next gap, Shift-Return makes a new line.
  Previous, Leave as [?], Next; Done (⌘S) saves the text as the page's text; Cancel (Esc)
  drops everything done in the sheet.
- **Locating** is the Swift version's `ScanRows` and `Gaps.locate`, ported to the core
  (`scan_rows`, `gaps::locate`) in shares of the page area with the origin top-left. Rows
  of writing are found on the straightened page area scaled to 1400 px and kept per page
  until its image or area changes. The text helpers the sheet needs as you type (finding,
  next and previous, the context lines, the selection) are in `app/src/lib/gaps.ts`, with
  tests; the core keeps its own for the application.

## The scan and text widths

- A divider between the scan and the text drags to change their widths (Hannu's ask). They
  start equal; the split is kept as the scan's share of the width, so it stays proportional
  as the window changes, and it's remembered in the application's settings (`split`, not in
  a set's manifest). Dragging keeps each side at least 280 px; a double-click makes them
  equal again. The scan view fits itself again when it's in Fit Page or Fit Width.
- Compare with AI no longer widens the text by itself: the divider does that now.

## (e) Suggest details: the part under the hood

- **The request** is the Swift version's `DetailsSuggester`: its system prompt and schema
  (description, keywords, and author and date each with value, quoted evidence and basis),
  `effort: low`, `max_tokens` 16000, streamed like the transcription, with the same
  refusal and cut-off handling. The text goes as plain text (no image tags, page markers or
  Markdown marks), cut to its first 45,000 and last 12,000 characters past 60,000.
- **The text** is the combined document once there is one (Phase 4), until then the pages'
  texts in order. The language asked for is the details' own, else the set's.
- **Checking:** an author or date counts only if its quote is in the text sent (whitespace
  aside) and the value is in the quote; a date must read as a day, a month or a year. Only
  when the quote is near the start or end of the text (a byline, letterhead, dateline,
  signature) may it fill an empty field; otherwise it's only shown.
- **Language:** lingua (the reading's own detector, among the downloaded languages) adds the
  text's language when it's at least 90 % sure and differs from the one asked for.
- **Taking it in** (`DocumentMetadata::filling`): empty description, keywords, author, date
  and language are filled and saved; what would replace written ones comes back to show
  and accept (`accepting`). Title and source are never touched.
- **The Details sheet and its ✦ Suggest button come in Phase 4**, with combining (Hannu's
  choice): Phase 3 builds and tests only the engine. Until then nothing calls it.

# Phase 4: Finishing

## (a) Pages | Finishing, combining

- **The switch** is in the toolbar, next to the set's name. The stage is kept per set in the
  application's settings (`stages`, by set id; it follows a rename and goes with a delete),
  as the Swift version kept it per folder. A set opens in its last stage, else Finishing once
  combined (`SetStage::initial`).
- **Combining** asks first ("Move to Finishing?"), then joins the pages' texts line by line
  with a marker line before each page after the first, and joins the lines into paragraphs
  (`DocumentSet::combined_pages`; no spell checker yet: that comes with the helper in (f)).
  A "Go to Finishing" button shows under the page list once every page is read and checked.
- **Page markers** are kept in the text as a private-use character and the page's number,
  shown in the editor as a grey "— Page N —" line. The cursor skips over it, and no typing,
  deleting or pasting touches it or the line breaks around it (a CodeMirror change filter);
  a whole-text change from the application isn't held back.
- **After combining**, a page in the document shows its section of the document text
  read-only in Pages, with **Edit in Document** (opens Finishing at its marker) and Fill
  Gaps, which fills the section. A page added later is edited as before until it's added
  (the Swift version made it read-only too, with nothing to edit it in).
- **Finishing** shows the scan of the page the cursor is in on the left and the document
  text on the right, with the same divider. Choosing a page in the list goes to its marker.
  Typing is saved like a page's text (`Autosave`).
- **Whole-document changes** (Combine Again, which always asks, Add to Document, Remove from
  Document, Reorder Document, a section's gaps filled) keep the document before them; Undo
  (the button, or ⌘Z when the editor has nothing left to undo) takes the last one back, up to
  20. Typing in the text ends them: the Undo button then goes, so an undo never throws away
  what was typed after.
- **Banners** in Finishing say when pages were added, removed or moved after combining, each
  with its button: all three were simple enough to do here rather than in (c).
- **Until (c)**: Read Again, Improve with AI and Rescan of a combined page change only the
  page's own text, and the AI compare is hidden for a page shown read-only. (Done in (c).)

## Feedback after (a): Read Again by Improve with AI

- Hannu: Read Again and Improve with AI are two ways to the same thing, so both are in the
  text view's bar, side by side; the toolbar keeps the scan's own buttons.
- The "corrected by hand" mark (✎) is gone from the page list and the page: it showed after
  Improve with AI too. A page now has a `typed` flag, set only by typing in its text and
  cleared by Read Again, Rescan, Use AI Text and Fill Gaps. It only decides whether Read
  Again and Rescan ask first ("your typed text is replaced").
- The page list has one readable status mark per row.

## (b) The editor: styling, Find & Replace, preview

- **Styling**: headings, bold, italic, underline, strikethrough, lists, tables and image tags
  are styled in place (CodeMirror decorations); the Markdown marks stay visible and dimmed.
  An image tag whose area isn't there is red.
- **Find & Replace**: CodeMirror's search panel with the application's own words (⌘F, ⌘G,
  ⌥⌘F), in both languages.
- **Preview**: the text rendered by the application (`scanman-export`, comrak), with the
  image areas' pictures (perspective taken out, cached) and the page markers. Raw HTML in the
  text is shown as text, never run; `<u>` alone is kept. Each block knows its lines, so the
  preview opens where the text was and the text where the preview was. Links don't open.

## (c) A page's section replaced

- **Read Again, Rescan and Improve with AI** on a page in the document always ask first, then
  replace only that page's section (between its markers) with the page's new text, joined
  into paragraphs. The rest of the document text stays as edited. In Pages, the read-only
  section has Read Again and ✦ Improve with AI in its bar, as other pages have.
- **Undo**: the document before the replace is kept like the whole-document changes, and the
  Undo button names what it takes back ("Undo Read Again", "Undo Rescan", "Undo Improve with
  AI").
- **A paragraph running across the page break**: when the previous page's last paragraph
  goes on in the new text's first line, the lines around the marker are selected in the
  document so the join can be checked (Swift: the boundary check). Nothing is joined across
  the marker by itself.
- If the reading or Claude fails, or the page's text was changed meanwhile, the document is
  left as it was.

## Scroll sync: the light way (decided)

- Hannu chose the light way: Rust works out once per page where each paragraph, heading and
  image of the page sits on its scan, tested in `scanman-app`; a small piece of TypeScript
  moves the scan as the text scrolls. No `scanman-view` crate and no WebAssembly for now (the
  plan's §3.1 notes this).
- **Built**: the text is cut into blocks (a page marker, a heading or an image tag line on its
  own, runs of other lines up to a blank line), and each block is found on its page's scan
  by its first letters among the recognized lines (24, 16 or 10 letters; a short match only
  near where the block's share of the page puts it), an image tag by its area, else by its
  share of the page (`scanman_core::scan_places`, `App::scan_places`). The UI asks again
  when the text has rested 0.7 s.
- **While scrolling** (`app/src/lib/scrollSync.ts`): the reading line is a third of the way
  down, sliding to the top and bottom edges over the first and last screenful; its page and
  place on the scan come from the blocks around it, never going back up and at most 3.5
  times the page's average speed (so an image's area is spread over the text around it).
  The scan keeps that place at the same height, gliding there, when it's zoomed in more
  than the view holds; fitted whole, it stays. Another page is shown once the scrolling
  slows (0.12 s). The preview follows the same way, by its blocks' lines.
- Left out from the Swift version for now: the scan never moving against the scrolling's
  direction, and the longer settling delay before a page change. Easy to add if it feels
  jumpy.

## (d) Image areas

- **Found when reading**: blocks of dense ink outside the recognized lines (the Swift
  version's ink-block finder; no saliency detector, as the plan decided), kept when they're
  sizeable (1.5–60 % of the page, sides at least 6 %), not mostly text, and with a caption
  their ink ran into trimmed off. A new one gets its tag in the page's text; one the user
  removed isn't found again (it's remembered as dismissed, as before).
- **On the scan** (Pages and Finishing): the areas are drawn on the page. Click one to select
  it, drag it to move it, drag the selected one's corners or edges to reshape it (the corners
  move freely, as long as the shape stays convex and on the page). Delete (or ✕ Remove)
  removes it and its tags; Escape lets go. **Add Image Area** in the scan's bar, then a drag,
  draws a new one: its tag goes into the page's text before the first line below its top, or
  once combined, into the page's section of the document text.
- **Fit Corners** moves the corners onto the photo or card found around the area: what stands
  out from the paper there, and the smallest turned rectangle around it (the page finder's
  method; the Swift version asked Vision for rectangles). If nothing is found close to the
  area, it says so and the area stays.
- **Undo**: each change (add, change, fit, remove) can be taken back with the Undo button in
  the scan's bar, up to 20. A text is put back only if it's still as the change left it, so
  typing after the change is never lost. A change that touches the document text ends the
  whole-document Undo, as typing does.
- **With the text**: the cursor on an image tag selects its area and shows its page; on a tag
  without an area (red), the next drag on the scan draws its area. In the preview, clicking a
  picture does the same. (An **Add Image** button in the document's bar, putting a tag at the
  cursor and then drawing its area, was removed at Hannu's word: Add Image Area does the job.)
- Finnish words follow the Swift version: kuva-alue, Sovita kulmat. Two old Finnish strings
  that said "rajaus" now say "kuva-alue" too.

## (e) Details sheet

- **Details** in the document's bar opens the sheet: title, author, date, language,
  description, keywords and source, written into the exports' metadata and never into their
  text. It saves shortly after typing stops and when it closes (Done, Escape or a click
  outside). An empty title or language uses the set's name and the reading language, shown
  as the placeholder and the menu's choice.
- **Date**: precision Day, Month, Year or None. A day is typed (1.5.1950, 1950-05-01…, read
  by the same Rust parser as before) or picked with **Calendar**; a month is chosen with its
  year; changing the precision keeps what fits of the date (no day → the 1st, as the Swift
  version did).
- **Language**: a short menu of likely languages plus Other…, where any language code can be
  typed.
- **✦ Suggest** asks Claude (the f988564 engine, with the document's text up to date first):
  empty fields are filled at once, and what would replace something already written is shown
  in a box above the fields with **Use** and **Dismiss**. While it runs, Cancel stops it.

## Text bar and image area editing (feedback)

- **Text bar**: the buttons are grouped by what they're for, the same way on a page, on a
  combined page's section and (Find only) on the document.
  - *Correcting*: Find (a 16 px search icon; ⌘F) and Fill Gaps (N) when there are gaps.
  - *Reading*: Read Again, then the AI button. Once the page has AI text, the AI button is
    "✦ Compare with AI" (or "Hide AI Text") with a ▾ that offers "Improve with AI Again";
    before that it's "✦ Improve with AI". A section has no Compare (its text is the
    document's), so there it stays Improve with AI.
- **Image areas**: the instruction banner is gone. A selected area has a small toolbar of its
  own below it (above it near the bottom), kept inside the view and clear of the zoom bar: Fit
  Corners and Remove. The instructions are its tooltip and the area's. Fit Corners finding
  nothing says so in a short notice at the top of the scan (wrapped, at most 320 px wide).
  - ⌥ while dragging a corner turns the area around its middle, with the page area's turn
    cursor for that corner.
  - Shift while dragging a corner keeps the area a rectangle, its opposite corner where it is.
    Its sides go upright with the page, or along the area's own sides there when they're
    turned more than 2° (`NEAR_UPRIGHT`). Guide lines run along the moved corner's sides.
  - ⇧⌥ turns in half degrees, and snaps upright within 1°, with a guide line through the
    middle.

## (f) Spelling

- **The helper**, `crates/scanman-spell` (GPL-2.0-or-later, its own LICENSE): a separate
  program Scanman starts and talks to over pipes, one JSON line per request and answer:
  `hello`, `check {dictionary, words}` → `known`, `suggest {dictionary, word}` →
  `suggestions` (at most 8). A dictionary is a folder: Voikko's (with its `5/` folder) is
  checked with libvoikko through a small binding of its own (`src/voikko.rs`, the only
  `unsafe` in the sources; voikko-rs isn't used because of its path bug), one with a
  Hunspell `.aff` and `.dic` (UTF-8) with spellbook (MPL-2.0). Dictionaries are opened when
  first asked for and kept open. For development it links Homebrew's libvoikko; with
  `VOIKKO_LIB_DIR` set, a static libvoikko.a (for releases).
- **The client**, `crates/scanman-text` (MIT): `HelperSpelling` starts the helper when first
  needed, checks its protocol version, and starts it again once if it stops. Dictionaries
  are `<downloads>/spelling/<language>/`, and the helper `<downloads>/spelling/scanman-spell`,
  where the language pack downloads will put them. Until then `app/scripts/spelling-dev.sh`
  puts a helper built against Homebrew's libvoikko and Homebrew's Finnish dictionary there.
- **Hannu's decisions**: Learn Word goes into the user's own word list per language
  (`<config>/learned-words/<language>.txt`, one word per line, sorted), and Ignore applies
  within the set only (the manifest's `ignoredWords`). Both count as spelled right, for the
  squiggles and for line joining.
- **The text's language**: a page's is the one it was read in, else the set's; the
  document's is its details' language (by default the set's), else the one most pages were
  read in. No dictionary for it: nothing is marked.
- **In the editor** (page texts and the document text, not the read-only section): the
  words shown (and 3000 characters around) are checked 0.4 s after typing stops. Not
  checked: page markers, image tags, code, link targets, single letters, numbers. A word
  broken over two lines ("kirjoit-" / "tamme") is checked joined and with its hyphen, and is
  right if either is. The word being typed isn't underlined until the cursor leaves it.
  Right-click on an underlined word: its corrections (none for a broken word), Learn Word,
  Ignore.
- **Line joining** asks the document's dictionary: a hyphen at a line end stays if the
  dictionary knows the hyphenated word and not the joined one, and goes if it knows the
  joined one (unknown to both: it goes, as before). The rules for a capital after the hyphen
  and an abbreviation before it come first, as before.
- **Hannu's decision (2026-12-05)**: the helper is published as its own GitHub release asset
  and downloaded with the first language pack that needs it; nothing GPL goes into Scanman's
  bundle. A locally built helper is used until there's a release.
- **Hannu's decisions (2026-12-05)**: Finnish is voikko-fi 2.5's compiled files, put in a
  Scanman release of our own (updated by hand when wanted); the other languages come from
  wooorm/dictionaries, pinned to one commit.

## Find panel and letting go of an image area (feedback)

- **Find & Replace** has a panel of its own (`searchPanel.ts`) in the application's sizes: 13 px
  text, 26 px fields (240 px wide) and buttons, Find with ‹ › and All on the first line,
  Replace and Replace All on the second (not in read-only text), Match case, Regular
  expression and Whole words together on the third, and × at 16 px with a 24 px hit area.
  Enter finds the next match (⇧Enter the one before), Enter in Replace replaces, Esc closes.
- **Image areas**: a click on the scan outside the selected area lets go of it; a drag there
  still pans, and a click on another area selects that one. A click inside an area's corner
  region no longer counts as the area (only its inside does, when it isn't selected).

## Undo and Redo in the Edit menu (feedback)

Hannu: no Undo buttons in the UI; ⌘Z and the menus are enough. So:

- The Undo buttons are gone from the scan bars, the document bar and the section bar.
- Each set has one history of the application's own changes: image areas (Add, Change, Fit
  Corners, Remove) and the whole-document changes (Combine Again, Add to / Remove from /
  Reorder Document, Fill Gaps, Read Again, Rescan, Improve with AI). There are 20 steps, and
  now there is Redo too.
- Edit has Undo, Redo, Cut, Copy, Paste, Select All and Find… (custom Undo, Redo and Find
  items; the rest are the system's). Undo and Redo take the change's name ("Undo Change Image
  Area", "Redo Combine Again") when that's what they would do where the focus is, otherwise
  plain Undo / Redo. These two items follow the UI's language; the rest of the menu is
  translated in Phase 6.
- Routing: a plain field (Details, the Find bar) undoes its own typing. A text editor undoes its
  typing first, then the application's change. With the focus outside the texts, ⌘Z goes
  straight to the application's change. While a sheet or dialog is open, only its fields undo.
- Typing is never thrown away. An area step puts a text back only if it is still as the step
  left it. Typing in the document text ends the whole-document steps' Undo and Redo. A
  document step whose text no longer matches is dropped, not forced.

## Find bar, second round (feedback)

- Match case (Aa), Whole words (bold underlined ab) and Regular expression (.*) are icon
  toggles inside the right end of the Find field, since they change what Find looks for. Each
  has a tooltip with its name and key (⌥⌘C, ⌥⌘W, ⌥⌘R, as in VS Code) and turns accent blue
  when on.
- After the field: "3/20" (which match is selected, of how many; "?/20" with none selected,
  counted up to 1000+), "No results" in red, and a red field for a regular expression that
  isn't valid.
- "All" is gone: it was CodeMirror's "select every match", which looked like going to the
  first match. The panel has two rows: Find, then Replace / Replace All.
- Third round: ‹ › sit right after the Find field as a joined pair, then the counter; × is at
  the far right, an SVG cross centred in a round 24 px button (its hover a circle).

## Spelling downloads

- **With the language pack**: its spelling part is the language's dictionary in
  `<downloads>/spelling/<tag>/`, plus the helper (`<downloads>/spelling/scanman-spell`, with
  `scanman-spell-LICENSE` and `scanman-spell-SOURCE.txt`) the first time. Every file is
  pinned with its SHA-256 and size (`crates/scanman-ocr/src/spelling.rs`) and put in place in
  one step, like the other parts. Archives may hold only plain files and folders.
- **A pack can be read without its spelling part**: the model and detection data are enough
  (`can_read`). A pack missing only its spelling part (downloaded before, or its spelling
  download failed) shows "Spelling not downloaded" and a Download button in Manage Languages.
  Pages waiting for the language go ahead even if only the spelling part failed.
- **Licences**: each language shows its dictionary's licence under its name, and the sheet
  says the helper (GPL-2.0-or-later) comes with the first one. The licence file comes with
  the dictionary (Estonian has none in wooorm; its licence is named).
- **Finnish**: `voikko-fi-2.5.tar.gz` from release `spell-data-1` (5/mor-standard/ from
  Homebrew's build of voikko-fi 2.5, COPYING, SOURCE.txt), GPL-2.0-or-later.
- **Other languages**: wooorm/dictionaries at `8cfea406b505e4d7df52d5a19bce525df98c54ab`
  (2024-09-09): index.aff, index.dic and license. Licences: en (MIT AND BSD), sv LGPL-3.0,
  de (GPL-2.0 OR GPL-3.0), fr MPL-2.0, es (GPL-3.0 OR LGPL-3.0 OR MPL-1.1), it GPL-3.0, nl
  (BSD-3-Clause OR CC-BY-3.0), no (nb) GPL-2.0, et LGPL-2.1, pt (LGPL-3.0 OR MPL-2.0), pl
  (GPL-3.0 OR LGPL-3.0 OR MPL-2.0). Each was opened with the helper before pinning.
- **Danish has no spelling**: spellbook can't read wooorm's da `.dic` (line 62, a word with a
  `/` in it, under `FLAG num`).
- **The helper**: `scanman-spell-1-macos-universal.tar.gz` from release `spell-helper-1`
  (arm64 + x86_64, a static libvoikko 4.3.3, needing only the system's libraries; macOS 11+).
  `app/scripts/spelling-release.sh WORK OUT` builds both release files the same way each time
  and prints their SHA-256s and sizes. The helper's source notice names the commit it was
  built from (2ec0584, which has to be pushed before uploading). No helper for other systems
  yet: there, packs have no spelling part.
- **Until the release files are uploaded**, `app/scripts/spelling-dev.sh` still puts a helper
  and the Finnish dictionary in place, and those count as downloaded. The Hunspell
  dictionaries download already, from GitHub.

## Window size, quieter bars, image tag hints (feedback)

- **The red tag on a new image area was a bug**: the text editor took the list of image areas
  when the page's text was first shown, and kept it. A tag put in for an area drawn after that
  was checked against the old list and shown as missing its area. The areas are now part of
  the editor's state and follow as areas are drawn and removed.
- **Tags that need something** have a dotted underline and a tooltip saying what to do: red
  for a tag without an area ("drag on the scan to mark it"), amber for one still with the
  default caption ("Image"/"Kuva": replace it with a short description).
- **Only issues are shown**: no "No problems found" in the page bar and no "Nothing runs past
  the scanner's edges" line under the scan; the check mark is enough.
- **The scan's help** ("drag to pan, ⌘ to zoom…") was the whole scan's tooltip, so it came up
  wherever the pointer rested. It's now only the zoom percentage's tooltip; an image area's
  hint is only its toolbar's.
- **Bars pack themselves** (`packed.ts`), measured rather than at fixed widths: when a bar's
  contents don't fit, first what's only said goes (the detected language, the section note,
  the "Text language" label, the detection hint), then the buttons show icons with their
  names in the tooltips (Read Again ⟳, Compare ⇆, Fill Gaps […] n, Edit in Document →, Add
  Image ＋▢, Details ⓘ, Preview ◫, Combine Again ⟲, Rescan ⎙, Improve All ✦, the zoom bar's
  Fit Page ⤢ / Fit Width ↔ / Page Area ▢), and the scanner's status line goes. "Page 1"
  never wraps; the document caption stays on one line.
- **The minimum window is 1100 × 640** (was 980 × 600): checked in the browser with made-up
  data that nothing is clipped there, in Pages and Finishing, and that at 1440 × 900 the
  labels are all shown.

## Phase 5: exports

- **One dialog, in Finishing's toolbar only** ("↗ Export…"): the formats as checkboxes, all
  written into one folder named after the title (made safe for file names) in the chosen
  location. The formats and the location are remembered. Pages that need attention (image
  gone, still being read, text cut off) are listed first but don't stop the export.
- **The folder picker is `rfd` directly**, not Tauri's dialog plugin: the plugin's current
  version needs a newer Rust than the workspace's 1.92, and its older one clashed with
  another dependency.
- **Markdown folder**: the text with YAML front matter from the details and the image areas
  as files in `images/` (p{page}-fig{n}.jpg); **web page**: index.html with the same images
  and the details as meta tags. Both leave out the page markers. A caption is shown under an
  image unless it's still the default "Image".
- **PDF from the text**: Typst as a library, set in Libertinus Serif (with DejaVu Sans Mono
  for code), A4, 25 mm margins, page numbers. Swift used Source Serif/Sans; Libertinus comes
  with Typst, so nothing more has to be bundled. Images up to 1800 px on the longest side,
  captions as in the web page.
- **Scans' PDF** ("… (original).pdf"): each page's straightened page area (not the whole
  scan) as a JPEG at its physical size (from the file's dpi, else fitted to A4's height). Its
  text is the page's section of the document text, made plain, laid over invisibly (krilla,
  fill opacity 0): shared out over the lines read off the page in proportion to what each
  held, and stretched to each line's width, so selections line up with the writing even
  after edits; with no lines read, flowed inside the margins as Swift did. Swift laid
  edited text only as one flowed block. Pages whose image is gone are left out.
- **PDF details**: title, author, keywords and language; the description, the date and the
  source go into the subject, since PDF has no fields for the last two.

## Phase 6: languages, Settings, About

- **The application's language** is chosen in Settings (System default, English, Suomi) and
  switches at once, without a restart: the UI's text, the menu bar, dates and language names
  follow. The choice is kept in the settings file; with none, the system's preferred languages
  decide. Swift saved the choice for the next launch and offered to restart. Swift also listed
  Swedish, German, French and Spanish, which have no translation here yet.
- **Settings** is a sheet over the window, as before: General (the application's language, the
  text language new sets start in), Scanning (resolution, colour: the same settings as the
  scan button's), Language packs (opens Manage Languages) and AI assist. The language for new
  sets is the same setting that choosing a language for a new set changes, as in Swift.
  Swift's "Mark bold, italic and underlined words (experimental)" isn't here: the Rust reading
  doesn't mark them.
- **The menu bar** is built by the window from the UI's words (`menu-*` messages; until the
  page has loaded, English): the application menu (About, Settings…, Manage Languages…,
  Services, Hide, Quit), File (New Set… ⌘N, Close Window), Edit (Undo and Redo as before,
  Cut, Copy, Paste, Select All, Find…), View (Full Screen), Window and Help (the website).
  Finnish follows macOS's own names (Arkisto, Muokkaa, Sijoita…).
- **About** is a sheet too, in the UI's language: name, version, copyright, the MIT licence
  and the website as links, the main components with their licences (Tesseract, Leptonica,
  the tessdata models, Lingua, Typst, krilla, comrak, the PDF fonts, Tauri, CodeMirror,
  Svelte, Fluent), a note that the spelling helper and the Finnish dictionary are separate GPL
  software and nothing GPL is in Scanman, and every third-party crate and npm package with its
  licence. That list is written by `app/scripts/notices.mjs` (run by `universal.sh`) from
  `cargo metadata` and package-lock.json. Swift showed the standard macOS About panel.
- **Key parity**: `check-locales.mjs` now also fails on a variable a translation uses that
  English doesn't give, and on a message the parser skipped.
- **No .strings → .ftl conversion**: the Rust strings were written fresh. A one-off check
  (not kept) compared the Swift version's 321 English strings with en.ftl: 145 have no
  identical text, nearly all reworded or gone with the Swift-only flows (restart prompt,
  Keychain wording). Features they point at that the Rust version doesn't have yet: importing
  image files as pages (and dropping files on the window), Show in Finder, Next Unknown Word
  and the unknown-word count, choosing the library folder, and the emphasis marking above.
  (Dismissed warnings stay listed with Restore instead of being hidden behind a Show button.)

## Importing images and Next Unknown Word (brought back from Swift)

- **Import Images…** (the Scan button's menu, ⇧⌘I; not in the File menu, at Hannu's word) and **dropping image files**
  on the window add them as pages, read and checked like scans. Dropped on the page list they
  go where the drop line shows; elsewhere, and from the menu, at the end. The files are copied.
  PNG, JPEG and TIFF are taken as they are; HEIC is turned into JPEG first with macOS's `sips`
  (the image crate can't read it). PDFs aren't taken: their pages would need a PDF renderer.
  Files that can't be used are named in one error; the rest are added. A file's own resolution
  is used; without one, reading assumes 300 dpi (as for any page) and the scans' PDF fits the
  page to A4's height.
- **Next Unknown Word** (Edit > Spelling, ⌘;) selects the next word the spelling doesn't know
  after the selection, from the start again past the last one. The text bar's correcting group
  shows how many there are ("3 unknown words", "abc 3" when the bar is tight); clicking it does
  the same. In Finishing it goes through the whole document. To count them, the spelling now
  checks the whole text: what's shown first, then the rest.

## Scan split button, and a shorter Settings

- The toolbar's **Scan Page** is a split button: the main part scans; the chevron opens a menu
  with Import Images… (⇧⌘I) and the scan settings (scanner, resolution, colour). The chevron
  works with no scanner too, so importing is always at hand. The ＋ above the page list is gone.
- **Settings** no longer has "Text language for new sets" or the scan resolution and colour:
  a new set starts in the language last chosen for a set (when one was created or switched),
  if its pack is still downloaded; the scan settings live only in the Scan button's menu.
  Settings is now General (the application's language), Language packs and AI assist.

## Emphasis marking: brought back, then rolled back

Swift's experimental emphasis marking (bold, italic and underline found from a scan's pixels)
was ported and then reverted at Hannu's request (2026-12-06): it isn't wanted. What stayed: the
scans' PDF and the text sent to Claude drop single `*` italic marks too, not just `**` (Improve
with AI writes italics); a `*` with spaces on both sides, between digits or escaped stays.

## Emphasis shown in the text editor

- The text editor shows `*italic*` / `_italic_` in italic, `**bold**` / `__bold__` in bold,
  `***both***`, `~~struck~~` and `<u>underlined</u>`, with their marks dimmed but never hidden
  (as heading hashes). What counts follows CommonMark's flanking rules, so `2 * 3`,
  `snake_case` and a lone `*` stay plain; not inside code or link targets. Swift showed no
  emphasis in its editor.
- Headings are teal (#0b7285) as well as bold, to tell them from bold text.

## A shorter menu bar

- Import Images… and Manage Languages… are no longer in the menu bar (Hannu): importing is in
  the Scan button's menu (⇧⌘I still works in the window), managing languages in Settings and
  the language picker.

## Fewer buttons in Finishing

- **Combine Again** moved from the document's bar to the bottom of the page list in Pages,
  where Go to Finishing is before the pages are combined; it still asks first.
- **Edit in Document** (the section's bar in Pages) is gone: switching to Finishing goes to the
  page chosen in the list anyway.
- **Details** sits next to Export in the toolbar; **Add Image** is gone (Add Image Area does
  the same).

## Export folder: whole path, safe names, existing folders

- Location shows the whole path of the folder the export makes, home as "~", the folder's own name in bold. A long path is cut in the middle (the path up to the folder gives way first). The whole path is in the tooltip. It's asked again whenever the destination changes.
- Names are safe on macOS, Linux and Windows. `/ \ : * ? " < > |` and control characters become "-". Leading and trailing dots and spaces are trimmed. CON, PRN, AUX, NUL, CONIN$, CONOUT$, COM0–9/¹²³ and LPT0–9/¹²³ get "_" in front. Letters of any language are kept. An empty result becomes "Untitled", then "Scanman".
- The cap is 150 UTF-8 bytes (it was 120 characters, which could go over 255 bytes with ä/ö). "(original)" is no longer cut again, so a long title no longer gives the scans' PDF the same name as the text's.
- Existing folder, decided:
  - When it's empty, or has a file this export writes (an earlier export of the same title), the export goes into it and replaces those files, as before.
  - When it holds other things, the export goes into "Title 2" (or the first free number, or a numbered folder that is itself an earlier export). This way someone else's images/ is never removed.
  - The dialog says which case applies.

## Replace in Pages

- Pages and Finishing use the same Find panel (searchPanel.ts). Before combining, a page's text can be edited, so Replace and Replace All already worked there on that page's text, with ⌘Z undoing them.
- Once combined, a page's text is read-only. The Replace row is still shown but turned off, and its tooltip says the pages' texts are read-only once combined and to replace in Finishing. (Before this change the row was hidden.)

## Circle-arrow icons: Lucide

- Hannu compared four arrow styles side by side and picked Lucide's.
- Combine Again uses rotate-ccw and Read Again uses rotate-cw. The rotate buttons use rotate-ccw-square and rotate-cw-square.
- They're drawn on Lucide's 24 grid with the stroke scaled to match the other icons.
- Lucide is ISC-licensed. It's listed in About, and the licence text is in Icon.svelte.

## Details: faster dates

- The Calendar button opens the application's own calendar instead of the system's.
  - Its header has ‹ › for a month back or on, and menus for the month and the year.
  - The year menu lists every year from next year back to year 1, newest first. A scroll or a typed year gets there, so going back decades is one menu.
  - Hannu asked for this instead of month, year and decade grids.
- Keys:
  - Arrows move a day or a week.
  - PageUp/PageDown move a month, and with Shift a year.
  - Home/End go to the week's start and end.
  - Enter chooses.
- Esc closes the calendar only, not the sheet. A click outside closes it without changing the date and without reaching what's under it.
- The first day of the week comes from the system's region.
- The day field takes the date in the UI's format: "14.3.1987" in Finnish, "Mar 14, 1987" in English. Both are read in either language, as are "14 March 1987", "March 1987" and the stored form. Early years can be written short ("14.3.50").
- Partial dates were already there: Day, Month (month menu and year), Year (a year), or No Date. Unchanged.

## No font symbols in buttons; page markers explain themselves

- Every arrow, chevron, plus, minus and × in a button is now a Lucide icon drawn by icons.ts, through Icon.svelte, or iconElement for the Find bar:
  - the calendar's ‹ ›
  - the Find bar's ‹ › and its tight Replace and Replace All icons
  - the scan button's and the AI button's menu chevrons
  - Continue to Finishing's →
  - the error bar's ×
  - the gap filler's − +, ‹ Previous and Next ›
  - the sidebar's ＋
  - About's licence fold-out and its ↗ links, and Settings' ↗ links
- Measured on generated buttons, every icon's middle is within 0.03 px of the capitals' middle.
- The chevrons, arrows, plus, minus and x come from Feather (MIT). The licence text in About now has that part too.
- Finishing's footer line about the "— Page —" markers is gone. Its text is the markers' own tooltip in the editor. The preview shows no markers.

## Toggles keep their look

- Preview's icon is Lucide's eye. It stays the same eye when on, shown as pressed.
- Turning the preview on used to remove Find and the unknown-word count from the bar. The bar then had room again and swapped the icon for the word "Preview". Now they're hidden in place (invisible and inert), so the bar packs the same way in both states.
- Compare with AI keeps one name and shows its on state as pressed. "Hide AI Text" is gone.
- Both toggles say aria-pressed.

## Dark mode

- Settings › General › Appearance: System, Light or Dark. The default is System, which follows macOS as it changes. The choice applies at once and is saved in the settings. The window's own theme (title bar, native menus and controls) is set through Tauri, and System clears it.
- Every colour in the interface is a CSS variable in app.css, with a dark set under `:root[data-theme="dark"]`. The fixed colours stay: the accent #1f6fd6 and the AI purple as fills. In dark mode, text in those colours uses lighter shades (`--accent-text`, `--ai-text`) to keep AA contrast.
- The editor, Find bar, preview, menus, sheets, calendar and lists follow the theme.
- Not themed, on purpose: the scan itself, its paper (white behind the scan view, thumbnails and the gap filler), the overlays drawn on the scan, figures in the preview, and every export.

## One document per set, no Finishing

Hannu's call: drop the Pages | Finishing split. Combining becomes a setting on each page break, not a step that copies the text.

- **The text is stored per page, as read.** The document is the pages' texts in order, a "— Page N —" marker line before each page but the first (`document_text::line_by_line`). Typing goes back to the page it was typed in (`split_pages`, the per-page drafts and autosave as before). The window sends only the pages whose part changed, so a page read again meanwhile isn't overwritten with what the editor had.
- **Each page break continues the paragraph or breaks** (`Page.break_before`, `scanman_core::page_breaks`).
  - Until set, it's guessed from the texts: it continues when the page before ends mid-sentence or in a hyphen, or the page starts in lowercase.
  - A setting holds only while the same page is before it. After a move, the break is guessed again.
  - Setting breaks is one step for Undo (`Step::Breaks`, "Undo Join Paragraphs Across Pages" / "Undo Keep Page Breaks").
- **Exports.** Markdown, the PDF from the document text, the web page and the preview use the joined text. That means hyphens rejoined (Voikko-aware as before), lines joined into paragraphs, paragraphs joined across the breaks that continue, and markers dropped. The line joiner gets a continuing marker (`\u{E000}N+`) where a break continues, and joins over it whatever its rules would say. The searchable PDF of the scans uses each page's text as read.
- **No migration (Hannu: "No, drop them").** Old manifests load; their `document` field is ignored and gone at the next save. The format version stays 1. Every break starts as guessed.
- **The window is one view**: page list | scan | text.
  - The scan pane is the old Pages one: Add Image Area, Read Again, Improve with AI / Compare, rotate, the page rectangle and the issues.
  - The text pane always shows the whole document. Each marker carries its break's toggle: "↪ continues" / "¶ break" (fi "↪ jatkuu" / "¶ katko"), dashed while guessed, with a tooltip saying what it does. A click flips it, and ⌘Z undoes. The app's change goes first in Undo when it came after the typing.
  - Markers can't be typed into or deleted, so each edit stays within its page's section.
  - Selecting a page scrolls the text to it without moving the cursor. Scrolling or moving the cursor selects the page and moves the scan, as Finishing did.
  - The page list shows a short accent link between two thumbnails where the text continues.
  - The page's context menu and the Edit menu have Join Paragraphs Across Pages (⌘J) and Keep Page Breaks (⇧⌘J). They act on the breaks between the selected pages, or with one page, the break before it.
- **Always there:**
  - Read Again (still asks if the text was typed), Rescan, Improve with AI and Improve All.
  - Compare with AI: the page's own text beside Claude's in the text pane. Use AI Text replaces it. AI text never goes into the document by itself.
  - Fill Gaps: the count is the whole document's; it opens the page shown if that has gaps, else the first that has.
  - Find & Replace over the whole document; Preview; Add Image Area.
- **Details and Export** stay at the right end of the set's toolbar, now always shown (Export is off while the set has no pages).
- **Find over broken words**: a plain search also finds "kirjees-⏎tä" for "kirjeestä", also with a page marker in between (`brokenWords.ts`). It does this by searching as a pattern. Spelling already checked such words joined.
- **The preview** opens at the page the text was at and goes back by page. Its lines are the joined text's, not the editor's. While it's open, the scan follows the page shown rather than the line.
- Gone: the stages, Combine / Combine Again, the add/remove/reorder banners, the read-only section and its dialogs, `CombinedDocument`, `SetStage`, the `NotCombined` error and their strings.

## Improve with AI replaces the text; one Add Page icon

Hannu: "Let's remove the improve all with AI button, it's tricky to fit into the current UX. Also, let's make the "Improve with AI" to work like the read again button. … just replace the page's text with the AI's idea of it after confirmed and result received. I think the scan/add page could be just an add page icon … Then we could fit the combine page icon on the same row."

- **Improve with AI works like Read Again.**
  - When the page has typed text, it asks first ("Replace it with Claude's text?", Send).
  - While Claude reads, the page bar shows "✦ Claude is reading… N characters" and Cancel in place of Read Again / Improve with AI.
  - When the reply arrives, Claude's text replaces the page's: `DocumentSet::use_transcription` sets the figures, `typed = false` and the edited text. Typing not saved yet is saved first, so Undo brings it back.
  - It is one step for Undo ("Undo Improve with AI", `Undoable::Text(TextAction::Improve)`). That step goes through the image-area history (`State::record_page_change`), because it puts back the figures, the text and `typed` together.
  - On an error, or if the page was turned, rescanned or re-cropped meanwhile, the text stays and the error is shown.
  - Read Again is still not undoable. Unchanged from before.
- **Gone:**
  - Improve All with AI: its queue, two at a time, Stop, the header icon and the dialog.
  - Compare with AI: the side-by-side view, Use AI Text, Use and Fill Gaps, and "More with AI" / Improve with AI Again.
  - The ✦ mark for pages Claude has read, `Page.ai_text`, and the strings.
  - Old manifests' `aiText` is ignored on load and dropped at the next save. No migration.
  - The busy ✦ in the page list while Claude reads stays.
- **Add Page** is one icon, Lucide's file-plus, in the "N pages" row. The page list now starts right under that row.
  - Its popover has:
    - Scan Page (⇧⌘S), with the scanner's state under it. It's off when there's no scanner, with the reason as its tooltip.
    - Import Images… (⇧⌘I).
    - Scanner, Resolution and Colour.
  - While the scanner connects or scans, the icon gives way to a small progress ring (it spins while connecting) and a × to cancel. The percentage is in the tooltip.
- **Join icon** (Lucide's link) next to it, for the selected pages' breaks: the one before a single selected page, or those between selected pages next to each other.
  - It's pressed when they all continue. A click then keeps the breaks (⇧⌘J); otherwise it joins them (⌘J). The tooltips say which, with the shortcut.
  - It's off with a reason when there's no break to set (the first page alone).
  - Both commands are still in the page's context menu and the Edit menu.

## "Documents", the pages toolbar, a visible cursor

Hannu: "It says no scanners found twice now. The new page button should be on the left. The page count could be below the toolbar. I guess we could call them just "documents" instead of "document sets"?" and "The cursor on the Markdown view is not clearly visible."

- **Add Page's popover** gives the scanner's state once, under Scan Page. The Scanner picker shows only when there are two or more scanners. English says "Greyscale", to match "Colour".
- **The pages panel's toolbar** has Add Page first and then the Join icon. It's as tall as the document's toolbar beside it, with the same line under it. The "N pages" count is a small line under it, above the thumbnails. The popover opens from the icon's left edge.
- **"Documents" in the UI**: the sidebar's header, New/Rename/Delete Document, the dialogs, the errors, the menu and the help texts. In Finnish, "asiakirja(t)" replaces "(asiakirja)kokoelma(t)", and it sits well beside "Asiakirjan teksti" and "Asiakirjan tiedot". The code, the library folder and scanman.json keep "set". Sets already named "Untitled Set" keep that name.
- **The text cursor** is drawn by CodeMirror (`drawSelection`), 2 px wide in the accent colour (`--accent-text`). WebKit's own caret is a hairline that was hard to see on the dark background. The selection is drawn too: `--text-selection`, and a grey one when the editor isn't focused. The mouse pointer is the system's I-beam, which macOS outlines so it shows on dark.

## Tooltips: the button's name first

Hannu, on the Join icon's tooltip when it's off: "This could have a button title, how ever we want to call it".

- Every button's tooltip now starts with its name and its shortcut, for example "Join Paragraphs Across Pages (⌘J)" or "Find & Replace (⌘F)". What it does, or why it's off, follows on the next lines. The helper is `tip()` in i18n.ts.
- The Join icon's accessible name is always "Join Paragraphs Across Pages", and `aria-pressed` tells whether the breaks are joined. When pressed, its tooltip adds "Joined…" and "Keep Page Breaks (⇧⌘J)".
- Done for: Add Page and its scan Cancel, Join, Add Image Area, Read Again, Improve with AI (and the issue's suggestion), Claude's Cancel, Find, Fill Gaps, Preview, Details, Export, New Document (⌘N), and Page Area.

## Details as an icon

Hannu: "Here we could have info button." Details in the document's toolbar is now an icon only at every width: Lucide's info, a circle with an i. Its tooltip is "Details", then what it's for, and its aria-label is "Details". It's styled like the Preview and Find icons.

## Image areas turn like the page area

Hannu: "The image area rotate works differently from page area rotation. Page can be rotated even though some of the corners would hit the edge whereas image won't. I think the rotation should happen regardless."

- Turning an image area (⌥-dragging a corner) always follows the pointer now. Before, it stopped as soon as a corner would leave the page.
- Corners that would leave the page are handled as the page area handles them (`PageRect::clamped`, `inside` in ScanView), in `keptOnPage` (areaEditing.ts):
  - The angle stays.
  - On a rectangle, each side that would leave the page is pulled in by itself, so the area keeps as much of itself as fits.
  - When one side can't give enough before it gets too small, the side next to it gives the rest.
  - Any other shape (corners fitted to a photo in perspective) is shrunk around its middle, keeping its shape.
  - It's worked out from where the drag started, so turning back brings the area back to its full size.
- An area is therefore never outside the page. The saving rule (`figures::is_usable`), the crops and the exports see only areas on the page, as before, and need no change.
- Shift still snaps to half degrees and to upright within 1°.
- Tested with made-up areas: a rectangle at the page's corner turned 30° stays a 30° rectangle on the page, and a non-rectangular area is shrunk to fit.

## Removing several pages

Hannu: "Remove page should be enabled when multiple pages selected."

- With several pages selected, the page menu has "Remove N Pages" (fi "Poista N sivua"), and so do Delete / Backspace in the page list. One confirmation names the count, and then every selected page is removed.
- The backend has `remove_pages(set, pages)` in place of `remove_page`.
- A break set before a page that came after a removed one is guessed again, since it is no longer after the same page.
- Removing pages is not undoable, for one page or many: the images go to the Trash. Same as before.
- Move to First and Move to Last already worked with several pages: they move the selection as a block, keeping its order.

## Add First Page

Hannu: "UI says "scan page" when the button's name is "add page". The empty pages sidebar could have an additional button with the icon for scanning the first page."

- The empty document's help text now says to click Add Page and choose Scan Page, or import images, or drag image files in. fi: "klikkaa Lisää sivu ja valitse Skannaa sivu, tai tuo kuvia".
- Nothing else in the UI still referred to the old Scan Page button. "Scan Page" stays as the item's name in the Add Page menu.
- The empty page list has an "Add First Page" button (as slim as the other buttons with words, after Hannu: "The button is too thick now.") (fi "Lisää ensimmäinen sivu") with the file-plus icon, between "No pages yet" and the help text. It opens the same Add Page menu (`AddPage` with a `label`). While the scanner works, it too shows the progress ring and Cancel.

## US English

Hannu chose US English. The shown strings now say Color (twice), Grayscale, license and licenses, and neighbors. recognize and Minimize were already US. Message keys and code names are unchanged (for example `licence-and` and `$licence`).

- The empty list's button didn't fit the panel in Finnish ("The button with Finnish localization doesn't fit."). Its label is now "Add Page" / "Lisää sivu", the same as the toolbar icon's name. As a safety net, the button is never wider than the panel, and its label ends in "…" if it ever has to.

## A tidy selection

Hannu: "Text editor highlight is bit weird."

- **Rows not lining up.** CodeMirror draws a multi-line selection's full rows from the content's edge plus the first line's padding. The sides' room was padding on `.cm-content`, so those rows reached into it while the first and last rows followed the text. The room is now the lines' own padding (`.cm-line { padding: 0 18px }`, `.cm-content { padding: 14px 0 }`). Every row now has the same left edge, and the full rows end at the same right edge.
- **Active line on top of the selection.** While something is selected, the editor has the `cm-selecting` class and the active line's tint is off, so only the selection shows. The active line stays when nothing is selected, because it shows where the cursor is.
- **Page markers.** The selection layer is drawn over the lines (see-through, with no pointer events) instead of under them. The page marker lines have a background of their own, so a selection across a page break is now continuous over the marker.
- No Markdown line decoration has a background or padding of its own. Headings and emphasis are marks, so they don't shift the selection.
- Checked with made-up Finnish text: a heading, a wrapped blockquote, list items and a page marker, in light and dark.

## The page stays put while it's edited

Hannu: "While editing the page area the selected page should never change while on it. … Only selecting another page on the page sidebar or scrolling on Markdown should trigger a page change then."

- **Cause.** Saving a page area reads the page again, so the document's text changes. Then three things moved the page without the user doing anything:
  - The places of the text on the scans were asked for again, and the scan followed the text's reading line (`refreshPlaces` → `syncScan` → `cursorPage`). After the text reflowed, that line could be in another page's section.
  - The page markers report the cursor's page on every text change, not only when the cursor moves, and the reloaded text could put the cursor in another section.
  - The text's own scroll events, from the reload, ran the same following as the user's scrolling.
- **Pinned.** The page is now pinned while Page Area is open, an image area is selected, or one is being drawn. While it's pinned:
  - The page changes only by choosing one in the page list, or by the user scrolling, clicking or typing in the text. That means a wheel, key, touch or pointer in the text in the last 0.8 s, or a pointer held there.
  - Text changes the application makes, and the places coming back, don't move it.
  - A cursor move to another page, or onto an image tag, that isn't taken is reported again on the next move. So clicking there afterwards still works.
- **Changing the page.** When another page is chosen, a page-area edit still waiting to be saved (a turn typed in) is saved for the page it was made on, and Page Area closes. Before this, a wait that ended after the switch could have saved it to the new page. An image area of the old page is deselected, as before.

## Image areas stay on the scan when the page area changes

- An image area keeps its place on the scan when the page area is set by hand, reset, or fitted when the page is read. It moves on the page instead.
  - If the new page area cuts an image area, it's clipped. A rectangle is cut along its own sides to the part on the page, then pulled in like an image area being turned (`Quad::kept_on_page`). Any other shape shrinks around its middle.
  - If an image area is entirely outside the new page area, it stays where it was on the page, so it isn't lost and can still be seen and moved.
- In both cases the area remembers where it was on the scan (`Figure.on_scan`, in the manifest only while it's needed). Moving the page area back makes it whole again, in its old place. Editing the area by hand forgets that place. Turning the page turns it too.
- Changes to the page area are still not undoable (Edit ▸ Undo is for the text). Turning the area back restores the image areas, as above.

## Only the user picks the page from the text

Hannu: "If I press 'Kuittaa' or 'Paranna tekoälyllä' on a page, it shouldn't ever switch to a different page. If I'm typing on a certain location in text editor, make sure the page view shows that page. If I move the cursor to a new place in text editor, ensure the page it's in keeps showing until I start scrolling the text view. Even then do not jump into a page opposite of my scrolling direction. Sometimes when I select a page and try to click the cursor into a new location it performs selection."

This replaces the "pinned" rule above: nothing the application does to the text changes the page now, whatever is being edited.

- **Page actions.** Mark Checked, Improve with AI, Read Again, turning, Rescan and adding image areas all change the document text. That used to move the page through the same paths as before: the places coming back, the markers reporting the cursor's page on a text change, and the scroll events from the new text. These never pick a page now.
- **The cursor.** Typing, or moving the cursor with the keys or a click, shows the page the cursor is in. The markers now report the cursor's page at every move and change, so typing in a section whose page isn't shown brings that page. It stays shown, whatever the text does, until the user scrolls the text again.
  - Shortcuts (⌘ or Ctrl) are commands, not typing, and don't count as moving the cursor.
- **Scrolling.** Only the user's own scrolling follows the reading line to another page: a wheel or trackpad, touch, or a press on the scroll bar, within 0.8 s. Scrolling down never goes back to an earlier page, and scrolling up never goes on to a later one (`scrolledTo`). A move of under 2 px is the text flowing again, not scrolling.
- **Click versus selection.** CodeMirror starts a drag selection at the first movement of the pressed pointer, however small. A trackpad click that moves a pixel or two selected the characters in between. So did a click while the text moved under the pointer, as when the shown page changed with the click and the text was re-laid out. Now a press selects only once the pointer has gone 4 px from where it went down (`plainClick.ts`). Until then it stays a cursor where the press began. Double and triple clicks and Shift-click work as before.
  - Checked in a test page with made-up text: a 2 px press, and a press while the text scrolled by 200 px, both only place the cursor; a longer drag and a double click still select.
  - I couldn't reproduce WebKit itself. In Chromium, focusing the editor with its cursor off screen didn't move the text.

## One look for icon buttons

Hannu: "Can you ensure that all the icon buttons are the same style & size."

- Every icon-only button now uses one global class, `button.icon-button` (app.css):
  - 26 × 26 px, with the other buttons' border, surface and 6 px corners
  - the icon 16 px, centered
  - hover in the surface's hover color
  - pressed (`aria-pressed`, or `on`) in the accent tint with an accent border and icon
  - disabled at the usual 45 %
- It's on:
  - New Document (+), which was a bare blue glyph
  - Add Page, which was a filled blue square and is now neutral, and its scan Cancel (×)
  - Join, which was borderless and gray
  - Details (ⓘ), Find, Preview, and Rotate Left and Right (still joined)
  - the error banners' ×
  - the Find bar's Previous, Next and Close (Close was a round borderless ×; its × is now the Lucide one)
  - the calendar's ‹ ›
  - the gap filler's zoom − and +
- The scanner's progress ring takes the same 26 × 26 place as the button it replaces.
- **Buttons that shrink to their icons** when a bar is short of room (packed.ts) become the same 26 × 26 square with a 16 px icon:
  - Add Image Area, Read Again, Improve with AI, Export
  - the zoom bar's Fit Page, Fit Width and Page Area; on that floating bar they're also bordered then, like the others
  - the Find bar's Replace and Replace All, in its tight mode
- Two kinds keep their color: Export stays the blue primary, and Improve with AI keeps its purple (its ✦ and border) as an icon too, so the AI action still stands out.
- Not changed:
  - The Find field's match-case, whole-word and regular-expression toggles stay small (20 px) inside the 26 px field, where a 26 px button wouldn't fit.
  - The page-break toggle inside the text's page markers is part of the line, not a toolbar button.
  - The empty list's Add Page keeps its icon inside its text button.
- Checked in light and dark, at full width and at a narrow width where the bars pack: every icon button measures 26 × 26 with a 16 px icon.

## Reading icons

Hannu: "scan-text for the reading, but could we have a scan-text icon with sparkles?"

- **Read Again** uses Lucide's scan-text. It shows when the page bar packs down to icons.
- **Improve with AI** uses scan-text with a big filled ✦ in place of its top-left corner bracket, drawn in purple (`scanTextAi`). Hannu: "In the AI read icon put the sparkle on the top left corner and a bit bigger". The ✦ is about 25 % bigger than the first version, and the text lines move clear of it: the top line starts after the star, and the other two sit a step lower.
  - I tried four versions at 16 and 32 px in light and dark: the ✦ filled at the top right, filled at the bottom right, smaller at the top right, and Lucide's outlined sparkle. The filled top-right one was the clearest at 16 px. The outlined one blurs into a blob at that size.
- The new icon is used wherever ✦ meant Improve with AI:
  - the page bar's button, in both wide and packed bars
  - the issue list's suggestion button
  - the "improving" progress in the page bar
  - the mark on a page being improved in the page list
- The plain ✦ stays where it marks other AI assist: Details' Suggest and its suggestion, and the AI assist heading in Settings.
