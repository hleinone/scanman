//! Reading the generated test pages (`fixtures/make_fixtures.py`) with real Tesseract models.
//!
//! The models aren't in the repository. Fetch them once with
//!
//!     cargo run -p scanman-ocr --bin scanman-tessdata -- bundled target/tessdata/bundled
//!     cargo run -p scanman-ocr --bin scanman-tessdata -- download target/tessdata/downloads fin eng swe
//!
//! (`download` fetches each language's Tesseract model and its lingua detection data.)
//!
//! Without them these tests say so and pass.

use std::path::{Path, PathBuf};

use image::{GrayImage, Luma};
use scanman_core::TextLanguage;
use scanman_ocr::{ModelStore, Ocr, OcrError, Tesseract};

/// lingua reads detection data from one folder for the whole process, so the tests that
/// detect take turns.
static DETECTING: std::sync::Mutex<()> = std::sync::Mutex::new(());

fn tessdata() -> Option<(PathBuf, PathBuf)> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../target/tessdata");
    let (downloads, bundled) = (root.join("downloads"), root.join("bundled"));
    let ok = ["fin", "eng", "swe"].iter().all(|c| downloads.join(format!("{c}.traineddata")).is_file())
        && ["fi", "en", "sv"].iter().all(|f| downloads.join("lingua").join(f).join("ngrams.fst").is_file())
        && bundled.join("osd.traineddata").is_file()
        && bundled.join("Latin.traineddata").is_file();
    if !ok {
        eprintln!("no models in {}: skipped (see this file's comment)", root.display());
    }
    ok.then_some((downloads, bundled))
}

fn page(lang: &str) -> GrayImage {
    let path = Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("tests/fixtures/page-{lang}.png"));
    scanman_image::load(&path).unwrap().to_luma8()
}

fn tag(s: &str) -> TextLanguage {
    TextLanguage::parse(s).unwrap()
}

/// Character error rate of `found` against `truth`, ignoring line breaks.
fn cer(found: &str, truth: &str) -> f64 {
    let a: Vec<char> = found.split_whitespace().collect::<Vec<_>>().join(" ").chars().collect();
    let b: Vec<char> = truth.split_whitespace().collect::<Vec<_>>().join(" ").chars().collect();
    let mut row: Vec<usize> = (0..=b.len()).collect();
    for i in 1..=a.len() {
        let mut prev = row[0];
        row[0] = i;
        for j in 1..=b.len() {
            let cur = row[j];
            row[j] = (prev + usize::from(a[i - 1] != b[j - 1])).min(row[j] + 1).min(row[j - 1] + 1);
            prev = cur;
        }
    }
    row[b.len()] as f64 / b.len().max(1) as f64
}

const FIRST_FI: &str = "Kokous pidettiin kylätalolla tiistaina kello kuusi illalla.";

#[test]
fn a_finnish_page_is_read_with_boxes_from_the_top_left() {
    let Some((downloads, bundled)) = tessdata() else { return };
    let ocr = Tesseract::new(ModelStore::new(downloads, Some(bundled)));
    let reading = ocr.read(&page("fi"), Some(300.0), &tag("fi-FI")).unwrap();
    assert_eq!(reading.lines.len(), 8, "{:#?}", reading.lines);
    assert_eq!(reading.detected, None);
    let first = &reading.lines[0];
    assert!(cer(&first.text, FIRST_FI) < 0.03, "{:?}", first.text);
    // Drawn at y = 220 px of 1500, x = 240 px of 2480.
    assert!((first.bbox.y - 220.0 / 1500.0).abs() < 0.02, "{:?}", first.bbox);
    assert!((first.bbox.x - 240.0 / 2480.0).abs() < 0.01, "{:?}", first.bbox);
    assert!(reading.lines.windows(2).all(|w| w[0].bbox.y < w[1].bbox.y), "top to bottom");
    assert!(reading.lines.iter().all(|l| l.confidence > 0.8 && l.confidence <= 1.0));
}

#[test]
fn the_language_is_detected_then_read() {
    let Some((downloads, bundled)) = tessdata() else { return };
    let _turn = DETECTING.lock().unwrap_or_else(|e| e.into_inner());
    let ocr = Tesseract::new(ModelStore::new(downloads, Some(bundled)));
    for lang in ["fi", "en", "sv"] {
        let reading = ocr.read(&page(lang), Some(300.0), &TextLanguage::detect()).unwrap();
        assert_eq!(reading.detected, Some(tag(lang)), "{lang}");
        assert_eq!(reading.lines.len(), 8, "{lang}");
    }
    let reading = ocr.read(&page("fi"), Some(300.0), &TextLanguage::detect()).unwrap();
    assert!(cer(&reading.lines[0].text, FIRST_FI) < 0.03, "{:?}", reading.lines[0].text);
}

#[test]
fn detection_chooses_among_the_downloaded_languages() {
    let Some((downloads, bundled)) = tessdata() else { return };
    let _turn = DETECTING.lock().unwrap_or_else(|e| e.into_inner());
    let dir = tempfile::tempdir().unwrap();
    let ocr = Tesseract::new(ModelStore::new(dir.path().to_owned(), Some(bundled)));
    let nothing = ocr.read(&page("fi"), Some(300.0), &TextLanguage::detect());
    assert_eq!(nothing, Err(OcrError::NoDetectionLanguages));
    // Only English and Swedish: a Finnish page can't come out as Finnish.
    for (code, folder) in [("eng", "en"), ("swe", "sv")] {
        std::fs::copy(downloads.join(format!("{code}.traineddata")), dir.path().join(format!("{code}.traineddata")))
            .unwrap();
        let to = dir.path().join("lingua").join(folder);
        std::fs::create_dir_all(&to).unwrap();
        for f in scanman_ocr::models::DETECTION_FILES {
            std::fs::copy(downloads.join("lingua").join(folder).join(f), to.join(f)).unwrap();
        }
    }
    let reading = ocr.read(&page("sv"), Some(300.0), &TextLanguage::detect()).unwrap();
    assert_eq!(reading.detected, Some(tag("sv")));
    let reading = ocr.read(&page("fi"), Some(300.0), &TextLanguage::detect()).unwrap();
    assert_ne!(reading.detected, Some(tag("fi")));
}

#[test]
fn a_blank_page_and_a_dark_scanner_edge_give_no_lines() {
    let Some((downloads, bundled)) = tessdata() else { return };
    let ocr = Tesseract::new(ModelStore::new(downloads, Some(bundled)));
    let mut blank = GrayImage::from_pixel(1240, 1754, Luma([250]));
    assert!(ocr.read(&blank, Some(150.0), &tag("fi")).unwrap().lines.is_empty());
    // The lid's shadow along one edge, and a ruled line.
    for y in 0..1754 {
        for x in 0..14 {
            blank.put_pixel(x, y, Luma([40]));
        }
    }
    for x in 200..1000 {
        blank.put_pixel(x, 800, Luma([30]));
        blank.put_pixel(x, 801, Luma([30]));
    }
    let lines = ocr.read(&blank, Some(150.0), &tag("fi")).unwrap().lines;
    assert!(lines.is_empty(), "{lines:#?}");
}

/// Mean line confidence on worse and worse copies of the Finnish page, to place the page
/// check's "hard to read" threshold (printed with `--nocapture`).
#[test]
fn confidence_falls_with_the_copy_quality() {
    let Some((downloads, bundled)) = tessdata() else { return };
    let ocr = Tesseract::new(ModelStore::new(downloads, Some(bundled)));
    let clean = page("fi");
    let faded = GrayImage::from_fn(clean.width(), clean.height(), |x, y| {
        let p = clean.get_pixel(x, y)[0] as f64;
        Luma([(150.0 + p * 0.3) as u8])
    });
    let noisy = |amount: u32| {
        GrayImage::from_fn(clean.width(), clean.height(), |x, y| {
            // Deterministic speckle.
            let h = (x.wrapping_mul(73_856_093) ^ y.wrapping_mul(19_349_663)) % 1000;
            let p = clean.get_pixel(x, y)[0];
            Luma([if h < amount { 255 - p } else { p }])
        })
    };
    let low_res = {
        let small = image::imageops::resize(
            &clean,
            clean.width() / 4,
            clean.height() / 4,
            image::imageops::FilterType::Triangle,
        );
        image::imageops::resize(&small, clean.width(), clean.height(), image::imageops::FilterType::Nearest)
    };
    let threshold = |image: &GrayImage, level: u8| {
        GrayImage::from_fn(image.width(), image.height(), |x, y| {
            Luma([if image.get_pixel(x, y)[0] < level { 0 } else { 255 }])
        })
    };
    let blurred = |sigma: f32| image::imageops::blur(&clean, sigma);
    let cases: Vec<(&str, GrayImage)> = vec![
        ("clean", clean.clone()),
        ("blurred", blurred(2.0)),
        ("faded", faded),
        ("speckled 0.5 %", noisy(5)),
        ("speckled 2 %", noisy(20)),
        ("very blurred", blurred(4.0)),
        ("75 dpi", low_res),
        ("thin copy", threshold(&blurred(3.0), 70)),
        ("thinner copy", threshold(&blurred(3.5), 45)),
        ("broken copy", threshold(&noisy(30), 60)),
        ("smudged copy", threshold(&blurred(4.0), 215)),
        ("blotted copy", threshold(&blurred(6.0), 225)),
        ("blurred 8", blurred(8.0)),
        ("speckled 25 %", noisy(250)),
    ];
    let mut means = Vec::new();
    for (name, image) in &cases {
        let lines = ocr.read(image, Some(300.0), &tag("fi")).unwrap().lines;
        let mean = lines.iter().map(|l| l.confidence).sum::<f64>() / lines.len().max(1) as f64;
        let text = lines.iter().map(|l| l.text.as_str()).collect::<Vec<_>>().join(" ");
        let truth = include_str!("fixtures/page-fi.txt");
        println!("{name:>14}: {} lines, mean confidence {mean:.2}, CER {:.3}", lines.len(), cer(&text, truth));
        means.push(mean);
    }
    assert!(means[0] > 0.85, "clean print reads with high confidence");
}

/// Bold, italic and underlined words on the emphasis test page, found from Tesseract's word
/// boxes and the pixels (`scanman_image::emphasis`), on the page as drawn and on a worse copy.
#[test]
fn emphasis_is_marked_from_the_word_boxes() {
    let Some((downloads, bundled)) = tessdata() else { return };
    let ocr = Tesseract::new(ModelStore::new(downloads, Some(bundled)));
    let truth: Vec<&str> = include_str!("fixtures/page-emphasis.md").lines().collect();
    let clean = page("emphasis");
    let worse = {
        let small = image::imageops::resize(
            &clean,
            clean.width() * 2 / 3,
            clean.height() * 2 / 3,
            image::imageops::FilterType::Triangle,
        );
        let blurred = image::imageops::blur(&small, 0.8);
        GrayImage::from_fn(blurred.width(), blurred.height(), |x, y| {
            Luma([(70.0 + blurred.get_pixel(x, y)[0] as f64 * 0.65) as u8])
        })
    };
    for (name, image, dpi) in [("clean", &clean, 300.0), ("worse", &worse, 200.0)] {
        let mut reading = ocr.read(image, Some(dpi), &tag("fi")).unwrap();
        assert_eq!(reading.words.len(), reading.lines.len());
        let gray = scanman_image::grayscale(
            &image::DynamicImage::ImageLuma8(image.clone()),
            scanman_image::emphasis::STYLE_SIDE,
        );
        scanman_image::emphasis::measure(&gray, &mut reading.lines, &reading.words, true);
        let found: Vec<&str> = reading.lines.iter().map(|l| l.marked_text()).collect();
        for (f, t) in found.iter().zip(&truth) {
            println!("{name}: {}{f}", if f == t { "  " } else { "✗ " });
        }
        // Each word's marks (bold, italic, underlined), as the Markdown says at its first letter.
        let marks = |text: &str| {
            let (mut out, mut b, mut i, mut u, mut at_word) = (Vec::new(), false, false, false, true);
            let mut rest = text;
            while let Some(c) = rest.chars().next() {
                if let Some(r) = rest.strip_prefix("**") {
                    b = !b;
                    rest = r;
                } else if let Some(r) = rest.strip_prefix('*') {
                    i = !i;
                    rest = r;
                } else if let Some(r) = rest.strip_prefix("<u>") {
                    u = true;
                    rest = r;
                } else if let Some(r) = rest.strip_prefix("</u>") {
                    u = false;
                    rest = r;
                } else {
                    if c.is_alphanumeric() && at_word {
                        out.push((b, i, u));
                        at_word = false;
                    }
                    at_word |= c == ' ';
                    rest = &rest[c.len_utf8()..];
                }
            }
            out
        };
        let (mut right, mut missed, mut wrong) = (0, 0, 0);
        for (f, t) in found.iter().zip(&truth) {
            for (a, b) in marks(f).iter().zip(marks(t)) {
                match (*a == b, b != (false, false, false)) {
                    (true, true) => right += 1,
                    (false, true) => missed += 1,
                    (false, false) => wrong += 1,
                    _ => {}
                }
            }
        }
        println!("{name}: {right} marked words right, {missed} missed, {wrong} marked wrongly");
        assert_eq!(wrong, 0, "{name}: nothing marked that isn't");
        if name == "worse" {
            assert!(missed <= 1, "{name}: {found:#?}");
            continue;
        }
        assert_eq!(found, truth, "{name}");
    }
}
