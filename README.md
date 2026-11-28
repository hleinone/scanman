# Scanman

A macOS app for digitizing printed and handwritten documents with a flatbed scanner
(built for a Canon TS3300 Series, but any scanner macOS's Image Capture can use will work).

- **Document sets**: each set is its own folder in the library (default `~/Documents/Scanman`),
  with its own text language (Finnish unless you pick another when you create the set).
- **Scan**: one page at a time from the flatbed. Each new page goes to the end of the set.
- **Page check**: after every scan the app flags a page when text runs into an edge of the scan
  (part of the page is probably cut off), when ink touches an edge, when the page is tilted,
  or when it looks blank. Flagged edges are marked in red or orange on the preview. Once you've
  looked at a warning and it's fine, dismiss it with its ✓ button; dismissed warnings can be shown
  and restored, and no longer count for the page's status or the export check.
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

1. Get an API key. Settings > AI assist walks you through it, with links:
   1. Sign in or create an account at the [Claude Console](https://platform.claude.com/).
   2. Add credit under [Billing](https://platform.claude.com/settings/billing). The API is pay as
      you go and separate from a Claude.ai subscription.
   3. Open [API keys](https://platform.claude.com/settings/keys), press **Create key** and name it,
      for example Scanman.
   4. Copy the key (it starts with `sk-ant-` and is shown only once), paste it into Settings and
      press **Save**. **Test Key** checks it with one tiny request, which costs a tiny amount.

   The key is stored in your macOS Keychain, nowhere else.
2. Select a page and press **Improve with AI**, or use **Improve All with AI** in the toolbar
   for every page that has no AI text yet. A sparkles mark in the page list shows which pages have it.
3. Choose **Compare with AI** above the page text to see your text and Claude's side by side,
   then **Use AI Text** if Claude's is better. You can still edit it afterwards.
4. Claude marks words it can't read as `[?]`. **Fill Gaps** steps through them one at a time,
   showing the place on the scan (zoomable, or the whole page) and the line around the gap, with
   a field for the missing word. Return moves to the next gap; **Leave as [?]** keeps a mark.
   Done saves the filled text as the page's text; Cancel discards it.

   The scan position comes from matching the line to the lines Apple's text recognition found
   on the page, and the spot within the line is estimated from the character position, so it's
   close but not exact. Lines that can't be matched (often the hardest ones) are placed between
   their nearest matched neighbours and marked "Approximate location".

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

## Languages

**Text language.** Each document set has its own language for text recognition and Improve
with AI. You pick it when you create the set (preselected from Settings > Text recognition >
Default language for new sets, Finnish to start with) and can change it with **Edit Set…** in the
set's right-click menu. Scanman then offers to read all pages again; pages you've corrected by
hand keep your text. Sets made before this setting existed are treated as Finnish.

**App language.** The app itself is available in English and Finnish. Pick one under
Settings > General > App language (or System Default to follow macOS). Scanman offers to restart
so the change takes effect.

Translations are in `Resources/<language>.lproj/Localizable.strings`. The keys are the English
text used in the code, and `swift test` checks that both files have the same keys and placeholders.

## Tips

- Put the page face down against the corner mark on the glass, and close the lid.
- 300 dpi is right for most documents. Use 600 dpi for small or faint handwriting.
- If a set mixes languages, choose Detect automatically as its text language.
