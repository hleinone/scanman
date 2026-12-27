# Licence texts for the third-party notices

`app/scripts/notices.mjs` writes `target/notices/THIRD-PARTY-NOTICES.txt` (a resource of the
bundle, opened from About) from the crates' and packages' own licence files and these:

- `tesseract-LICENSE.txt`: Tesseract 5.5.5's `LICENSE`.
- `leptonica-license.txt`: Leptonica 1.87.0's `leptonica-license.txt`.
- `spdx/<id>.txt`: standard licence texts from
  [spdx/license-list-data](https://github.com/spdx/license-list-data) v3.27.0 (Apache-2.0 is
  Tesseract's copy), used only for a crate or package that ships no licence file of its own.
  The generator stops and names the id when one it needs is missing.

The fonts' texts are `crates/scanman-export/fonts/LICENSE-*.txt`, Lucide's is
`app/src/lib/lucideLicense.ts`, the Foxit fonts' comes with the crate hayro-interpret, lingua's is `vendor/lingua/LICENSE`.
