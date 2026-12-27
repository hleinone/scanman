//! Reading and writing page image files.

use std::fs::File;
use std::io::{BufReader, BufWriter, Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};

use image::{DynamicImage, ImageDecoder, ImageReader};

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{}: {source}", path.display())]
    Io { path: PathBuf, source: std::io::Error },
    #[error("{}: couldn't read the image: {source}", path.display())]
    Decode { path: PathBuf, source: image::ImageError },
    #[error("{}: couldn't write the image: {message}", path.display())]
    Encode { path: PathBuf, message: String },
    #[error("{}: couldn't read the PDF: {message}", path.display())]
    Pdf { path: PathBuf, message: String },
}

pub type Result<T, E = Error> = std::result::Result<T, E>;

impl From<Error> for std::io::Error {
    fn from(e: Error) -> Self {
        match e {
            Error::Io { source, .. } => source,
            other => std::io::Error::other(other.to_string()),
        }
    }
}

fn io(path: &Path) -> impl FnOnce(std::io::Error) -> Error + '_ {
    move |source| Error::Io { path: path.to_owned(), source }
}

/// The image upright: a file with an EXIF orientation (photos, some imported scans) is turned
/// the way viewers show it, so OCR boxes and the page check match what the user sees.
pub fn load(path: &Path) -> Result<DynamicImage> {
    let decode = |source| Error::Decode { path: path.to_owned(), source };
    let reader = ImageReader::open(path).map_err(io(path))?.with_guessed_format().map_err(io(path))?;
    let mut decoder = reader.into_decoder().map_err(decode)?;
    let orientation = decoder.orientation().map_err(decode)?;
    let mut image = DynamicImage::from_decoder(decoder).map_err(decode)?;
    image.apply_orientation(orientation);
    Ok(image)
}

/// The upright image's width and height in pixels, read from the file's header.
pub fn dimensions(path: &Path) -> Result<(u32, u32)> {
    let decode = |source| Error::Decode { path: path.to_owned(), source };
    let reader = ImageReader::open(path).map_err(io(path))?.with_guessed_format().map_err(io(path))?;
    let mut decoder = reader.into_decoder().map_err(decode)?;
    let orientation = decoder.orientation().map_err(decode)?;
    let (w, h) = image::ImageDecoder::dimensions(&decoder);
    use image::metadata::Orientation::*;
    Ok(match orientation {
        Rotate90 | Rotate270 | Rotate90FlipH | Rotate270FlipH => (h, w),
        _ => (w, h),
    })
}

/// Dots per inch stored in the file (PNG `pHYs`, JPEG JFIF or EXIF, TIFF tags), if any.
pub fn dpi(path: &Path) -> Option<f64> {
    let mut file = BufReader::new(File::open(path).ok()?);
    let mut magic = [0u8; 8];
    file.read_exact(&mut magic).ok()?;
    file.seek(SeekFrom::Start(0)).ok()?;
    if magic == *b"\x89PNG\r\n\x1a\n" {
        let decoder = png::Decoder::new(file);
        let reader = decoder.read_info().ok()?;
        let dims = reader.info().pixel_dims?;
        return (dims.unit == png::Unit::Meter && dims.xppu > 0)
            .then(|| (dims.xppu as f64 * 0.0254 * 10.0).round() / 10.0);
    }
    if magic[..2] == [0xff, 0xd8]
        && let Some(d) = jfif_dpi(&mut file)
    {
        return Some(d);
    }
    file.seek(SeekFrom::Start(0)).ok()?;
    exif_dpi(&mut file)
}

/// The density in a JPEG's JFIF header (APP0), when it's given in dots per inch or cm.
fn jfif_dpi(file: &mut (impl Read + Seek)) -> Option<f64> {
    let mut head = [0u8; 18];
    file.read_exact(&mut head).ok()?;
    file.seek(SeekFrom::Start(0)).ok()?;
    if head[2..4] != [0xff, 0xe0] || &head[6..11] != b"JFIF\0" {
        return None;
    }
    let x = u16::from_be_bytes([head[14], head[15]]) as f64;
    match head[13] {
        1 if x > 1.0 => Some(x),
        2 if x > 1.0 => Some((x * 2.54 * 10.0).round() / 10.0),
        _ => None,
    }
}

fn exif_dpi(file: &mut (impl std::io::BufRead + Seek)) -> Option<f64> {
    let exif = exif::Reader::new().read_from_container(file).ok()?;
    let x = exif.get_field(exif::Tag::XResolution, exif::In::PRIMARY)?;
    let exif::Value::Rational(r) = &x.value else { return None };
    let value = r.first()?.to_f64();
    let unit =
        exif.get_field(exif::Tag::ResolutionUnit, exif::In::PRIMARY).and_then(|f| f.value.get_uint(0)).unwrap_or(2);
    match unit {
        2 if value > 1.0 => Some(value),
        3 if value > 1.0 => Some((value * 2.54 * 10.0).round() / 10.0),
        _ => None,
    }
}

/// Writes `image` as a PNG, with its resolution when known. 8- and 16-bit grey and colour
/// are written as they are; anything else as 8-bit RGBA.
pub fn write_png(image: &DynamicImage, path: &Path, dpi: Option<f64>) -> Result<()> {
    let encode = |message: String| Error::Encode { path: path.to_owned(), message };
    let file = File::create(path).map_err(io(path))?;
    let (w, h) = (image.width(), image.height());
    let mut encoder = png::Encoder::new(BufWriter::new(file), w, h);
    let converted;
    let (color, depth, bytes): (png::ColorType, png::BitDepth, std::borrow::Cow<[u8]>) = match image {
        DynamicImage::ImageLuma8(i) => (png::ColorType::Grayscale, png::BitDepth::Eight, i.as_raw().into()),
        DynamicImage::ImageLumaA8(i) => (png::ColorType::GrayscaleAlpha, png::BitDepth::Eight, i.as_raw().into()),
        DynamicImage::ImageRgb8(i) => (png::ColorType::Rgb, png::BitDepth::Eight, i.as_raw().into()),
        DynamicImage::ImageRgba8(i) => (png::ColorType::Rgba, png::BitDepth::Eight, i.as_raw().into()),
        DynamicImage::ImageLuma16(i) => (png::ColorType::Grayscale, png::BitDepth::Sixteen, be16(i.as_raw()).into()),
        DynamicImage::ImageRgb16(i) => (png::ColorType::Rgb, png::BitDepth::Sixteen, be16(i.as_raw()).into()),
        DynamicImage::ImageRgba16(i) => (png::ColorType::Rgba, png::BitDepth::Sixteen, be16(i.as_raw()).into()),
        other => {
            converted = other.to_rgba8();
            (png::ColorType::Rgba, png::BitDepth::Eight, converted.as_raw().as_slice().into())
        }
    };
    encoder.set_color(color);
    encoder.set_depth(depth);
    if let Some(dpi) = dpi.filter(|d| *d > 0.0) {
        let ppm = (dpi / 0.0254).round() as u32;
        encoder.set_pixel_dims(Some(png::PixelDimensions { xppu: ppm, yppu: ppm, unit: png::Unit::Meter }));
    }
    let mut writer = encoder.write_header().map_err(|e| encode(e.to_string()))?;
    writer.write_image_data(&bytes).map_err(|e| encode(e.to_string()))?;
    writer.finish().map_err(|e| encode(e.to_string()))
}

fn be16(samples: &[u16]) -> Vec<u8> {
    samples.iter().flat_map(|s| s.to_be_bytes()).collect()
}

/// Turns the image at `from` a quarter turn and writes it to `to` as a PNG with the same
/// resolution. Fits `DocumentSet::rotate`.
pub fn rotate_file(from: &Path, to: &Path, clockwise: bool) -> Result<()> {
    let image = load(from)?;
    let turned = if clockwise { image.rotate90() } else { image.rotate270() };
    write_png(&turned, to, dpi(from))
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{GrayImage, Luma, Rgb, RgbImage};

    #[test]
    fn a_quarter_turn_keeps_the_resolution_and_turns_the_pixels() {
        let dir = tempfile::tempdir().unwrap();
        let from = dir.path().join("a.png");
        let to = dir.path().join("b.png");
        // 3 × 2, a dark pixel at the top-left corner.
        let mut image = GrayImage::from_pixel(3, 2, Luma([255]));
        image.put_pixel(0, 0, Luma([0]));
        write_png(&DynamicImage::ImageLuma8(image), &from, Some(300.0)).unwrap();
        assert_eq!(dpi(&from), Some(300.0));

        rotate_file(&from, &to, true).unwrap();
        let turned = load(&to).unwrap();
        assert_eq!((turned.width(), turned.height()), (2, 3));
        assert!(matches!(turned, DynamicImage::ImageLuma8(_)), "grey stays grey");
        // Clockwise: the top-left corner goes to the top-right.
        assert_eq!(turned.to_luma8().get_pixel(1, 0)[0], 0);
        assert_eq!(dpi(&to), Some(300.0));

        rotate_file(&to, &from, false).unwrap();
        assert_eq!(load(&from).unwrap().to_luma8().get_pixel(0, 0)[0], 0, "and back");
    }

    #[test]
    fn colour_and_jpeg_and_tiff_load() {
        let dir = tempfile::tempdir().unwrap();
        let rgb = DynamicImage::ImageRgb8(RgbImage::from_pixel(4, 5, Rgb([200, 10, 10])));
        for name in ["c.jpg", "c.tif"] {
            let path = dir.path().join(name);
            rgb.save(&path).unwrap();
            let back = load(&path).unwrap();
            assert_eq!((back.width(), back.height()), (4, 5), "{name}");
        }
        assert_eq!(dpi(&dir.path().join("none.png")), None);
        let png = dir.path().join("c.png");
        write_png(&rgb, &png, None).unwrap();
        assert_eq!(dpi(&png), None);
        assert!(load(&dir.path().join("missing.png")).is_err());
    }

    #[test]
    fn jfif_density_is_read() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("d.jpg");
        let mut bytes = Vec::new();
        image::codecs::jpeg::JpegEncoder::new(&mut bytes)
            .encode_image(&DynamicImage::ImageLuma8(GrayImage::from_pixel(8, 8, Luma([128]))))
            .unwrap();
        // The encoder writes a JFIF header; set its density to 600 dpi.
        assert_eq!(&bytes[6..11], b"JFIF\0");
        bytes[13] = 1;
        bytes[14..16].copy_from_slice(&600u16.to_be_bytes());
        std::fs::write(&path, bytes).unwrap();
        assert_eq!(dpi(&path), Some(600.0));
    }
}
