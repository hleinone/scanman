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
- **AI assist (optional)**: for hard pages, such as handwriting, Claude can read the page too.
  You compare its text with yours and choose which to keep.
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

## AI assist (optional)

Vision handles print well, but it often misreads handwriting. For those pages you can ask
Anthropic's Claude to read the page:

1. Get an API key at [console.anthropic.com](https://console.anthropic.com) and paste it under
   Scanman > Settings > AI assist. The key is stored in your macOS Keychain, nowhere else.
2. Select a page and press **Improve with AI**, or use **Improve All with AI** in the toolbar
   for every page that has no AI text yet. A sparkles mark in the page list shows which pages have it.
3. Choose **Compare with AI** above the page text to see your text and Claude's side by side,
   then **Use AI Text** if Claude's is better. You can still edit it afterwards.

The exported PDF and text file use the page's text as you've kept it, so Claude's text gets into
the export only after you press **Use AI Text**.

Privacy and cost: a page image (scaled to 2000 px), together with its OCR text, is sent to
Anthropic only when you press one of the buttons. Each page is billed to your API account,
usually a few cents. Claude is told to transcribe exactly, without translating or correcting,
and to mark words it can't read as `[?]`.

## How it's organized on disk

```
~/Documents/Scanman/
  Tax return 2025/
    scanman.json          page order, check results, OCR, AI and edited text for every page
    pages/                one image per page
    Tax return 2025.pdf   created by Export PDF
    Tax return 2025.txt
```

Removed pages and sets are moved to the Trash, so they can be recovered in Finder.

## Language

The app is available in English and Finnish. Pick one from the **Language** menu (or
System Default to follow macOS); Scanman offers to restart so the change takes effect.

Page-check messages are saved with each page, so pages checked before a language change keep
their messages in the old language until you press **Read Again**.

Translations are in `Resources/<language>.lproj/Localizable.strings`. The keys are the English
text used in the code, and `swift test` checks that both files have the same keys and placeholders.

## Tips

- Put the page face down against the corner mark on the glass, and close the lid.
- 300 dpi is right for most documents. Use 600 dpi for small or faint handwriting.
- Text recognition defaults to Finnish. To change the language, or to detect it automatically, go to Scanman > Settings.
