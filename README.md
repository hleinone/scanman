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
- **Two stages**: **Pages** (Sivut) to scan, check and read the pages, and **Finishing**
  (Viimeistely) to finish the set's document text and export it. The switch is in the middle of
  the toolbar.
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
- **Document text**: the pages combined into one text, the paper's line breaks turned into
  paragraphs over the whole set (also across pages), for finishing touches before export.
- **Export**: any of a searchable PDF of the scans, a PDF typeset from the document text,
  Markdown, and a web page, together in one folder named after the document's title.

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
   **Leave as [?]** keeps a mark. **Done** (⌘S) saves the text as the page's text (after
   combining, as the page's section of the document text); **Cancel** discards the whole session.

   Where to zoom is estimated, not exact: Scanman finds the rows of writing in the scan image,
   uses lines that Apple's text recognition also read as anchors, and counts rows between them
   to place the gap's line. Across the row it follows the gap's position in the line. A light
   band marks the estimated row.

## Finishing: the document text

Page texts keep the line breaks of the paper, which is what gap filling and checking against
the scan need. When every page is checked, **Go to Finishing** (or the **Finishing** switch in
the toolbar) combines the set, after asking: its pages become one **Document Text**, and from
then on that is the text you edit. The pages' own texts in **Pages** are read-only (**Edit in
Document** opens the document text at that page).

Combining joins the lines into paragraphs over the whole set:

- Lines in a paragraph are joined with a space, and hyphenation at line ends is removed
  ("kirjas-" + "tossa" → "kirjastossa"), also when a word or paragraph continues on the next
  page. Real hyphens stay: before an uppercase letter ("Etelä-Suomi"), after an abbreviation
  ("EU-maat"), and in words the macOS spell checker knows only with a hyphen ("linja-auto").
- Paragraphs are kept: at blank lines, and after a short line that ends a sentence when the next
  line starts like a new paragraph. List items (`-`, `•`, `*`, `+`, `1.`, `2)`) stay on their own
  lines, and Markdown headings (`# Title`), image lines, quotes, code and tables stay blocks of
  their own.

In Finishing:

- The scan of the page you're reading is shown above the text and follows it as you scroll.
  Clicking a page in the list goes to that page in the text; **Open Page** in its right-click
  menu opens it in Pages.
- Grey "— Page 4 —" lines are the page markers: where each scanned page starts. When a
  paragraph continues on the next page, the marker comes after the paragraph. The exports made
  from the text leave the markers out.
- The text can be edited: headings, emphasis and other finishing touches, with Find & Replace,
  spell checking and a Markdown preview. It's saved by itself a moment after you stop typing
  (and when you leave Finishing or quit). **Details** sets the title, author, date and other
  details written into the exports' metadata; they're saved as you type them too.
- Pages that still have [?] gaps are listed above the text, with **Fill Gaps** to fill them on
  the page, where each one is shown on the scan; the filled text goes into the page's section of the
  document text.
- **Read Again**, **Improve with AI** and **Rescan** on a page ask first, then replace that
  page's section of the document text (between its page markers) with its new text. Your other
  edits stay, and Undo brings the old text back.
- Pages added after combining aren't in the document text until you click **Add to Document**;
  removed pages' sections stay until **Remove from Document**.
- Pages moved in the list after combining keep their place (and number) in the document text
  until you click **Reorder Document**, which puts the pages' sections in the new order and
  numbers the page markers anew. Until then, "Page N" in Finishing, in dialogs and in messages is
  the page's number in the document text, and the exports follow the document's order.
- **Combine Again** makes the document text anew from the pages, replacing your edits (it asks
  first, and Undo brings them back).

## Markdown and image areas

The text is Markdown: plain text is valid as it is, and **Improve with AI** marks real headings
(`# Title`), lists and clear emphasis. Pictures, photos, drawings, maps and stamps become
*image areas* on the page, and the text refers to each with an image tag on a line of its own,
`![description](figure:ID)`.

The preview, the website and the PDF from the document text understand full Markdown
(CommonMark with GitHub's extensions, parsed with Apple's
[swift-markdown](https://github.com/swiftlang/swift-markdown)): headings, emphasis,
strikethrough, `<u>underline</u>`, quotes, nested and task lists, code, links, rules and tables
with alignment. Other HTML is shown as text.

- Claude returns the areas it finds with its text, and reading a page finds areas on
  its own (dense blocks of ink that aren't text). Both go into the text right away, at their
  place; areas you remove stay removed when the page is read again.
- Selecting an image (the cursor in its tag, a click on its area on the scan, or a click on it in
  the preview) selects its area on the scan, to move, resize (each corner on its own), fit to
  the photo's corners, or remove (✕ or Delete).
- **Add Image** (the picture-with-plus button) adds an image tag at the cursor; then drag on the
  scan to mark its area (Escape cancels).
- An image tag typed by hand whose area isn't marked yet is red; with the cursor in it, drag on
  the scan to mark it.
- This works the same in Pages and in Finishing, and all of it can be undone.

## Export

The exports are in Finishing, under **Export** in the toolbar. Its dialog has a checkbox for
each format and the place to save in (the set's own folder until another is chosen; the
formats and place are remembered). Everything chosen goes into one folder named after the
document's title (its details' title, or the set's name), and the files of the chosen formats
in it are replaced on the next export:

- **Searchable PDF of the Scans**: the scanned pages (in the document's order), with each page's
  section of the document text as an invisible layer, so the PDF can be searched and its text
  copied. Saved as "<title> (original).pdf" ("(alkuperäinen)" in Finnish).
- **PDF from the Document Text**: the document text typeset anew on A4, with its headings, lists,
  tables, images and page numbers. Saved as "<title>.pdf".
- **Markdown** and **Web Page (index.html)**: the document text as `<title>.md` or `index.html`.
  Both link to the image areas cut from the full-resolution scans in one shared `images`
  folder (`p3-fig1.jpg`: page 3, first image). The folder can be moved as a whole.

The document's details (**Details** in Finishing) go into each export's metadata, never into
its text.

## How it's organized on disk

```
~/Documents/Scanman/
  Tax return 2025/
    scanman.json          page order, check results, OCR, AI and edited text for every page,
                          and the document text
    pages/                one image per page
    Tax return 2025.pdf          Searchable PDF of the Scans
    Tax return 2025 (text).pdf   PDF from the Document Text
    Tax return 2025 (Markdown)/  Markdown and Images (Folder)
    Tax return 2025 (website)/   Website (Folder)
```

Removed pages and sets, and the old images of rescanned or rotated pages, are moved to the Trash, so they can be recovered in Finder. If a page's image file goes missing (for
example the drive with the library isn't connected), the page and its text are kept and the page
is marked **Image missing** until the file is back.

## Languages

**Text language.** Each document set has its own language for text recognition and Improve
with AI. You pick it when you create the set (preselected with the language last chosen for a
set, Finnish to start with) and can change it in the toolbar's
language menu or with **Edit Set…** in the set's right-click menu. Scanman then offers to read
all pages again; pages you've corrected by hand keep your text, and once the set is combined
the document text isn't changed (**Read Again** on a page updates its section of it). Sets made before this setting existed are treated as Finnish.

**Application language.** The application itself is available in English, Finnish, Swedish, German, French and Spanish. Pick one under
Settings > General > Application language (or System Default to follow macOS). Scanman offers to restart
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
