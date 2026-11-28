# Scanman

A macOS app for digitizing printed and handwritten documents with a flatbed scanner
(built for a Canon TS3300 Series, but any scanner macOS's Image Capture can use will work).

- **Document sets**: each set is its own folder in the library (default `~/Documents/Scanman`).
- **Scan**: one page at a time from the flatbed. Each new page goes to the end of the set.
- **Page check**: after every scan the app flags a page when text runs into an edge of the scan
  (part of the page is probably cut off), when ink touches an edge, when the page is tilted,
  or when it looks blank. Flagged edges are marked in red or orange on the preview.
- **Page order**: drag pages in the list, or use the right-click menu. Rescan, rotate or remove pages.
- **OCR**: Apple's Vision framework reads printed text and handwriting on your Mac. Nothing is
  uploaded. You can correct the text of each page by hand.
- **Export**: one searchable PDF per set (the scans with an invisible text layer), plus a `.txt`
  with all the text. Both are saved inside the set's folder.

## Requirements

- macOS 14 Sonoma or later
- Xcode 15 or later (or the Xcode Command Line Tools)

## Build and run

```sh
./scripts/build-app.sh
open build/Scanman.app
```

Or open `Package.swift` in Xcode and press Run.

Run the tests with `swift test`.

## How it's organized on disk

```
~/Documents/Scanman/
  Tax return 2025/
    scanman.json          page order, check results and text for every page
    pages/                one image per page
    Tax return 2025.pdf   created by Export PDF
    Tax return 2025.txt
```

Removed pages and sets are moved to the Trash, so they can be recovered in Finder.

## Tips

- Put the page face down against the corner mark on the glass, and close the lid.
- 300 dpi is right for most documents. Use 600 dpi for small or faint handwriting.
- Text recognition defaults to Finnish. To change the language, or to detect it automatically, go to Scanman > Settings.
