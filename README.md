<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" alt="Scanman icon">
</p>

# Scanman

A macOS app for digitizing printed and handwritten documents with a flatbed scanner
(built for a Canon TS3300 Series, but any scanner macOS's Image Capture can use will work).

## Install

Install Scanman with [Homebrew](https://brew.sh):

```sh
brew install --cask hleinone/tap/scanman
```

It needs macOS 14 Sonoma or later on an Apple silicon Mac. Releases are signed with a Developer ID
and notarized by Apple. Update with `brew upgrade --cask scanman`.

## Features

- **Document sets**: each set is its own folder in the library (default `~/Documents/Scanman`),
  with its own text language (Finnish unless you pick another when you create the set).
- **Scan**: one page at a time from the flatbed. Each new page goes to the end of the set.
- **Page check**: after every scan the app flags a page when text runs into an edge of the scan
  (part of the page is probably cut off), when ink touches an edge, when the page is tilted,
  or when it looks blank. Flagged edges are marked in red or orange on the preview. Once you've
  looked at a warning and it's fine, dismiss it with its ✓ button; dismissed warnings can be shown
  and restored, and no longer count for the page's status or the export check.
- **Page order**: drag pages in the list, or use the right-click menu. Rescan, rotate or remove pages.
  Rescanning a page you've corrected (or that has AI text) asks first, since the new scan is read from scratch.
- **OCR**: Apple's Vision framework reads printed text and handwriting on your Mac. Nothing is
  uploaded. You can correct the text of each page by hand.
- **AI assist (optional)**: for hard pages, such as handwriting, Claude can read the page too.
  You compare its text with yours and choose which to keep.
- **Document text**: the paper's line breaks turned into paragraphs over the whole set, removing
  hyphenation at line ends, also across pages. Made by itself from the pages, for finishing
  touches before export.
- **Export**: one searchable PDF per set (the scans with an invisible text layer), plus a `.txt`
  with all the text, or a text-only PDF typeset on A4. All are saved inside the set's folder.

## Build and run

Building needs Xcode 15 or later (or the Xcode Command Line Tools).

```sh
./scripts/build-app.sh
open build/Scanman.app
```

Or open `Package.swift` in Xcode and press Run.

The script signs the app with your "Apple Development" (or "Developer ID Application")
identity when the keychain has exactly one, so macOS remembers the app's permissions, such
as access to the Documents folder, across rebuilds. Set `CODESIGN_IDENTITY` to choose an
identity, or to `-` for an ad-hoc signature. Without an identity the app is signed ad-hoc,
and macOS asks for folder access again after every build.

Run the tests with `swift test`.

The app icon's master is `design/icon-source-v7-1.jpg`. Run
`./scripts/make-icon.sh` to regenerate `Resources/AppIcon-1024.png` and
`Resources/AppIcon.icns` from it (it sets up a Pillow/numpy venv in
`~/.cache/scanman-icon-venv` on first run).

## AI assist (optional)

Vision handles print well, but it often misreads handwriting. For those pages you can ask
Anthropic's Claude to read the page:

1. Get an API key. Settings > AI assist walks you through it, with links:
   1. Sign in or create an account at the [Claude Console](https://platform.claude.com/).
   2. Add credit under [Billing](https://platform.claude.com/settings/billing). The API is pay as
      you go and separate from a Claude.ai subscription.
   3. Open [API keys](https://platform.claude.com/settings/keys), click **Create key** and name it,
      for example Scanman.
   4. Copy the key (it starts with `sk-ant-` and is shown only once), paste it into Settings and
      click **Save**. **Test Key** checks it with one tiny request, which costs a tiny amount.

   The key is stored in your macOS Keychain, nowhere else.
2. Select a page and click **Improve with AI**, or use **Improve All with AI** in the toolbar
   for every page that has no AI text yet. A sparkles mark in the page list shows which pages have it.
3. Choose **Compare with AI** above the page text to see your text and Claude's side by side,
   then **Use AI Text** if Claude's is better. You can still edit it afterwards.
4. Claude marks words it can't read as `[?]`. **Fill Gaps** steps through them. It shows the
   whole page, zoomed in on where the gap probably is (drag to move, scroll or pinch to zoom;
   **Fit Page**, **Fit Width** and **Back to Gap** reset the view), and the gap's line with the lines before
   and after it in an editor. The `[?]` is selected, so you can just type the word, and you can
   correct other words there too. Return goes to the next gap (Shift-Return adds a line);
   **Leave as [?]** keeps a mark. **Done** (⌘S) saves the text as the page's text; **Cancel**
   discards the whole session.

   Where to zoom is estimated, not exact: Scanman finds the rows of writing in the scan image,
   uses lines that Apple's text recognition also read as anchors, and counts rows between them
   to place the gap's line. Across the row it follows the gap's position in the line. A light
   band marks the estimated row (**Mark the row** turns it off).

## Joining lines

Page texts keep the line breaks of the paper, which is what gap filling and the scans PDF
need. The set's **Document Text** (the row above the pages, or **Document Text** in the toolbar)
has the lines joined into paragraphs over the whole set, as one document. It's made by itself
when opened (and before exports), and made again whenever the pages have changed:

- Lines in a paragraph are joined with a space, and hyphenation at line ends is removed
  ("kirjas-" + "tossa" → "kirjastossa"), also when a word or paragraph continues on the next
  page. Real hyphens stay: before an uppercase letter ("Etelä-Suomi"), after an abbreviation
  ("EU-maat"), and in words the macOS spell checker knows only with a hyphen ("linja-auto").
- Paragraphs are kept: at blank lines, and after a short line that ends a sentence when the next
  line starts like a new paragraph. List items (`-`, `•`, `*`, `+`, `1.`, `2)`) stay on their own
  lines, and Markdown headings (`# Title`) and image lines stay blocks of their own.
- Pages that still have [?] gaps are listed above the text, with **Fill Gaps** to fill them on
  the page, where each one is shown on the scan. The document text follows.
- The document text can be edited: headings, emphasis and other finishing touches, with Find &
  Replace, spell checking and a Markdown preview. Grey "— Page 4 —" lines mark where each scanned
  page starts; when a paragraph continues on the next page, the mark comes after the paragraph.
- Once edited by hand, it isn't made again by itself. If pages change afterwards (edits, gap
  filling, rescans, added, removed or reordered pages), a note offers **Join Again** (which
  replaces your edits; Undo brings them back) or **Ignore**.

## Markdown and image areas

The text is Markdown: plain text is valid as it is, and **Improve with AI** marks real headings
(`# Title`), lists and clear emphasis. Pictures, photos, drawings, maps and stamps become
*image areas* on the page, and the text refers to each with a line of its own,
`![description](figure:ID)`.

The preview, the web page and the text-only PDF understand full Markdown (CommonMark with
GitHub's extensions, parsed with Apple's [swift-markdown](https://github.com/swiftlang/swift-markdown)):
headings, emphasis, strikethrough, `<u>underline</u>`, quotes, nested and task lists, code,
links, rules and tables with alignment. Other HTML is shown as text. Join Lines keeps quotes,
code and setext headings as they are.

- Claude returns the areas it finds with its transcription, and reading a page finds areas on
  its own (dense blocks of ink that aren't text). Both go into the text right away, at their
  place; areas you remove stay removed when the page is read again.
- With the cursor in an image line, its area is selected on the scan, to move, resize (each
  corner on its own), fit to the photo's corners, or remove (✕ or Delete). **Image Areas** in
  the page image's corner shows them all for editing, and a drag on the paper adds one.
- **Add Image** (the picture-with-plus button) adds an image at the cursor with an estimated
  area, to adjust on the scan. Its menu also brings back detected areas you removed.
- An image line typed by hand whose area isn't marked yet is red; with the cursor in it, drag
  on the scan to mark it.
- The document text shows the scan of the page the cursor is on above the text, and images can
  be added and edited there the same way. All of it can be undone.

## Export

- **Export PDF** (the button) or **Export PDF with Scans**: the scans with an invisible text layer from
  each page's text, so the PDF can be searched and copied, plus a `.txt` file (the document text
  if it's up to date, otherwise page by page).
- **Export Text-only PDF…** (the arrow next to the button): the document text typeset on A4, with the set
  name as the title and page numbers. Option: mark where each scanned page starts. If you've
  edited the document text and pages have changed since, Scanman asks whether to join again, use
  the text as it is, or export the pages line by line. Saved as "<set name> (text).pdf" ("(teksti)" in Finnish).
  Headings and lists are typeset, and image areas are included as images.
- **Export Markdown with Images** and **Export Web Page with Images**: the text (the document text
  if it's up to date, otherwise page by page) as `<set name>.md` or `<set name>.html` in a folder
  named after the set, with the image areas cut from the full-resolution scans in its `images`
  folder (`p3-fig1.jpg`: page 3, first image). Word opens the web page, images included, and
  can save it as a .docx.

## How it's organized on disk

```
~/Documents/Scanman/
  Tax return 2025/
    scanman.json          page order, check results, OCR, AI and edited text for every page
    pages/                one image per page
    Tax return 2025.pdf   created by Export PDF
    Tax return 2025.txt
    Tax return 2025 (text).pdf   created by Export Text-only PDF
```

Removed pages and sets are moved to the Trash, so they can be recovered in Finder. If a page's image file goes missing (for
example the drive with the library isn't connected), the page and its text are kept and the page
is marked **Image missing** until the file is back.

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

## Releasing

1. Set `CFBundleShortVersionString` in `Resources/Info.plist` (for example `0.2.0`) and commit.
2. Tag and push: `git tag v0.2.0 && git push origin v0.2.0`. The tag must match the version.
3. The Release workflow runs the tests, builds the app, signs it with the Developer ID,
   notarizes and staples it, and uploads `Scanman-<version>.zip` to a GitHub release whose
   notes give the cask's `version` and `sha256`.
4. Put those values in `Casks/scanman.rb` in
   [hleinone/homebrew-tap](https://github.com/hleinone/homebrew-tap), then check with
   `brew audit --cask hleinone/tap/scanman` and `brew install --cask hleinone/tap/scanman`.

`./scripts/package-release.sh` builds the same zip locally (unsigned unless `CODESIGN_IDENTITY`
and the notary variables are set; see the script).

The workflow needs these GitHub Actions secrets:

- `DEVELOPER_ID_CERTIFICATE_BASE64`: the Developer ID Application certificate and its private
  key, exported from Keychain Access as a `.p12` and base64-encoded.
- `DEVELOPER_ID_CERTIFICATE_PASSWORD`: the password of that `.p12`.
- `APPLE_NOTARY_KEY_BASE64`: an App Store Connect API key (`AuthKey_<id>.p8`), base64-encoded.
- `APPLE_NOTARY_KEY_ID`: that key's ID.
- `APPLE_NOTARY_ISSUER_ID`: the App Store Connect issuer ID.

## License

MIT. See [LICENSE](LICENSE).
