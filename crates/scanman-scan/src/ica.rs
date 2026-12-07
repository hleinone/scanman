//! Scanning on macOS with ImageCaptureCore, following `ScannerService.swift`: a device
//! browser finds scanners, a session is opened on one, the flatbed is selected, and each scan
//! is a file-based transfer to a temporary folder.
//!
//! ImageCaptureCore's objects and delegate calls belong to the main thread, whose run loop
//! must be turning (it is in the application; the CLI turns it itself). They're kept in a
//! main-thread-only table and reached with `run_on_main`; the delegate hands what happens to
//! the waiting worker thread over channels. Callers must not block the main thread while a
//! scanner call is waiting on it.

use std::cell::RefCell;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use dispatch2::run_on_main;
use objc2::rc::Retained;
use objc2::runtime::{NSObject, NSObjectProtocol, ProtocolObject};
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, Message, define_class, msg_send};
use objc2_foundation::{NSError, NSIndexSet, NSNotFound, NSPoint, NSRect, NSString, NSURL};
use objc2_image_capture_core::{
    ICDevice, ICDeviceBrowser, ICDeviceBrowserDelegate, ICDeviceDelegate, ICDeviceLocationTypeMask, ICDeviceTypeMask,
    ICScannerBitDepth, ICScannerDevice, ICScannerDeviceDelegate, ICScannerFunctionalUnit, ICScannerFunctionalUnitType,
    ICScannerMeasurementUnit, ICScannerPixelDataType, ICScannerTransferMode,
};

use crate::{
    CancelToken, Capabilities, ColorMode, DeviceEvent, DeviceId, DeviceInfo, Result, ScanError, ScanOptions,
    ScanSession, ScannedImage, ScannerBackend, Transport,
};

const OPEN_TIMEOUT: Duration = Duration::from_secs(30);
const SCAN_TIMEOUT: Duration = Duration::from_secs(300);
const POLL: Duration = Duration::from_millis(400);

/// What the delegate reports to an open session.
#[derive(Debug)]
enum SessionEvent {
    Opened(Option<String>),
    Ready,
    Selected(Option<String>),
    Closed,
    ScannedTo(PathBuf),
    Completed(Option<String>),
    Removed,
}

/// Shared between the delegate (main thread) and the workers.
#[derive(Debug, Default)]
struct Hub {
    devices: Vec<DeviceInfo>,
    watchers: Vec<Sender<DeviceEvent>>,
    /// The open session's device and its channel.
    session: Option<(DeviceId, Sender<SessionEvent>)>,
}

type SharedHub = Arc<Mutex<Hub>>;

impl Hub {
    fn to_session(&self, event: SessionEvent) {
        if let Some((_, tx)) = &self.session {
            _ = tx.send(event);
        }
    }
}

/// The ImageCaptureCore objects, on the main thread only.
struct Main {
    _browser: Retained<ICDeviceBrowser>,
    delegate: Retained<Delegate>,
    scanners: HashMap<DeviceId, Retained<ICScannerDevice>>,
}

thread_local! {
    static MAIN: RefCell<Option<Main>> = const { RefCell::new(None) };
}

fn describe(error: Option<&NSError>) -> Option<String> {
    error.map(|e| e.localizedDescription().to_string())
}

fn device_id(device: &ICDevice) -> DeviceId {
    let id = unsafe { device.UUIDString() }
        .or_else(|| unsafe { device.persistentIDString() })
        .map(|s| s.to_string())
        .unwrap_or_else(|| format!("{:p}", device));
    DeviceId(id)
}

fn device_info(device: &ICDevice) -> DeviceInfo {
    let name = unsafe { device.name() }.map(|n| n.to_string()).unwrap_or_default();
    let transport = unsafe { device.transportType() }.map(|t| t.to_string()).unwrap_or_default();
    let transport = if transport.contains("USB") {
        Transport::Usb
    } else if transport.contains("TCPIP") || transport.contains("Bonjour") {
        Transport::Network
    } else {
        Transport::Unknown
    };
    DeviceInfo { id: device_id(device), name, transport }
}

define_class!(
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "ScanmanScannerDelegate"]
    #[ivars = SharedHub]
    struct Delegate;

    unsafe impl NSObjectProtocol for Delegate {}

    unsafe impl ICDeviceBrowserDelegate for Delegate {
        #[unsafe(method(deviceBrowser:didAddDevice:moreComing:))]
        fn did_add(&self, _browser: &ICDeviceBrowser, device: &ICDevice, _more: bool) {
            self.added(device);
        }

        #[unsafe(method(deviceBrowser:didRemoveDevice:moreGoing:))]
        fn did_remove(&self, _browser: &ICDeviceBrowser, device: &ICDevice, _more: bool) {
            self.removed(device);
        }
    }

    unsafe impl ICDeviceDelegate for Delegate {
        #[unsafe(method(didRemoveDevice:))]
        fn device_removed(&self, device: &ICDevice) {
            self.removed(device);
        }

        #[unsafe(method(device:didOpenSessionWithError:))]
        fn opened(&self, _device: &ICDevice, error: Option<&NSError>) {
            self.to_session(SessionEvent::Opened(describe(error)));
        }

        #[unsafe(method(device:didCloseSessionWithError:))]
        fn closed(&self, _device: &ICDevice, _error: Option<&NSError>) {
            self.to_session(SessionEvent::Closed);
        }

        #[unsafe(method(deviceDidBecomeReady:))]
        fn ready(&self, _device: &ICDevice) {
            self.to_session(SessionEvent::Ready);
        }
    }

    unsafe impl ICScannerDeviceDelegate for Delegate {
        #[unsafe(method(scannerDevice:didSelectFunctionalUnit:error:))]
        fn selected(&self, _scanner: &ICScannerDevice, _unit: &ICScannerFunctionalUnit, error: Option<&NSError>) {
            self.to_session(SessionEvent::Selected(describe(error)));
        }

        #[unsafe(method(scannerDevice:didScanToURL:))]
        fn scanned_to(&self, _scanner: &ICScannerDevice, url: &NSURL) {
            if let Some(path) = url.path() {
                self.to_session(SessionEvent::ScannedTo(PathBuf::from(path.to_string())));
            }
        }

        #[unsafe(method(scannerDevice:didCompleteScanWithError:))]
        fn completed(&self, _scanner: &ICScannerDevice, error: Option<&NSError>) {
            self.to_session(SessionEvent::Completed(describe(error)));
        }
    }
);

impl Delegate {
    fn new(mtm: MainThreadMarker, hub: SharedHub) -> Retained<Self> {
        let this = Self::alloc(mtm).set_ivars(hub);
        unsafe { msg_send![super(this), init] }
    }

    fn to_session(&self, event: SessionEvent) {
        self.ivars().lock().unwrap().to_session(event);
    }

    fn added(&self, device: &ICDevice) {
        let Ok(scanner) = device.retain().downcast::<ICScannerDevice>() else { return };
        let info = device_info(device);
        MAIN.with_borrow_mut(|main| {
            if let Some(main) = main {
                main.scanners.insert(info.id.clone(), scanner);
            }
        });
        let mut hub = self.ivars().lock().unwrap();
        if hub.devices.iter().any(|d| d.id == info.id) {
            return;
        }
        hub.watchers.retain(|w| w.send(DeviceEvent::Added(info.clone())).is_ok());
        hub.devices.push(info);
    }

    fn removed(&self, device: &ICDevice) {
        let id = device_id(device);
        MAIN.with_borrow_mut(|main| {
            if let Some(main) = main {
                main.scanners.remove(&id);
            }
        });
        let mut hub = self.ivars().lock().unwrap();
        let before = hub.devices.len();
        hub.devices.retain(|d| d.id != id);
        if hub.devices.len() != before {
            hub.watchers.retain(|w| w.send(DeviceEvent::Removed(id.clone())).is_ok());
        }
        if hub.session.as_ref().is_some_and(|(open, _)| *open == id) {
            hub.to_session(SessionEvent::Removed);
        }
    }
}

/// Runs `f` on the main thread with scanner `id`, if it's still there.
fn with_scanner<R: Send>(id: &DeviceId, f: impl FnOnce(&ICScannerDevice, &Delegate) -> R + Send) -> Result<R> {
    let id = id.clone();
    run_on_main(move |_| {
        MAIN.with_borrow(|main| {
            let main = main.as_ref().ok_or(ScanError::NoScanner)?;
            let scanner = main.scanners.get(&id).ok_or(ScanError::Disconnected)?;
            Ok(f(scanner, &main.delegate))
        })
    })
}

fn indexes(set: &NSIndexSet) -> Vec<u32> {
    let mut out = vec![];
    let mut i = set.firstIndex();
    while i != NSNotFound as usize {
        out.push(i as u32);
        i = set.indexGreaterThanIndex(i);
    }
    out
}

/// ImageCaptureCore scanners. Starting it starts the device browser (once per process).
#[derive(Debug, Clone)]
pub struct IcaBackend {
    hub: SharedHub,
}

impl IcaBackend {
    pub fn start() -> Self {
        static HUB: OnceLock<SharedHub> = OnceLock::new();
        let hub = HUB.get_or_init(SharedHub::default).clone();
        let shared = hub.clone();
        run_on_main(move |mtm| {
            MAIN.with_borrow_mut(|main| {
                if main.is_some() {
                    return;
                }
                let delegate = Delegate::new(mtm, shared);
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
                *main = Some(Main { _browser: browser, delegate, scanners: HashMap::new() });
            });
        });
        Self { hub }
    }
}

impl ScannerBackend for IcaBackend {
    fn devices(&self) -> Vec<DeviceInfo> {
        self.hub.lock().unwrap().devices.clone()
    }

    fn open(&self, id: &DeviceId) -> Result<Box<dyn ScanSession>> {
        let device = self.devices().into_iter().find(|d| &d.id == id).ok_or(ScanError::NoScanner)?;
        let (tx, rx) = channel();
        self.hub.lock().unwrap().session = Some((id.clone(), tx));
        let session = IcaSession { hub: self.hub.clone(), device, rx };
        session.open()?;
        Ok(Box::new(session))
    }

    fn watch(&self, tx: Sender<DeviceEvent>) {
        self.hub.lock().unwrap().watchers.push(tx);
    }
}

struct IcaSession {
    hub: SharedHub,
    device: DeviceInfo,
    rx: Receiver<SessionEvent>,
}

impl IcaSession {
    /// Waits for an event `f` turns into a result, up to `timeout`.
    fn wait<R>(
        &self,
        timeout: Duration,
        what: &'static str,
        mut f: impl FnMut(SessionEvent) -> Option<Result<R>>,
    ) -> Result<R> {
        let deadline = Instant::now() + timeout;
        loop {
            let left = deadline.saturating_duration_since(Instant::now());
            match self.rx.recv_timeout(left) {
                Ok(SessionEvent::Removed) => return Err(ScanError::Disconnected),
                Ok(event) => {
                    if let Some(result) = f(event) {
                        return result;
                    }
                }
                Err(_) => return Err(ScanError::Timeout(what)),
            }
        }
    }

    /// Opens the session and selects the flatbed.
    fn open(&self) -> Result<()> {
        let already = with_scanner(&self.device.id, |scanner, delegate| unsafe {
            scanner.setDelegate(Some(ProtocolObject::from_ref(delegate)));
            let open = scanner.hasOpenSession();
            if !open {
                scanner.requestOpenSession();
            }
            open
        })?;
        if !already {
            self.wait(OPEN_TIMEOUT, "opening a session", |event| match event {
                SessionEvent::Opened(Some(e)) => Some(Err(ScanError::Failed(e))),
                SessionEvent::Ready => Some(Ok(())),
                SessionEvent::Closed => Some(Err(ScanError::Disconnected)),
                _ => None,
            })?;
        }
        let needs_flatbed = with_scanner(&self.device.id, |scanner, _| unsafe {
            let unit = scanner.selectedFunctionalUnit();
            let has_flatbed = scanner
                .availableFunctionalUnitTypes()
                .iter()
                .any(|n| n.unsignedIntegerValue() == ICScannerFunctionalUnitType::Flatbed.0);
            let needs = unit.r#type() != ICScannerFunctionalUnitType::Flatbed && has_flatbed;
            if needs {
                scanner.requestSelectFunctionalUnit(ICScannerFunctionalUnitType::Flatbed);
            }
            needs
        })?;
        if needs_flatbed {
            self.wait(OPEN_TIMEOUT, "selecting the flatbed", |event| match event {
                SessionEvent::Selected(error) => Some(error.map_or(Ok(()), |e| Err(ScanError::Failed(e)))),
                SessionEvent::Closed => Some(Err(ScanError::Disconnected)),
                _ => None,
            })?;
        }
        Ok(())
    }
}

impl ScanSession for IcaSession {
    fn device(&self) -> &DeviceInfo {
        &self.device
    }

    fn capabilities(&self) -> Result<Capabilities> {
        with_scanner(&self.device.id, |scanner, _| unsafe {
            let unit = scanner.selectedFunctionalUnit();
            unit.setMeasurementUnit(ICScannerMeasurementUnit::Inches);
            let size = unit.physicalSize();
            Capabilities {
                resolutions: indexes(&unit.supportedResolutions()),
                bed_mm: (size.width * 25.4, size.height * 25.4),
            }
        })
    }

    fn scan(
        &mut self,
        options: &ScanOptions,
        progress: &mut dyn FnMut(f64),
        cancel: &CancelToken,
    ) -> Result<ScannedImage> {
        // Events left from an earlier scan don't belong to this one.
        while self.rx.try_recv().is_ok() {}
        let downloads = std::env::temp_dir().join("scanman-scans");
        std::fs::create_dir_all(&downloads).map_err(|e| ScanError::Failed(e.to_string()))?;
        let folder = downloads.to_string_lossy().into_owned();
        let (wanted, gray) = (options.dpi, options.color == ColorMode::Gray);
        let dpi = with_scanner(&self.device.id, move |scanner, _| unsafe {
            let unit = scanner.selectedFunctionalUnit();
            unit.setMeasurementUnit(ICScannerMeasurementUnit::Inches);
            if let Some(best) = crate::nearest_resolution(&indexes(&unit.supportedResolutions()), wanted) {
                unit.setResolution(best as usize);
            }
            unit.setBitDepth(ICScannerBitDepth::Depth8Bits);
            unit.setPixelDataType(if gray { ICScannerPixelDataType::Gray } else { ICScannerPixelDataType::RGB });
            // The whole glass, so nothing on the page can fall outside the scan area.
            unit.setScanArea(NSRect::new(NSPoint::new(0.0, 0.0), unit.physicalSize()));
            scanner.setTransferMode(ICScannerTransferMode::FileBased);
            scanner.setDownloadsDirectory(&NSURL::fileURLWithPath(&NSString::from_str(&folder)));
            scanner.setDocumentName(&NSString::from_str(&format!("scan-{}", uuid::Uuid::new_v4().simple())));
            scanner.setDocumentUTI(&NSString::from_str("public.png"));
            scanner.requestScan();
            unit.resolution() as u32
        })?;
        progress(0.0);

        let deadline = Instant::now() + SCAN_TIMEOUT;
        let mut file: Option<PathBuf> = None;
        let mut cancelling = false;
        // A scan that ends in an error leaves no file behind in the downloads folder.
        let discard = |file: &Option<PathBuf>| {
            if let Some(path) = file {
                _ = std::fs::remove_file(path);
            }
        };
        loop {
            match self.rx.recv_timeout(POLL) {
                Ok(SessionEvent::ScannedTo(path)) => file = Some(path),
                Ok(SessionEvent::Completed(error)) => {
                    if cancelling {
                        if let Some(path) = file {
                            _ = std::fs::remove_file(path);
                        }
                        return Err(ScanError::Cancelled);
                    }
                    if let Some(e) = error {
                        discard(&file);
                        return Err(ScanError::Failed(e));
                    }
                    progress(1.0);
                    let path = file.ok_or_else(|| ScanError::Failed("the scanner returned no image".into()))?;
                    return Ok(ScannedImage { path, dpi });
                }
                Ok(SessionEvent::Closed | SessionEvent::Removed) | Err(RecvTimeoutError::Disconnected) => {
                    discard(&file);
                    return Err(ScanError::Disconnected);
                }
                Ok(_) => {}
                Err(RecvTimeoutError::Timeout) => {
                    if Instant::now() > deadline {
                        discard(&file);
                        return Err(ScanError::Timeout("scanning"));
                    }
                    if cancel.is_cancelled() && !cancelling {
                        cancelling = true;
                        with_scanner(&self.device.id, |scanner, _| unsafe { scanner.cancelScan() })?;
                    }
                    let done = with_scanner(&self.device.id, |scanner, _| unsafe {
                        scanner.selectedFunctionalUnit().scanProgressPercentDone()
                    })?;
                    if done > 0.0 {
                        progress((done / 100.0).clamp(0.0, 1.0));
                    }
                }
            }
        }
    }
}

impl Drop for IcaSession {
    fn drop(&mut self) {
        {
            let mut hub = self.hub.lock().unwrap();
            if hub.session.as_ref().is_some_and(|(id, _)| *id == self.device.id) {
                hub.session = None;
            }
        }
        _ = with_scanner(&self.device.id, |scanner, _| unsafe {
            if scanner.hasOpenSession() {
                scanner.requestCloseSession();
            }
        });
    }
}

/// For a program without an application event loop (the CLI): turns the main thread's run
/// loop, so ImageCaptureCore and `run_on_main` work, until `done` says so. Call on the main
/// thread.
pub fn turn_main_loop_until(done: impl Fn() -> bool) {
    use objc2_core_foundation::{CFRunLoop, kCFRunLoopDefaultMode};
    while !done() {
        CFRunLoop::run_in_mode(unsafe { kCFRunLoopDefaultMode }, 0.1, true);
    }
}
