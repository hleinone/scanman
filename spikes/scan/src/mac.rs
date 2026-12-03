use std::path::PathBuf;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::{Duration, Instant};

use objc2::rc::Retained;
use objc2::runtime::{NSObject, NSObjectProtocol, ProtocolObject};
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, Message, define_class, msg_send};
use objc2_core_foundation::{CFRunLoop, kCFRunLoopDefaultMode};
use objc2_foundation::{NSError, NSIndexSet, NSNotFound, NSPoint, NSRect, NSString, NSURL};
use objc2_image_capture_core::{
    ICDevice, ICDeviceBrowser, ICDeviceBrowserDelegate, ICDeviceDelegate, ICDeviceLocationTypeMask,
    ICDeviceTypeMask, ICScannerBitDepth, ICScannerDevice, ICScannerDeviceDelegate, ICScannerFunctionalUnit,
    ICScannerFunctionalUnitType, ICScannerMeasurementUnit, ICScannerPixelDataType, ICScannerTransferMode,
};

/// What the delegates report, in the order it happens.
enum Event {
    Added(Retained<ICDevice>),
    Removed(Retained<ICDevice>),
    Opened(Option<String>),
    Ready,
    Selected(Option<String>),
    Closed,
    ScannedTo(PathBuf),
    Completed(Option<String>),
}

fn describe(error: Option<&NSError>) -> Option<String> {
    error.map(|e| e.localizedDescription().to_string())
}

define_class!(
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "SpikeScanDelegate"]
    #[ivars = Sender<Event>]
    struct Delegate;

    unsafe impl NSObjectProtocol for Delegate {}

    unsafe impl ICDeviceBrowserDelegate for Delegate {
        #[unsafe(method(deviceBrowser:didAddDevice:moreComing:))]
        fn did_add(&self, _browser: &ICDeviceBrowser, device: &ICDevice, _more: bool) {
            self.send(Event::Added(device.retain()));
        }

        #[unsafe(method(deviceBrowser:didRemoveDevice:moreGoing:))]
        fn did_remove(&self, _browser: &ICDeviceBrowser, device: &ICDevice, _more: bool) {
            self.send(Event::Removed(device.retain()));
        }
    }

    unsafe impl ICDeviceDelegate for Delegate {
        #[unsafe(method(didRemoveDevice:))]
        fn device_removed(&self, device: &ICDevice) {
            self.send(Event::Removed(device.retain()));
        }

        #[unsafe(method(device:didOpenSessionWithError:))]
        fn opened(&self, _device: &ICDevice, error: Option<&NSError>) {
            self.send(Event::Opened(describe(error)));
        }

        #[unsafe(method(device:didCloseSessionWithError:))]
        fn closed(&self, _device: &ICDevice, _error: Option<&NSError>) {
            self.send(Event::Closed);
        }

        #[unsafe(method(deviceDidBecomeReady:))]
        fn ready(&self, _device: &ICDevice) {
            self.send(Event::Ready);
        }
    }

    unsafe impl ICScannerDeviceDelegate for Delegate {
        #[unsafe(method(scannerDevice:didSelectFunctionalUnit:error:))]
        fn selected(&self, _scanner: &ICScannerDevice, _unit: &ICScannerFunctionalUnit, error: Option<&NSError>) {
            self.send(Event::Selected(describe(error)));
        }

        #[unsafe(method(scannerDevice:didScanToURL:))]
        fn scanned_to(&self, _scanner: &ICScannerDevice, url: &NSURL) {
            if let Some(path) = url.path() {
                self.send(Event::ScannedTo(PathBuf::from(path.to_string())));
            }
        }

        #[unsafe(method(scannerDevice:didCompleteScanWithError:))]
        fn completed(&self, _scanner: &ICScannerDevice, error: Option<&NSError>) {
            self.send(Event::Completed(describe(error)));
        }
    }
);

impl Delegate {
    fn new(mtm: MainThreadMarker, tx: Sender<Event>) -> Retained<Self> {
        let this = Self::alloc(mtm).set_ivars(tx);
        unsafe { msg_send![super(this), init] }
    }

    fn send(&self, event: Event) {
        let _ = self.ivars().send(event);
    }
}

/// Turns the main run loop until `f` returns something or `timeout` passes.
fn wait<R>(rx: &Receiver<Event>, timeout: Duration, mut f: impl FnMut(Event) -> Option<R>) -> Option<R> {
    let deadline = Instant::now() + timeout;
    while Instant::now() < deadline {
        CFRunLoop::run_in_mode(unsafe { kCFRunLoopDefaultMode }, 0.1, true);
        while let Ok(event) = rx.try_recv() {
            if let Some(r) = f(event) {
                return Some(r);
            }
        }
    }
    None
}

fn indexes(set: &NSIndexSet) -> Vec<usize> {
    let mut out = vec![];
    let mut i = set.firstIndex();
    while i != NSNotFound as usize {
        out.push(i);
        i = set.indexGreaterThanIndex(i);
    }
    out
}

/// The same Objective-C object.
fn is(a: &ICDevice, b: &ICDevice) -> bool {
    std::ptr::eq(a, b)
}

fn name(device: &ICDevice) -> String {
    unsafe { device.name() }.map(|n| n.to_string()).unwrap_or_else(|| "(no name)".into())
}

struct Scanners {
    rx: Receiver<Event>,
    delegate: Retained<Delegate>,
    // Kept alive while browsing; its delegate is unretained.
    _browser: Retained<ICDeviceBrowser>,
}

impl Scanners {
    fn start(mtm: MainThreadMarker) -> Self {
        let (tx, rx) = channel();
        let delegate = Delegate::new(mtm, tx);
        let browser = unsafe { ICDeviceBrowser::new() };
        let mask = ICDeviceTypeMask::Scanner.0
            | ICDeviceLocationTypeMask::Local.0
            | ICDeviceLocationTypeMask::Shared.0
            | ICDeviceLocationTypeMask::Bonjour.0
            | ICDeviceLocationTypeMask::Remote.0;
        unsafe {
            browser.setDelegate(Some(ProtocolObject::from_ref(&*delegate)));
            browser.setBrowsedDeviceTypeMask(ICDeviceTypeMask(mask));
            browser.start();
        }
        Self { rx, delegate, _browser: browser }
    }

    /// Scanners found within `timeout` (all of them), or the first one as soon as it's found.
    fn find(&self, timeout: Duration, first_only: bool) -> Vec<Retained<ICScannerDevice>> {
        let mut found = vec![];
        wait(&self.rx, timeout, |event| {
            if let Event::Added(device) = event
                && let Ok(scanner) = device.downcast::<ICScannerDevice>()
            {
                found.push(scanner);
                if first_only {
                    return Some(());
                }
            }
            None
        });
        found
    }

    /// Opens a session and waits until the flatbed is the selected unit.
    fn open(&self, scanner: &ICScannerDevice) -> Result<(), String> {
        unsafe {
            scanner.setDelegate(Some(ProtocolObject::from_ref(&*self.delegate)));
            scanner.requestOpenSession();
        }
        let ready = wait(&self.rx, Duration::from_secs(30), |event| match event {
            Event::Opened(Some(e)) => Some(Err(format!("couldn't open a session: {e}"))),
            Event::Ready => Some(Ok(())),
            Event::Closed => Some(Err("the session closed".into())),
            Event::Removed(device) if is(&device, scanner) => Some(Err("the scanner was disconnected".into())),
            _ => None,
        });
        ready.unwrap_or(Err("the scanner didn't become ready in 30 s".into()))?;

        let unit = unsafe { scanner.selectedFunctionalUnit() };
        let has_flatbed = unsafe { scanner.availableFunctionalUnitTypes() }
            .iter()
            .any(|n| n.unsignedIntegerValue() == ICScannerFunctionalUnitType::Flatbed.0);
        if unsafe { unit.r#type() } != ICScannerFunctionalUnitType::Flatbed && has_flatbed {
            unsafe { scanner.requestSelectFunctionalUnit(ICScannerFunctionalUnitType::Flatbed) };
            let selected = wait(&self.rx, Duration::from_secs(30), |event| match event {
                Event::Selected(error) => Some(error.map_or(Ok(()), |e| Err(format!("couldn't use the flatbed: {e}")))),
                Event::Closed => Some(Err("the session closed".into())),
                _ => None,
            });
            selected.unwrap_or(Err("the flatbed wasn't selected in 30 s".into()))?;
        }
        Ok(())
    }

    fn close(&self, scanner: &ICScannerDevice) {
        if unsafe { scanner.hasOpenSession() } {
            unsafe { scanner.requestCloseSession() };
            wait(&self.rx, Duration::from_secs(5), |event| matches!(event, Event::Closed).then_some(()));
        }
    }

    fn scan(&self, scanner: &ICScannerDevice, dpi: usize, gray: bool) -> Result<PathBuf, String> {
        let unit = unsafe { scanner.selectedFunctionalUnit() };
        let downloads = std::env::temp_dir().join("spike-scan");
        std::fs::create_dir_all(&downloads).map_err(|e| e.to_string())?;
        unsafe {
            unit.setMeasurementUnit(ICScannerMeasurementUnit::Inches);
            if let Some(best) = indexes(&unit.supportedResolutions()).into_iter().min_by_key(|r| r.abs_diff(dpi)) {
                unit.setResolution(best);
            }
            unit.setBitDepth(ICScannerBitDepth::Depth8Bits);
            unit.setPixelDataType(if gray { ICScannerPixelDataType::Gray } else { ICScannerPixelDataType::RGB });
            // The whole glass, so nothing on the page can fall outside the scan area.
            unit.setScanArea(NSRect::new(NSPoint::new(0.0, 0.0), unit.physicalSize()));

            scanner.setTransferMode(ICScannerTransferMode::FileBased);
            scanner.setDownloadsDirectory(&NSURL::fileURLWithPath(&NSString::from_str(&downloads.to_string_lossy())));
            let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis();
            scanner.setDocumentName(&NSString::from_str(&format!("scan-{stamp}")));
            scanner.setDocumentUTI(&NSString::from_str("public.png"));
            eprintln!("scanning at {} dpi, {}", unit.resolution(), if gray { "grey" } else { "colour" });
            scanner.requestScan();
        }
        let mut file = None;
        let done = wait(&self.rx, Duration::from_secs(300), |event| match event {
            Event::ScannedTo(path) => {
                file = Some(path);
                None
            }
            Event::Completed(error) => Some(error),
            Event::Closed => Some(Some("the session closed".into())),
            Event::Removed(device) if is(&device, scanner) => Some(Some("the scanner was disconnected".into())),
            _ => None,
        });
        match done {
            None => Err("the scan didn't finish in 5 minutes".into()),
            Some(Some(e)) => Err(format!("the scan failed: {e}")),
            Some(None) => file.ok_or_else(|| "the scanner finished but returned no image".into()),
        }
    }
}

fn list(scanners: &Scanners) -> i32 {
    let found = scanners.find(Duration::from_secs(5), false);
    if found.is_empty() {
        println!("no scanners found");
        return 0;
    }
    for scanner in found {
        let transport = unsafe { scanner.transportType() }.map(|t| t.to_string()).unwrap_or_default();
        println!("{} ({transport})", name(&scanner));
        match scanners.open(&scanner) {
            Err(e) => println!("  {e}"),
            Ok(()) => unsafe {
                let unit = scanner.selectedFunctionalUnit();
                unit.setMeasurementUnit(ICScannerMeasurementUnit::Inches);
                let size = unit.physicalSize();
                let units: Vec<usize> = scanner.availableFunctionalUnitTypes().iter().map(|n| n.unsignedIntegerValue()).collect();
                println!("  functional units: {units:?} (0 = flatbed), selected {}", unit.r#type().0);
                println!("  resolutions: {:?}", indexes(&unit.supportedResolutions()));
                println!("  preferred resolutions: {:?}", indexes(&unit.preferredResolutions()));
                println!("  bit depths: {:?}", indexes(&unit.supportedBitDepths()));
                // ImageCaptureCore lists no supported pixel types, only the current one.
                println!("  pixel data type now: {} (1 = grey, 2 = RGB)", unit.pixelDataType().0);
                println!("  bed: {:.2} × {:.2} in ({:.0} × {:.0} mm)", size.width, size.height, size.width * 25.4, size.height * 25.4);
            },
        }
        scanners.close(&scanner);
    }
    0
}

fn scan(scanners: &Scanners, dpi: usize, gray: bool, out: &str) -> i32 {
    let Some(scanner) = scanners.find(Duration::from_secs(10), true).into_iter().next() else {
        eprintln!("no scanner found in 10 s");
        return 1;
    };
    eprintln!("using {}", name(&scanner));
    let result = scanners.open(&scanner).and_then(|()| scanners.scan(&scanner, dpi, gray));
    scanners.close(&scanner);
    match result.and_then(|file| {
        eprintln!("scanned to {}", file.display());
        std::fs::copy(&file, out).map_err(|e| e.to_string())
    }) {
        Ok(_) => {
            println!("{out}");
            0
        }
        Err(e) => {
            eprintln!("{e}");
            1
        }
    }
}

pub fn main() -> i32 {
    let Some(mtm) = MainThreadMarker::new() else {
        eprintln!("must run on the main thread");
        return 2;
    };
    let args: Vec<String> = std::env::args().skip(1).collect();
    let usage = "usage: spike-scan list | spike-scan scan [--dpi N] [--gray] OUT.png";
    match args.first().map(String::as_str) {
        Some("list") => list(&Scanners::start(mtm)),
        Some("scan") => {
            let (mut dpi, mut gray, mut out) = (300, false, None);
            let mut rest = args[1..].iter();
            while let Some(a) = rest.next() {
                match a.as_str() {
                    "--dpi" => match rest.next().and_then(|v| v.parse().ok()) {
                        Some(v) => dpi = v,
                        None => {
                            eprintln!("{usage}");
                            return 2;
                        }
                    },
                    "--gray" | "--grey" => gray = true,
                    path => out = Some(path.to_owned()),
                }
            }
            let Some(out) = out else {
                eprintln!("{usage}");
                return 2;
            };
            scan(&Scanners::start(mtm), dpi, gray, &out)
        }
        _ => {
            eprintln!("{usage}");
            2
        }
    }
}
