//! A scanner that isn't there: it "scans" made-up pages (the OCR tests' generated text pages
//! laid on an A4 sheet). For tests, and for trying the application without a scanner
//! (`SCANMAN_FAKE_SCANNER=1`).

use std::sync::mpsc::Sender;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use image::{DynamicImage, GrayImage, Luma, Rgb, RgbImage, imageops};

use crate::{
    CancelToken, Capabilities, ColorMode, DeviceEvent, DeviceId, DeviceInfo, Result, ScanError, ScanOptions,
    ScanSession, ScannedImage, ScannerBackend, Transport, nearest_resolution,
};

const PAGES: [&[u8]; 3] = [
    include_bytes!("../../scanman-ocr/tests/fixtures/page-fi.png"),
    include_bytes!("../../scanman-ocr/tests/fixtures/page-en.png"),
    include_bytes!("../../scanman-ocr/tests/fixtures/page-sv.png"),
];
const RESOLUTIONS: [u32; 5] = [75, 150, 300, 600, 1200];

#[derive(Debug, Default)]
struct State {
    devices: Vec<DeviceInfo>,
    watchers: Vec<Sender<DeviceEvent>>,
    fail_next: Option<ScanError>,
    scans: usize,
}

#[derive(Debug, Clone)]
pub struct FakeBackend {
    state: Arc<Mutex<State>>,
    /// How long a scan takes.
    pub duration: Duration,
}

impl Default for FakeBackend {
    /// One fake scanner, scans taking a second and a half.
    fn default() -> Self {
        let backend = Self::without_devices();
        backend.add_device(Self::device());
        Self { duration: Duration::from_millis(1500), ..backend }
    }
}

impl FakeBackend {
    pub fn without_devices() -> Self {
        Self { state: Arc::default(), duration: Duration::ZERO }
    }

    /// One scanner, scanning at once.
    pub fn instant() -> Self {
        Self { duration: Duration::ZERO, ..Self::default() }
    }

    pub fn device() -> DeviceInfo {
        DeviceInfo { id: DeviceId("fake".into()), name: "Fake Scanner".into(), transport: Transport::Usb }
    }

    pub fn add_device(&self, device: DeviceInfo) {
        let mut state = self.state.lock().unwrap();
        state.watchers.retain(|w| w.send(DeviceEvent::Added(device.clone())).is_ok());
        state.devices.push(device);
    }

    pub fn remove_device(&self, id: &DeviceId) {
        let mut state = self.state.lock().unwrap();
        state.devices.retain(|d| &d.id != id);
        state.watchers.retain(|w| w.send(DeviceEvent::Removed(id.clone())).is_ok());
    }

    /// The next scan fails with `error`.
    pub fn fail_next(&self, error: ScanError) {
        self.state.lock().unwrap().fail_next = Some(error);
    }

    pub fn scans(&self) -> usize {
        self.state.lock().unwrap().scans
    }
}

impl ScannerBackend for FakeBackend {
    fn devices(&self) -> Vec<DeviceInfo> {
        self.state.lock().unwrap().devices.clone()
    }

    fn open(&self, id: &DeviceId) -> Result<Box<dyn ScanSession>> {
        let device = self.devices().into_iter().find(|d| &d.id == id).ok_or(ScanError::NoScanner)?;
        Ok(Box::new(FakeSession { backend: self.clone(), device }))
    }

    fn watch(&self, tx: Sender<DeviceEvent>) {
        self.state.lock().unwrap().watchers.push(tx);
    }
}

struct FakeSession {
    backend: FakeBackend,
    device: DeviceInfo,
}

impl ScanSession for FakeSession {
    fn device(&self) -> &DeviceInfo {
        &self.device
    }

    fn capabilities(&self) -> Result<Capabilities> {
        Ok(Capabilities { resolutions: RESOLUTIONS.to_vec(), bed_mm: (216.0, 297.0) })
    }

    fn scan(
        &mut self,
        options: &ScanOptions,
        progress: &mut dyn FnMut(f64),
        cancel: &CancelToken,
    ) -> Result<ScannedImage> {
        let steps = 10;
        for step in 0..steps {
            if cancel.is_cancelled() {
                return Err(ScanError::Cancelled);
            }
            if !self.backend.devices().iter().any(|d| d.id == self.device.id) {
                return Err(ScanError::Disconnected);
            }
            progress(step as f64 / steps as f64);
            std::thread::sleep(self.backend.duration / steps);
        }
        let n = {
            let mut state = self.backend.state.lock().unwrap();
            if let Some(error) = state.fail_next.take() {
                return Err(error);
            }
            state.scans += 1;
            state.scans - 1
        };
        progress(1.0);
        let dpi = nearest_resolution(&RESOLUTIONS, options.dpi).unwrap_or(300);
        let page = made_up_page(n, dpi, options.color);
        let folder = std::env::temp_dir().join("scanman-fake-scans");
        std::fs::create_dir_all(&folder).map_err(|e| ScanError::Failed(e.to_string()))?;
        let path = folder.join(format!("{}.png", uuid::Uuid::new_v4()));
        scanman_image::write_png(&page, &path, Some(dpi as f64)).map_err(|e| ScanError::Failed(e.to_string()))?;
        Ok(ScannedImage { path, dpi })
    }
}

/// Page `n` of the made-up pages: an A4 sheet on the (slightly larger, white) glass with one
/// of the test texts near its top.
pub fn made_up_page(n: usize, dpi: u32, color: ColorMode) -> DynamicImage {
    let text = image::load_from_memory(PAGES[n % PAGES.len()]).expect("fixture").to_luma8();
    let scale = dpi as f64 / 300.0;
    let px = |mm: f64| (mm / 25.4 * dpi as f64).round() as u32;
    let mut sheet = GrayImage::from_pixel(px(216.0), px(297.0), Luma([250]));
    let text = imageops::resize(
        &text,
        (text.width() as f64 * scale).round() as u32,
        (text.height() as f64 * scale).round() as u32,
        imageops::FilterType::Triangle,
    );
    imageops::overlay(&mut sheet, &text, 0, px(20.0) as i64);
    match color {
        ColorMode::Gray => DynamicImage::ImageLuma8(sheet),
        ColorMode::Color => DynamicImage::ImageRgb8(RgbImage::from_fn(sheet.width(), sheet.height(), |x, y| {
            let v = sheet.get_pixel(x, y)[0];
            Rgb([v, v, v.saturating_sub(8)])
        })),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_fake_scanner_scans_lists_and_fails_on_request() {
        let backend = FakeBackend::instant();
        let (tx, rx) = std::sync::mpsc::channel();
        backend.watch(tx);
        let device = &backend.devices()[0];
        let mut session = backend.open(&device.id).unwrap();
        let mut seen = Vec::new();
        let scanned = session
            .scan(&ScanOptions { dpi: 140, color: ColorMode::Gray }, &mut |p| seen.push(p), &CancelToken::new())
            .unwrap();
        assert_eq!(scanned.dpi, 150);
        assert_eq!(seen.last(), Some(&1.0));
        let image = scanman_image::load(&scanned.path).unwrap();
        assert_eq!((image.width(), image.height()), (1276, 1754));
        assert_eq!(scanman_image::dpi(&scanned.path), Some(150.0));
        std::fs::remove_file(&scanned.path).unwrap();

        backend.fail_next(ScanError::Failed("paper jam".into()));
        let failed = session.scan(&ScanOptions::default(), &mut |_| {}, &CancelToken::new());
        assert_eq!(failed, Err(ScanError::Failed("paper jam".into())));

        let cancel = CancelToken::new();
        cancel.cancel();
        assert_eq!(session.scan(&ScanOptions::default(), &mut |_| {}, &cancel), Err(ScanError::Cancelled));

        backend.remove_device(&device.id);
        assert_eq!(rx.recv().unwrap(), DeviceEvent::Removed(device.id.clone()));
        assert_eq!(
            session.scan(&ScanOptions::default(), &mut |_| {}, &CancelToken::new()),
            Err(ScanError::Disconnected)
        );
        assert!(matches!(backend.open(&device.id), Err(ScanError::NoScanner)));
        assert_eq!(backend.scans(), 1);
    }

    #[test]
    fn colour_pages_are_colour() {
        let page = made_up_page(1, 75, ColorMode::Color);
        assert!(matches!(page, DynamicImage::ImageRgb8(_)));
        assert_eq!(page.width(), 638);
    }
}
