# Phase 0 results

> **History.** Written while Scanman's Rust version was planned and built (December 2026),
> and not kept up to date since. The README describes the application as it is now.

Status: 2026-12-03, on the `rust` branch. All six spikes done on macOS; scanning on Linux
and Windows waits for those machines. Each spike's code is under `spikes/`.

| # | Spike | Result | Commit |
|---|---|---|---|
| 1 | Scanning from Rust on macOS (ImageCaptureCore) | **Works** over the network and USB (both via eSCL); SANE, WIA not yet tried | 1eaa7b1 |
| 2 | Tesseract vs Apple Vision on Hannu's corrected pages | **Workable.** Word error ~3 % vs ~0.5 % (biased to Vision) | (scratch only) |
| 3 | Searchable scan PDF (krilla, invisible text) | **Works**, also in PDFKit/Preview | 30a8447 |
| 4 | PDF from Markdown (comrak → Typst) | **Works** | 30a8447 |
| 5 | Tauri 2 + Svelte + CodeMirror + Voikko + scan view | **Works**, hand-tested | 6342c3a, 3e75515, c9851bf |
| 6 | Universal macOS build (Tesseract, Voikko, Tauri) | **Works** with two workarounds | d56f713 |

## Spike 1: scanning on macOS

- `spikes/scan` (`spike-scan list`, `spike-scan scan --dpi 300 --gray out.png`) with
  `objc2-image-capture-core`; one `define_class!` delegate for browser and scanner, events
  over a channel, the main run loop turned in 0.1 s slices with a timeout per step.
- ImageCaptureCore found the TS3300 **over the network** (`ICTransportTypeTCPIP`), so its
  Wi-Fi works with the Mac: flatbed only, 75–600 dpi, 8-bit, bed 216 × 297 mm.
- A 300 dpi grey scan of the full bed took 15 s: 2550 × 3508 px, 1.9 MB PNG.
- No macOS permission prompt for listing or scanning.
- USB works too: macOS tunnels the TS3300's eSCL over IPP-over-USB to localhost (Bonjour
  lists it local-only), so ImageCaptureCore reports `ICTransportTypeTCPIP` even on the cable.
  A USB scan is told apart by the scanner resolving to localhost, not by the transport type.
  300 dpi grey full bed over USB: 12.7 s, 2550 × 3508 px, 1.9 MB PNG.
- This also shows the TS3300 answers eSCL, so the planned eSCL backend can be tested on
  real hardware, over the network and (on macOS and Linux with ipp-usb) over USB.
- Not yet tried: the "no scanner found" path (needs the scanner unreachable).

## Spike 2: Tesseract 5.5.5 vs Vision

18 pages from 2 sets that have hand-corrected text (taken as the truth). Tesseract with
`fin` from `tessdata_best`, `--oem 1 --psm 3`. Only aggregate numbers were kept.

| 15 pages (3 outliers left out) | Mean CER | Median CER | Mean WER | Median WER |
|---|---|---|---|---|
| Vision | 0.003 | 0.000 | 0.005 | 0.000 |
| Tesseract | 0.005 | 0.002 | 0.031 | 0.017 |

- The 3 outliers score badly for both engines because their corrected text no longer
  lines up with the page image (text moved between pages); not OCR failures.
- Biased to Vision: the corrected texts started out as Vision's output.
- Tesseract: about 2.5 s per page on the Mac.
- No page had AI text, so handwriting wasn't measured. Handwriting goes to Claude anyway.
- Conclusion: Tesseract is good enough for print; poor copies and handwriting are suggested
  for Improve with AI, as planned.

## Spike 3: searchable scan PDF

- `krilla` 0.8: the scan as a full-page image, each OCR line as text with fill opacity 0,
  stretched horizontally to its box. No PDF render mode 3 needed.
- `pdftotext` and PDFKit both extract the text with ä/ö/Ä/Ö; PDFKit's search finds a word
  with bounds over the scanned word; rendering is unchanged by the text layer.
- Metadata (title, author, keywords, language) written.

## Spike 4: PDF from the document text

- comrak (GFM) → Typst markup (≈250 lines) → `typst` 0.15 via `typst-as-lib` 0.18 → PDF.
- Headings, emphasis, strike, `<u>`, nested and task lists, quote, table with alignment,
  image with caption ("Kuva 1" from `lang: "fi"`), links, rule, code, page numbers, metadata.
- Typst-special characters in text are escaped; other HTML shows as text.
- The real build bundles a complete font family (the test machine lacked italics).

## Spike 5: Tauri window

- Tauri 2.13, Svelte 5, TypeScript, Vite, CodeMirror 6. Scan served by a custom URI scheme.
- Voikko spelling through a `check_words` command (own thread, the handle isn't `Send`),
  half a second after typing stops; webview spellcheck off. Squiggles on exactly the typos.
- Save command, live EN/FI switch without restart, menu with About rebuilt per language.
- Release build 11.8 MiB (arm64), 28 s. Frontend JS 580 KB (mostly CodeMirror).
- Tauri 2.13 needs **Rust 1.92**: the workspace `rust-version` goes up from 1.88.
- Hand test: a dragged quad corner moved twice as fast as the cursor (each move handled on
  the corner and again on the scan view); fixed in c9851bf. Pan, zoom, Fit buttons and
  menu work (hand-tested by Hannu).

## Spike 6: universal macOS build

- `tesseract-rs` 0.6.1 (static Tesseract + Leptonica): arm64 and x86_64 build cleanly,
  `lipo` gives a 7.6 MB binary depending only on system libraries; identical text from both
  architectures (x86_64 under Rosetta). To pin in CI: its GitHub downloads, its 105 MB cache
  and `TESSERACT_RS_TESSDATA_VARIANT`.
- libvoikko 4.3.3 from source, static, `--disable-hfst`: 23–29 s per architecture,
  1.3 MB universal `libvoikko.a`.
- `tauri build --target universal-apple-darwin`: 26.6 MiB application, no Homebrew
  dependency, Finnish dictionary in `Contents/Resources/voikko`; spelling verified natively
  and under Rosetta. `spikes/tauri/scripts/universal.sh` does it all from scratch (59 s).
- Workarounds:
  1. **voikko-rs 1.1.0 bug:** `Voikko::new(lang, Some(path))` frees the path before
     libvoikko reads it. Worked around with `VOIKKO_DICTIONARY_PATH`. For the real
     application: fix upstream or write a small own binding crate (the only crate allowed
     `unsafe`).
  2. Homebrew's dictionary files are read-only; the script copies them writable.
- Still to do for releases: build the voikko-fi dictionary ourselves (needs foma) instead
  of taking it from Homebrew.
- Licence: libvoikko and the dictionary are GPL-2.0-or-later and now linked statically.
  Decided by Hannu: Voikko moves into a separate GPL spelling helper program (all
  languages), downloaded on demand; Scanman's own bundle stays MIT and about 5 MB smaller.

## Changes to the plan from Phase 0
- Scan PDF: krilla with opacity-0 text (not pdf-writer).
- Workspace `rust-version` 1.92 (Tauri 2.13), done in 839894d.
- Spelling: a separate GPL helper `scanman-spell` (Voikko + Hunspell dictionaries),
  downloaded on demand; own small libvoikko binding inside it; voikko-fi built in CI.
- Pin tesseract-rs downloads and cache in CI.
