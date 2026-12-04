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
