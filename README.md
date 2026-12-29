<p align="center">
  <img src="design/AppIcon-1024.png" width="128" alt="Scanman icon">
</p>

# Scanman

A desktop application for digitizing printed and handwritten documents with a flatbed
scanner: scan the pages, read their text and export each document as a PDF, Markdown or a web
page. For handwriting, Scanman can optionally have Anthropic's Claude read the pages, which
makes hard-to-read text much easier to get right.

Scanman runs on macOS (Apple silicon and Intel) and 64-bit Windows. It scans with macOS's
Image Capture or Windows' WIA, so any scanner that works with them works with Scanman.

## Install

### macOS

Install Scanman with [Homebrew](https://brew.sh):

```sh
brew install --cask hleinone/tap/scanman
```

It needs macOS 11 Big Sur or later. Releases are signed with a Developer ID and notarized by
Apple.

### Windows

Download `Scanman_<version>_x64-setup.exe` from the
[latest release](https://github.com/hleinone/scanman/releases/latest) and run it. The installer isn't signed,
so Windows SmartScreen asks before running it (More info, Run anyway).

### Updates

Scanman tells you when there's a new version and, when you choose Update, downloads it,
checks its signature, installs it and starts again. You can also look for one with Check for
Updates… (in the Scanman menu on macOS, Help on Windows). By itself it looks at most once a
day, which can be turned off in Settings. On macOS `brew upgrade --cask scanman` works as
well.

Versions up to 0.5.0 don't have this: update them once with Homebrew, or with the installer
on Windows.

## Features

Scanman keeps each document in a folder of its own, with its pages in order. It scans pages
or imports images and the pages of PDF files, and checks that each page was captured whole and straight, warning when
part of it may be cut off.

It reads the text of printed pages on your own computer, in 40 languages. For handwriting, an
optional AI assist with Anthropic's Claude can read the pages again and help fill in the words
it couldn't make out.

You can correct the whole document's text in one place, next to the scans, and keep the
pictures in it. Scanman then exports the document as a searchable PDF of the scans, a newly
typeset PDF, Markdown or a web page.

To let someone else go on editing a document, export it as a Scanman document (see Letting someone
else edit a document).

The user interface is in English, Finnish, German, French, Spanish and Swedish.

Nothing leaves your computer except the downloads of language packs, the question to GitHub
whether there's a new version (which can be turned off) and, only when you use
AI assist, the page image or document text sent to Anthropic's API with your own API key,
kept in the system's keychain or credential store.

## How it's kept on disk

```
~/Documents/Scanman/
  Letters 1950/
    scanman.json    the pages in order, their check results, texts and image areas, the
                    document text and its details
    pages/          one image per page
```

On Windows the library is `Documents\Scanman` in your user folder.

Language packs are kept in the `tessdata` folder of Scanman's application data, and settings
in the application data itself: `~/Library/Application Support/me.hleinone.Scanman` on macOS,
`%APPDATA%\me.hleinone.Scanman` on Windows.

## Letting someone else edit a document

Export… with Scanman Document chosen writes the document as one `.scanman` file, with its scans,
texts, page areas and details. The other person adds it to their library with File > Import
Document…, by double-clicking it or by dragging it onto Scanman's window, on macOS or Windows alike.

When they've edited it, they export it back the same way. Scanman knows the document and asks
whether the version in the file replaces yours, which then goes to the Trash, or is kept as a
document of its own. It doesn't merge two people's changes, so edit in turns.

The file is a ZIP of the document's folder, about as big as the scans. Language packs, learned words
and the Claude API key aren't in it.

## Languages

Text recognition offers Afrikaans, Albanian, Azerbaijani, Basque, Bosnian, Catalan, Croatian,
Czech, Danish, Dutch, English, Esperanto, Estonian, Filipino, Finnish, French, German,
Hungarian, Icelandic, Indonesian, Irish, Italian, Latin, Latvian, Lithuanian, Malay, Maori,
Norwegian, Polish, Portuguese, Romanian, Slovak, Slovenian, Spanish, Swahili, Swedish,
Turkish, Vietnamese, Welsh and Yoruba: every Latin-script language that both Tesseract's
`tessdata_best` models and the [Lingua](https://github.com/pemistahl/lingua-rs) language
detector have. Languages in other scripts would need detection models of those scripts in
the application too, so they aren't offered.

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

## Development

Scanman is written in Rust, with a [Tauri](https://tauri.app) window made with Svelte and
TypeScript and a CodeMirror text editor. Text recognition is
[Tesseract](https://github.com/tesseract-ocr/tesseract), built in statically; language
detection is [Lingua](https://github.com/pemistahl/lingua-rs); the PDF of the document text is
typeset with [Typst](https://typst.app). On macOS it scans through ImageCaptureCore, on
Windows through WIA. Finnish spell checking is Voikko, run in a helper program of its own
(see Languages).

The code is a Cargo workspace: `crates/` holds the application's parts (documents and the
library, images, text recognition, scanning, export, AI assist, the spelling helper), `app/`
the Tauri window and `locales/` its translations.

### Building on macOS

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

### Building on Windows

The Windows installer is built by the Windows workflow (`.github/workflows/windows.yml`) on a
`windows-2025` runner: it runs the tests and `tauri build`, and cross-builds the spelling
helper on Linux with MinGW-w64.

### Tests

```sh
cargo test --workspace
cargo clippy --workspace --all-targets
(cd app && npm run check)
```

`npm run check` type-checks the window, checks that every translation in `locales/`
has the same messages as `locales/en.ftl` (`app/scripts/check-locales.mjs`), and runs its tests.

### Icon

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
   `Scanman_<version>_x64-setup.exe`, and that file's sha256 to the same release. Last it signs
   both for updates and attaches `Scanman-<version>.app.tar.gz` and `latest.json`
   (`scripts/update-manifest.mjs`), from which installed copies learn of the new version. If a
   job fails, they aren't told: run the failed jobs again.
4. Put those values in `Casks/scanman.rb` in
   [hleinone/homebrew-tap](https://github.com/hleinone/homebrew-tap) (`docs/homebrew-cask.rb`
   is the cask for this application, to copy there), then check with
   `brew audit --cask hleinone/tap/scanman` and `brew install --cask hleinone/tap/scanman`.
5. Run the workflow "Try update on Windows" (`gh workflow run try-update.yml -f from=0.6.0`):
   it installs an older version on Windows and updates it to the new one from inside Scanman.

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
- `TAURI_SIGNING_PRIVATE_KEY`: the private key updates are signed with (`npx tauri signer
  generate`), whose public key is `plugins.updater.pubkey` in `tauri.conf.json`.
- `TAURI_SIGNING_PRIVATE_KEY_PASSWORD`: its password.

Keep a copy of the updates' key and its password somewhere safe. Installed copies only accept
updates signed with it: if it's lost, everyone has to install the next version by hand.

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
