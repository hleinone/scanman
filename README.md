<p align="center">
  <img src="design/AppIcon-1024.png" width="128" alt="Scanman icon">
</p>

# Scanman

A desktop application for digitizing printed and handwritten documents with a flatbed
scanner: scan the pages, check that each one was scanned whole, keep each document's pages in
order in a folder of its own, read their text, finish it into one document and export it as
PDFs, Markdown or a web page.

Scanman is written in Rust with a [Tauri](https://tauri.app) window (from version 0.4.0; the
versions before it were a Swift application for macOS only). It runs on macOS (Apple silicon
and Intel) and, from version 0.5.0, on 64-bit Windows. Scanning uses macOS's Image Capture or
Windows' WIA, so any scanner that works with them works with Scanman (it's built with a Canon
TS3300 Series).

## Install

Install Scanman with [Homebrew](https://brew.sh):

```sh
brew install --cask hleinone/tap/scanman
```

It needs macOS 11 Big Sur or later. Releases are signed with a Developer ID and notarized by
Apple. Update with `brew upgrade --cask scanman`.

Coming from the Swift versions (0.3.1 and earlier): the upgrade replaces the application. Its
documents aren't carried over (they stay in `~/Documents/Scanman`, unlisted), the Claude API
key has to be entered again in Settings, and the languages are downloaded again in Manage
Languages.

On Windows, download `Scanman_<version>_x64-setup.exe` from the
[latest release](https://github.com/hleinone/scanman/releases/latest) and run it. The installer
isn't signed yet, so Windows SmartScreen asks before running it (More info, Run anyway).

## Features

- **Documents**: each document is a folder of its own in the library,
  `~/Documents/Scanman`, with its scanned pages and their texts. Documents made by the Swift
  versions (before 0.4.0) in the same folder aren't listed; their files are left as they are.
- **Add pages**: scan a page from the flatbed (150, 300 or 600 dpi, grayscale or color), or
  import image files (also by dragging them onto the page list). New pages go to the end.
- **Page check**: each page is checked when it's read. Scanman warns when text runs into an
  edge of the scan (part of the page is probably cut off), when ink touches an edge, when the
  text is tilted, and when the page looks blank or has no text. A warning that turns out fine
  can be dismissed.
- **Page area**: the part of the scan that is the page, fitted to the paper's edge or the text,
  and adjustable by hand (moved, resized and turned). Its size can be picked from
  paper sizes (A3, A4, A5, B5, Letter, Legal). Several selected pages can get the
  same area at once (Page Area with them selected), their scans shown on top of each other.
- **Several pages at once**: with more than one page selected, the scan view shows their pages
  on top of each other, and Read Again, Improve with AI, Rotate and Page Area work on them all.
  A click in the text, or on a single page, goes back to one page.
- **Page order**: drag pages in the list, or use their context menu. Rescan, rotate or remove
  pages (rotate and remove several selected at once); removed pages and replaced images go to
  the Trash. Several selected documents can be exported or moved to the Trash together.
- **Text recognition** with [Tesseract](https://github.com/tesseract-ocr/tesseract), on your
  computer. Each document has a text language, or **Detect automatically** chooses among the
  downloaded languages.
- **Language packs**: a language's Tesseract model, its language detection data and, where
  there is one, its spelling dictionary, downloaded when you add the language (**Manage
  Languages…**). 40 languages that use the Latin script are offered.
- **Spell checking** in the text editor, with Finnish checked by Voikko.
- **AI assist (optional)**: **Improve with AI** has Anthropic's Claude read a page again,
  which helps most with handwriting. Words Claude can't read are marked `[?]`, and **Fill
  Gaps** steps through them next to the matching part of the scan. **Suggest with AI** in the
  document's **Details** suggests a description, keywords, the author and the date.
- **Document text**: all the pages' texts in one editor beside the scan, with a page marker
  where each page starts. Each marker says whether the paragraph continues across the page
  break or a new one starts there; the exports join the paragraphs that continue.
- **Markdown and image areas**: the text is Markdown. Pictures on a page are marked as image
  areas on the scan, and an image tag `![description](figure:ID)` puts them into the text.
  **Preview** shows the text as it will be exported.
- **Export**, all into one folder named after the document's title:
  - a **searchable PDF of the scans**, with the text as an invisible layer,
  - a **PDF from the document text**, typeset anew on A4 with [Typst](https://typst.app),
  - **Markdown** and a **web page**, with the image areas cut from the scans.

  Several documents export at once: select them in the documents list with ⌘-click or
  ⇧-click and Control-click them for **Export**; each goes into a folder of its own.
- **Details**: title, author, date, language, description, keywords and source, written into
  the exports' metadata.
- The user interface is in English, Finnish, German, French, Spanish and Swedish.

Nothing leaves your computer except the downloads of language packs, and, only when you use
AI assist, the page image or document text sent to Anthropic's API with your own API key
(kept in the system's keychain).

## How it's kept on disk

```
~/Documents/Scanman/
  Letters 1950/
    scanman.json    the pages in order, their check results, texts and image areas, the
                    document text and its details
    pages/          one image per page
```

Language packs are kept in `~/Library/Application Support/me.hleinone.Scanman/tessdata`,
settings in `~/Library/Application Support/me.hleinone.Scanman`.

## Languages

Text recognition offers Afrikaans, Albanian, Azerbaijani, Basque, Bosnian, Catalan, Croatian,
Czech, Danish, Dutch, English, Esperanto, Estonian, Filipino, Finnish, French, German,
Hungarian, Icelandic, Indonesian, Irish, Italian, Latin, Latvian, Lithuanian, Malay, Maori,
Norwegian, Polish, Portuguese, Romanian, Slovak, Slovenian, Spanish, Swahili, Swedish,
Turkish, Vietnamese, Welsh and Yoruba: every Latin-script language that both Tesseract's
`tessdata_best` models and the [Lingua](https://github.com/pemistahl/lingua-rs) language
detector have. Languages in other scripts would need detection models of those scripts in
the application too, so they aren't offered yet.

A language pack downloads, each pinned to its SHA-256:

- the language's `tessdata_best` 4.1.0 model, from GitHub,
- its Lingua 1.3.0 detection data, from crates.io,
- its spelling dictionary, if Scanman has one for it: Finnish is Voikko's dictionary, from
  this repository's release `spell-data-1`; the others are Hunspell dictionaries from
  [wooorm/dictionaries](https://github.com/wooorm/dictionaries) (each with its license, shown in
  Manage Languages),
- with the first dictionary, the spelling helper `scanman-spell`, from this repository's
  release `spell-helper-1`. It's a program of its own, under the GPL-2.0-or-later because
  libvoikko is; Scanman starts it and talks to it over pipes.

The application itself holds Tesseract's orientation model and its Latin-script model, for
detecting the language.

## Building

You need:

- Rust (1.92 or later) with the `aarch64-apple-darwin` and `x86_64-apple-darwin` targets,
- Node.js (24) and npm,
- Xcode or the Xcode Command Line Tools, and CMake (tesseract-rs builds Tesseract and Leptonica
  from source),
- for the spelling helper and its tests, libvoikko: `brew install libvoikko`.

Build the universal application:

```sh
app/scripts/universal.sh
```

It fetches the bundled detection models into `target/tessdata/bundled`, writes the third-party
notices (`app/scripts/notices.mjs`), runs the window's checks and tests, and builds
`target/universal-apple-darwin/release/bundle/macos/Scanman.app`.

To work on it, run the window with hot reloading (after `universal.sh` has run once, or
`app/scripts/notices.mjs` and `cargo run -p scanman-ocr --bin scanman-tessdata -- bundled
target/tessdata/bundled`):

```sh
cd app && npm ci && npx tauri dev
```

`SCANMAN_FAKE_SCANNER=1` gives a made-up scanner; `SCANMAN_LIBRARY=/some/folder` uses another
library folder. `app/scripts/spelling-dev.sh` puts a spelling helper built against Homebrew's
libvoikko, and the Finnish dictionary, where the application looks for them.

Tests:

```sh
cargo test --workspace
cargo clippy --workspace --all-targets
(cd app && npm run check)
```

`npm run check` type-checks the window, checks that every translation in `locales/`
has the same messages as `locales/en.ftl` (`app/scripts/check-locales.mjs`), and runs its tests.

The icon's master is `design/icon-source-v7-1.jpg`. `scripts/make-icon.sh` makes
`design/AppIcon-1024.png` from it and the application's icons from that.

## Releasing

1. Set the version in `app/src-tauri/tauri.conf.json`, `Cargo.toml` (`[workspace.package]`)
   and `app/package.json` (then `npm install` in `app` for `package-lock.json`), and commit.
   `scripts/check-version.sh` checks that they agree.
2. Tag and push: `git tag v0.4.0 && git push origin v0.4.0`. The tag must be `v` and the
   version.
3. The Release workflow (`.github/workflows/release.yml`) runs `scripts/package-release.sh`:
   the tests, the universal build signed with the Developer ID and the hardened runtime,
   notarization and stapling, and `Scanman-<version>.zip`, made with `ditto` and checked
   again after unzipping. It publishes the zip as the tag's release, with the cask's `version`
   and `sha256` in its notes. At the same time it runs the Windows workflow, and attaches its installer,
   `Scanman_<version>_x64-setup.exe`, and that file's sha256 to the same release.
4. Put those values in `Casks/scanman.rb` in
   [hleinone/homebrew-tap](https://github.com/hleinone/homebrew-tap) (`docs/homebrew-cask.rb`
   is the cask for this application, to copy there), then check with
   `brew audit --cask hleinone/tap/scanman` and `brew install --cask hleinone/tap/scanman`.

`scripts/package-release.sh` does the same on a Mac. Without `CODESIGN_IDENTITY` the
application is signed ad hoc; with `NOTARY_PROFILE` (a notarytool keychain profile), or
`NOTARY_KEY`, `NOTARY_KEY_ID` and `NOTARY_ISSUER`, it's notarized too.

The workflow needs these GitHub Actions secrets:

- `DEVELOPER_ID_CERTIFICATE_BASE64`: the Developer ID Application certificate and its private
  key, exported from Keychain Access as a `.p12` and base64-encoded.
- `DEVELOPER_ID_CERTIFICATE_PASSWORD`: the password of that `.p12`.
- `APPLE_NOTARY_KEY_BASE64`: an App Store Connect API key (`AuthKey_<id>.p8`), base64-encoded.
- `APPLE_NOTARY_KEY_ID`: that key's ID.
- `APPLE_NOTARY_ISSUER_ID`: the App Store Connect issuer ID.

### The spelling helper and the Finnish dictionary

These are released apart from the application, by hand, and only when they change:

1. Commit and push the helper's source first: the helper's source notice names the commit
   that is checked out when it's built. Then build both archives, the helper signed with the
   Developer ID (and notarized, with the same notary variables as above):

   ```sh
   CODESIGN_IDENTITY="Developer ID Application: Hannu Leinonen (R8LTCU48YM)" \
       app/scripts/spelling-release.sh target/spell-work target/spell-release
   ```

   It prints each archive's SHA-256 and size. The Windows helper
   (`scanman-spell-1-windows-x64.tar.gz`, unsigned) is built by the Windows workflow from the
   pushed commit (`app/scripts/spelling-release-windows.sh`, on Linux with MinGW-w64): take
   it from that run's artifact `scanman-spell-windows`, and its SHA-256 and size from the end
   of the "Build helper" step's log.
2. Put them in `HELPER` and the Finnish `DICTIONARIES` entry in
   `crates/scanman-ocr/src/spelling.rs` and commit. A new helper or dictionary gets a new
   release tag (`spell-helper-2`…), so the files an older version of the application
   downloads never change.
3. Create the releases as **pre-releases**:

   ```sh
   gh release create spell-helper-1 --prerelease --title "Spelling helper 1" \
       target/spell-release/scanman-spell-1-macos-universal.tar.gz \
       scanman-spell-1-windows-x64.tar.gz
   gh release create spell-data-1 --prerelease --title "Finnish dictionary (Voikko) 2.5" \
       target/spell-release/voikko-fi-2.5.tar.gz
   ```

   They must be pre-releases, so that the repository's latest release stays the
   application's own: that's what the release page and anyone following the latest release
   see. (The cask's `livecheck` also looks only at `v` tags.)

## Third-party software

Scanman contains Tesseract, Leptonica, Typst, Tauri and many other open-source parts.
**About Scanman** lists them, and **Show All License Texts** there opens
`THIRD-PARTY-NOTICES.txt` from the application's resources: every part's license texts and
copyright notices, written by `app/scripts/notices.mjs` when the application is built.

## License

MIT. See [LICENSE](LICENSE).
