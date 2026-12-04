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
