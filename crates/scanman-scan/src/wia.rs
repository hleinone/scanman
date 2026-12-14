//! Scanning on Windows with WIA 2.0 (Windows Image Acquisition), the way Windows' own scanning
//! works with the scanner's driver (for the Canon TS3300, Canon's MP Drivers):
//!
//! - The device manager (`IWiaDevMgr2`) lists the scanners. WIA has no cheap way to hear of
//!   added and removed scanners without a window, so a thread asks it again every
//!   [`DEVICE_POLL`] and tells the watchers what changed.
//! - An open session is a thread of its own that holds the device's root item and its flatbed
//!   item; the session's calls are sent to it over a channel. COM objects stay on the thread
//!   that made them, which is set up for COM's multithreaded apartment.
//! - A scan sets the flatbed's properties (resolution, grey or colour, 8 bits a channel, the
//!   whole glass, BMP) and downloads the image with `IWiaTransfer` into a file stream. The
//!   BMP is then written as PNG, the format the other backends give.

use std::mem::ManuallyDrop;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use windows::Win32::Devices::ImageAcquisition::{
    IEnumWIA_DEV_INFO, IWiaDevMgr2, IWiaItem2, IWiaPropertyStorage, IWiaTransfer, IWiaTransferCallback,
    IWiaTransferCallback_Impl, WIA_CATEGORY_FLATBED, WIA_DATA_COLOR, WIA_DATA_GRAYSCALE, WIA_DEVINFO_ENUM_LOCAL,
    WIA_DIP_DEV_ID, WIA_DIP_DEV_NAME, WIA_DIP_DEV_TYPE, WIA_DIP_PORT_NAME, WIA_DPS_HORIZONTAL_BED_SIZE,
    WIA_DPS_VERTICAL_BED_SIZE, WIA_ERROR_BUSY, WIA_ERROR_OFFLINE, WIA_IPA_DATATYPE, WIA_IPA_DEPTH, WIA_IPA_FORMAT,
    WIA_IPS_MAX_HORIZONTAL_SIZE, WIA_IPS_MAX_VERTICAL_SIZE, WIA_IPS_XEXTENT, WIA_IPS_XPOS, WIA_IPS_XRES,
    WIA_IPS_YEXTENT, WIA_IPS_YPOS, WIA_IPS_YRES, WIA_LIST_VALUES, WIA_PROP_LIST, WIA_PROP_RANGE, WIA_RANGE_MAX,
    WIA_S_NO_DEVICE_AVAILABLE, WIA_TRANSFER_MSG_STATUS, WiaDevMgr2, WiaImgFmt_BMP, WiaTransferParams,
};
use windows::Win32::Foundation::E_ABORT;
use windows::Win32::Storage::FileSystem::FILE_ATTRIBUTE_NORMAL;
use windows::Win32::System::Com::StructuredStorage::{
    InitPropVariantFromCLSID, PROPSPEC, PROPSPEC_0, PROPVARIANT, PROPVARIANT_0, PROPVARIANT_0_0, PROPVARIANT_0_0_0,
    PRSPEC_PROPID, PropVariantClear, PropVariantGetElementCount, PropVariantGetInt32Elem, PropVariantToBSTR,
    PropVariantToInt32,
};
use windows::Win32::System::Com::{
    CLSCTX_LOCAL_SERVER, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoUninitialize, IStream, STGM_CREATE,
    STGM_SHARE_EXCLUSIVE, STGM_WRITE,
};
use windows::Win32::System::Variant::VT_I4;
use windows::Win32::UI::Shell::SHCreateStreamOnFileEx;
use windows::core::{BSTR, GUID, HSTRING, Interface};
use windows_core::implement;

use crate::{
    CancelToken, Capabilities, ColorMode, DeviceEvent, DeviceId, DeviceInfo, Result, ScanError, ScanOptions,
    ScanSession, ScannedImage, ScannerBackend, Transport,
};

const DEVICE_POLL: Duration = Duration::from_secs(2);
const OPEN_TIMEOUT: Duration = Duration::from_secs(30);
const SCAN_TIMEOUT: Duration = Duration::from_secs(300);
/// `StiDeviceTypeScanner`: the high word of `WIA_DIP_DEV_TYPE`.
const STI_DEVICE_TYPE_SCANNER: i32 = 1;
/// The resolutions offered from a range, where the scanner's range allows them.
const USUAL_RESOLUTIONS: [u32; 9] = [75, 100, 150, 200, 300, 400, 600, 1200, 2400];

fn failed(e: windows::core::Error) -> ScanError {
    let code = e.code();
    if code == E_ABORT {
        ScanError::Cancelled
    } else if code == WIA_ERROR_OFFLINE || code == WIA_S_NO_DEVICE_AVAILABLE {
        ScanError::Disconnected
    } else if code == WIA_ERROR_BUSY {
        ScanError::Failed("the scanner is busy".into())
    } else {
        let message = e.message();
        let message = message.trim();
        ScanError::Failed(if message.is_empty() { format!("WIA error {code}") } else { message.to_owned() })
    }
}

fn io_failed(e: impl std::fmt::Display) -> ScanError {
    ScanError::Failed(e.to_string())
}

/// COM for this thread, in the multithreaded apartment, until dropped.
struct Com;

impl Com {
    fn init() -> Result<Self> {
        unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) }.ok().map_err(failed)?;
        Ok(Self)
    }
}

impl Drop for Com {
    fn drop(&mut self) {
        unsafe { CoUninitialize() };
    }
}

fn manager() -> Result<IWiaDevMgr2> {
    unsafe { CoCreateInstance(&WiaDevMgr2, None, CLSCTX_LOCAL_SERVER) }.map_err(failed)
}

// MARK: Properties

/// A property's value, cleared when dropped.
struct Value(PROPVARIANT);

impl Drop for Value {
    fn drop(&mut self) {
        _ = unsafe { PropVariantClear(&mut self.0) };
    }
}

impl Value {
    fn int(&self) -> Option<i32> {
        unsafe { PropVariantToInt32(&self.0) }.ok()
    }

    fn string(&self) -> Option<String> {
        unsafe { PropVariantToBSTR(&self.0) }.ok().map(|s| s.to_string())
    }

    /// The numbers of a vector value (a list's or a range's attributes).
    fn ints(&self) -> Vec<i32> {
        let count = unsafe { PropVariantGetElementCount(&self.0) };
        (0..count).filter_map(|i| unsafe { PropVariantGetInt32Elem(&self.0, i) }.ok()).collect()
    }
}

fn spec(id: u32) -> PROPSPEC {
    PROPSPEC { ulKind: PRSPEC_PROPID, Anonymous: PROPSPEC_0 { propid: id } }
}

fn read(storage: &IWiaPropertyStorage, id: u32) -> Option<Value> {
    let spec = spec(id);
    let mut value = Value(PROPVARIANT::default());
    unsafe { storage.ReadMultiple(1, &spec, &mut value.0) }.ok()?;
    Some(value)
}

fn read_int(storage: &IWiaPropertyStorage, id: u32) -> Option<i32> {
    read(storage, id)?.int()
}

fn read_string(storage: &IWiaPropertyStorage, id: u32) -> Option<String> {
    read(storage, id)?.string()
}

fn write(storage: &IWiaPropertyStorage, id: u32, value: &PROPVARIANT) -> windows::core::Result<()> {
    let spec = spec(id);
    // Names aren't written, so the first name's id only has to be a valid one.
    unsafe { storage.WriteMultiple(1, &spec, value, 2) }
}

fn write_int(storage: &IWiaPropertyStorage, id: u32, number: i32) -> windows::core::Result<()> {
    let value = PROPVARIANT {
        Anonymous: PROPVARIANT_0 {
            Anonymous: ManuallyDrop::new(PROPVARIANT_0_0 {
                vt: VT_I4,
                Anonymous: PROPVARIANT_0_0_0 { lVal: number },
                ..Default::default()
            }),
        },
    };
    write(storage, id, &value)
}

fn write_guid(storage: &IWiaPropertyStorage, id: u32, guid: &GUID) -> windows::core::Result<()> {
    let value = Value(unsafe { InitPropVariantFromCLSID(guid) }?);
    write(storage, id, &value.0)
}

/// What values a property takes: its attribute flags and their values.
fn attributes(storage: &IWiaPropertyStorage, id: u32) -> Option<(u32, Vec<i32>)> {
    let spec = spec(id);
    let mut flags = 0u32;
    let mut value = Value(PROPVARIANT::default());
    unsafe { storage.GetPropertyAttributes(1, &spec, &mut flags, &mut value.0) }.ok()?;
    Some((flags, value.ints()))
}

/// The largest value a ranged property takes.
fn range_max(storage: &IWiaPropertyStorage, id: u32) -> Option<i32> {
    let (flags, values) = attributes(storage, id)?;
    if flags & WIA_PROP_RANGE != 0 { values.get(WIA_RANGE_MAX as usize).copied() } else { None }
}

/// The horizontal resolutions the item offers, lowest first.
fn resolutions(storage: &IWiaPropertyStorage) -> Vec<u32> {
    let mut found: Vec<u32> = match attributes(storage, WIA_IPS_XRES) {
        Some((flags, values)) if flags & WIA_PROP_LIST != 0 => {
            values.iter().skip(WIA_LIST_VALUES as usize).filter_map(|&v| u32::try_from(v).ok()).collect()
        }
        Some((flags, values)) if flags & WIA_PROP_RANGE != 0 && values.len() >= 4 => {
            let (min, max, step) = (values[0], values[2], values[3].max(1));
            let mut list: Vec<u32> = USUAL_RESOLUTIONS
                .iter()
                .copied()
                .filter(|&r| (min..=max).contains(&(r as i32)) && (r as i32 - min) % step == 0)
                .collect();
            list.extend([min, max].iter().filter_map(|&v| u32::try_from(v).ok()));
            list
        }
        _ => read_int(storage, WIA_IPS_XRES).and_then(|v| u32::try_from(v).ok()).into_iter().collect(),
    };
    found.retain(|&r| r > 0);
    found.sort_unstable();
    found.dedup();
    found
}

// MARK: Devices

fn transport(port: &str) -> Transport {
    let port = port.to_ascii_lowercase();
    if port.contains("usb") {
        Transport::Usb
    } else if port.contains("wsd") || port.starts_with("http") {
        Transport::Network
    } else {
        Transport::Unknown
    }
}

/// The scanners WIA knows now.
fn list(manager: &IWiaDevMgr2) -> Result<Vec<DeviceInfo>> {
    let devices: IEnumWIA_DEV_INFO =
        unsafe { manager.EnumDeviceInfo(WIA_DEVINFO_ENUM_LOCAL as i32) }.map_err(failed)?;
    let mut found = Vec::new();
    loop {
        let mut next: Option<IWiaPropertyStorage> = None;
        let mut fetched = 0u32;
        unsafe { devices.Next(1, &mut next, &mut fetched) }.map_err(failed)?;
        let Some(storage) = next.filter(|_| fetched == 1) else { break };
        if read_int(&storage, WIA_DIP_DEV_TYPE).unwrap_or(0) >> 16 != STI_DEVICE_TYPE_SCANNER {
            continue;
        }
        let Some(id) = read_string(&storage, WIA_DIP_DEV_ID) else { continue };
        let name = read_string(&storage, WIA_DIP_DEV_NAME).unwrap_or_default();
        let port = read_string(&storage, WIA_DIP_PORT_NAME).unwrap_or_default();
        found.push(DeviceInfo { id: DeviceId(id), name, transport: transport(&port) });
    }
    Ok(found)
}

#[derive(Default)]
struct Hub {
    devices: Vec<DeviceInfo>,
    watchers: Vec<Sender<DeviceEvent>>,
}

pub struct WiaBackend {
    hub: Arc<Mutex<Hub>>,
}

impl WiaBackend {
    /// Starts looking for scanners; they show up in `devices` after the first look.
    pub fn start() -> Self {
        let hub = Arc::new(Mutex::new(Hub::default()));
        let shared = hub.clone();
        std::thread::Builder::new()
            .name("wia-devices".into())
            .spawn(move || {
                let found = Com::init().and_then(|com| Ok((com, manager()?)));
                let (_com, manager) = match found {
                    Ok(both) => both,
                    Err(e) => {
                        eprintln!("WIA isn't available: {e}");
                        return;
                    }
                };
                loop {
                    match list(&manager) {
                        Ok(now) => update(&shared, now),
                        Err(e) => eprintln!("couldn't list scanners: {e}"),
                    }
                    std::thread::sleep(DEVICE_POLL);
                }
            })
            .expect("couldn't start the scanner list's thread");
        Self { hub }
    }
}

/// Takes the new list and tells the watchers what changed.
fn update(hub: &Mutex<Hub>, now: Vec<DeviceInfo>) {
    let mut hub = hub.lock().unwrap();
    let mut events = Vec::new();
    for gone in hub.devices.iter().filter(|d| !now.iter().any(|n| n.id == d.id)) {
        events.push(DeviceEvent::Removed(gone.id.clone()));
    }
    for new in now.iter().filter(|n| !hub.devices.iter().any(|d| d.id == n.id)) {
        events.push(DeviceEvent::Added(new.clone()));
    }
    hub.devices = now;
    hub.watchers.retain(|tx| events.iter().all(|e| tx.send(e.clone()).is_ok()));
}

impl ScannerBackend for WiaBackend {
    fn devices(&self) -> Vec<DeviceInfo> {
        self.hub.lock().unwrap().devices.clone()
    }

    fn open(&self, id: &DeviceId) -> Result<Box<dyn ScanSession>> {
        let device = self.devices().into_iter().find(|d| &d.id == id).ok_or(ScanError::NoScanner)?;
        let (tx, rx) = channel();
        let (ready_tx, ready_rx) = channel();
        let wanted = device.id.0.clone();
        std::thread::Builder::new()
            .name("wia-session".into())
            .spawn(move || serve(&wanted, ready_tx, rx))
            .map_err(io_failed)?;
        match ready_rx.recv_timeout(OPEN_TIMEOUT) {
            Ok(Ok(())) => Ok(Box::new(WiaSession { device, tx })),
            Ok(Err(e)) => Err(e),
            Err(RecvTimeoutError::Timeout) => Err(ScanError::Timeout("opening the scanner")),
            Err(RecvTimeoutError::Disconnected) => Err(ScanError::Disconnected),
        }
    }

    fn watch(&self, tx: Sender<DeviceEvent>) {
        self.hub.lock().unwrap().watchers.push(tx);
    }
}

// MARK: Session

enum Request {
    Capabilities(Sender<Result<Capabilities>>),
    Scan { options: ScanOptions, cancel: CancelToken, updates: Sender<Update> },
}

enum Update {
    Progress(f64),
    Done(Result<ScannedImage>),
}

/// The open device, on its session's thread.
struct Device {
    root: IWiaItem2,
    flatbed: IWiaItem2,
}

/// The session's thread: opens the device, answers requests until the session is dropped.
fn serve(id: &str, ready: Sender<Result<()>>, requests: Receiver<Request>) {
    let opened = Com::init().and_then(|com| {
        let manager = manager()?;
        let root = unsafe { manager.CreateDevice(0, &BSTR::from(id)) }.map_err(failed)?;
        let flatbed = flatbed(&root).map_err(failed)?;
        Ok((com, Device { root, flatbed }))
    });
    let (_com, device) = match opened {
        Ok(both) => {
            _ = ready.send(Ok(()));
            both
        }
        Err(e) => {
            _ = ready.send(Err(e));
            return;
        }
    };
    for request in requests {
        match request {
            Request::Capabilities(reply) => _ = reply.send(device.capabilities()),
            Request::Scan { options, cancel, updates } => {
                let result = device.scan(&options, &cancel, &updates);
                _ = updates.send(Update::Done(result));
            }
        }
    }
}

/// The flatbed item under the root (the first item when none says it's the flatbed, the
/// root itself when it has none).
fn flatbed(root: &IWiaItem2) -> windows::core::Result<IWiaItem2> {
    let children = unsafe { root.EnumChildItems(None) }?;
    let mut first = None;
    loop {
        let mut next: Option<IWiaItem2> = None;
        let mut fetched = 0u32;
        unsafe { children.Next(1, &mut next, &mut fetched) }?;
        let Some(item) = next.filter(|_| fetched == 1) else { break };
        if unsafe { item.GetItemCategory() }.is_ok_and(|c| c == WIA_CATEGORY_FLATBED) {
            return Ok(item);
        }
        first.get_or_insert(item);
    }
    Ok(first.unwrap_or_else(|| root.clone()))
}

impl Device {
    fn storage(item: &IWiaItem2) -> Result<IWiaPropertyStorage> {
        item.cast().map_err(failed)
    }

    /// The glass in thousandths of an inch.
    fn bed(&self, flatbed: &IWiaPropertyStorage) -> Result<(i32, i32)> {
        let item = (read_int(flatbed, WIA_IPS_MAX_HORIZONTAL_SIZE), read_int(flatbed, WIA_IPS_MAX_VERTICAL_SIZE));
        if let (Some(w), Some(h)) = item {
            return Ok((w, h));
        }
        let root = Self::storage(&self.root)?;
        match (read_int(&root, WIA_DPS_HORIZONTAL_BED_SIZE), read_int(&root, WIA_DPS_VERTICAL_BED_SIZE)) {
            (Some(w), Some(h)) => Ok((w, h)),
            _ => Err(ScanError::Failed("the scanner didn't tell the size of its glass".into())),
        }
    }

    fn capabilities(&self) -> Result<Capabilities> {
        let flatbed = Self::storage(&self.flatbed)?;
        let (w, h) = self.bed(&flatbed)?;
        let mm = |thousandths: i32| f64::from(thousandths) * 25.4 / 1000.0;
        Ok(Capabilities { resolutions: resolutions(&flatbed), bed_mm: (mm(w), mm(h)) })
    }

    fn scan(&self, options: &ScanOptions, cancel: &CancelToken, updates: &Sender<Update>) -> Result<ScannedImage> {
        let flatbed = Self::storage(&self.flatbed)?;
        let dpi = crate::nearest_resolution(&resolutions(&flatbed), options.dpi).unwrap_or(options.dpi);
        let gray = options.color == ColorMode::Gray;
        let set = |id: u32, value: i32| write_int(&flatbed, id, value).map_err(failed);
        set(WIA_IPS_XRES, dpi as i32)?;
        set(WIA_IPS_YRES, dpi as i32)?;
        set(WIA_IPA_DATATYPE, if gray { WIA_DATA_GRAYSCALE } else { WIA_DATA_COLOR } as i32)?;
        set(WIA_IPA_DEPTH, if gray { 8 } else { 24 })?;
        // The whole glass, so nothing on the page can fall outside the scan area. The extents
        // are in pixels at the resolution just set.
        set(WIA_IPS_XPOS, 0)?;
        set(WIA_IPS_YPOS, 0)?;
        let (w, h) = self.bed(&flatbed)?;
        let pixels = |thousandths: i32| (i64::from(thousandths) * i64::from(dpi) / 1000) as i32;
        let width = range_max(&flatbed, WIA_IPS_XEXTENT).unwrap_or_else(|| pixels(w));
        let height = range_max(&flatbed, WIA_IPS_YEXTENT).unwrap_or_else(|| pixels(h));
        set(WIA_IPS_XEXTENT, width)?;
        set(WIA_IPS_YEXTENT, height)?;
        // BMP is the format every WIA driver offers; it's the default for most of them, so
        // a driver refusing it is left to its default.
        if let Err(e) = write_guid(&flatbed, WIA_IPA_FORMAT, &WiaImgFmt_BMP) {
            eprintln!("the scanner didn't take BMP as the format: {e}");
        }

        let folder = std::env::temp_dir().join("scanman-scans");
        std::fs::create_dir_all(&folder).map_err(io_failed)?;
        let name = format!("scan-{}", uuid::Uuid::new_v4().simple());
        let bmp = folder.join(format!("{name}.bmp"));
        let png = folder.join(format!("{name}.png"));
        _ = updates.send(Update::Progress(0.0));

        let transfer: IWiaTransfer = self.flatbed.cast().map_err(failed)?;
        let callback: IWiaTransferCallback =
            Transfer { path: bmp.clone(), cancel: cancel.clone(), updates: updates.clone() }.into();
        let downloaded = unsafe { transfer.Download(0, &callback) };
        drop(callback);
        let result = match downloaded {
            _ if cancel.is_cancelled() => Err(ScanError::Cancelled),
            Err(e) => Err(failed(e)),
            Ok(()) => to_png(&bmp, &png, gray, dpi),
        };
        _ = std::fs::remove_file(&bmp);
        if result.is_err() {
            _ = std::fs::remove_file(&png);
        }
        result?;
        _ = updates.send(Update::Progress(1.0));
        Ok(ScannedImage { path: png, dpi })
    }
}

/// Writes the downloaded BMP as PNG (one channel for a grey scan, which WIA may give as a
/// paletted image), with its resolution: the page's size in millimetres (Page Area, the
/// exports) comes from it.
fn to_png(bmp: &Path, path: &Path, gray: bool, dpi: u32) -> Result<()> {
    let image = image::open(bmp).map_err(|e| ScanError::Failed(format!("the scanner's image can't be read: {e}")))?;
    let image = if gray { image.to_luma8().into() } else { image.to_rgb8().into() };
    scanman_image::write_png(&image, path, Some(f64::from(dpi))).map_err(io_failed)
}

/// WIA's callback during a download: gives it the file to write and hears its progress.
#[implement(IWiaTransferCallback)]
struct Transfer {
    path: PathBuf,
    cancel: CancelToken,
    updates: Sender<Update>,
}

impl IWiaTransferCallback_Impl for Transfer_Impl {
    fn TransferCallback(&self, _flags: i32, params: *const WiaTransferParams) -> windows::core::Result<()> {
        if self.cancel.is_cancelled() {
            return Err(E_ABORT.into());
        }
        if let Some(params) = unsafe { params.as_ref() }
            && params.lMessage == WIA_TRANSFER_MSG_STATUS as i32
        {
            _ = self.updates.send(Update::Progress(f64::from(params.lPercentComplete.clamp(0, 100)) / 100.0));
        }
        Ok(())
    }

    fn GetNextStream(&self, _flags: i32, _name: &BSTR, _full_name: &BSTR) -> windows::core::Result<IStream> {
        if self.cancel.is_cancelled() {
            return Err(E_ABORT.into());
        }
        let path = HSTRING::from(self.path.as_os_str());
        let mode = STGM_CREATE.0 | STGM_WRITE.0 | STGM_SHARE_EXCLUSIVE.0;
        unsafe { SHCreateStreamOnFileEx(&path, mode, FILE_ATTRIBUTE_NORMAL.0, true, None) }
    }
}

struct WiaSession {
    device: DeviceInfo,
    tx: Sender<Request>,
}

impl ScanSession for WiaSession {
    fn device(&self) -> &DeviceInfo {
        &self.device
    }

    fn capabilities(&self) -> Result<Capabilities> {
        let (reply, answer) = channel();
        self.tx.send(Request::Capabilities(reply)).map_err(|_| ScanError::Disconnected)?;
        answer.recv_timeout(OPEN_TIMEOUT).map_err(|_| ScanError::Timeout("asking what the scanner can do"))?
    }

    fn scan(
        &mut self,
        options: &ScanOptions,
        progress: &mut dyn FnMut(f64),
        cancel: &CancelToken,
    ) -> Result<ScannedImage> {
        let (updates, rx) = channel();
        let request = Request::Scan { options: *options, cancel: cancel.clone(), updates };
        self.tx.send(request).map_err(|_| ScanError::Disconnected)?;
        let deadline = Instant::now() + SCAN_TIMEOUT;
        loop {
            let left = deadline.saturating_duration_since(Instant::now());
            match rx.recv_timeout(left) {
                Ok(Update::Progress(p)) => progress(p),
                Ok(Update::Done(result)) => return result,
                Err(RecvTimeoutError::Timeout) => {
                    cancel.cancel();
                    return Err(ScanError::Timeout("scanning"));
                }
                Err(RecvTimeoutError::Disconnected) => return Err(ScanError::Disconnected),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ports_tell_the_transport() {
        assert_eq!(transport(r"\\.\Usbscan0"), Transport::Usb);
        assert_eq!(transport("http://192.168.1.20:80/WSD/DEVICE"), Transport::Network);
        assert_eq!(transport(""), Transport::Unknown);
    }

    #[test]
    fn the_png_keeps_the_scan_resolution() {
        let dir = tempfile::tempdir().unwrap();
        let (bmp, png) = (dir.path().join("scan.bmp"), dir.path().join("scan.png"));
        image::RgbImage::from_pixel(30, 40, image::Rgb([200, 200, 200])).save(&bmp).unwrap();
        to_png(&bmp, &png, true, 300).unwrap();
        assert_eq!(scanman_image::dpi(&png), Some(300.0));
        assert_eq!(image::open(&png).unwrap().color(), image::ColorType::L8);
    }
}
