import Foundation
import ImageCaptureCore
import UniformTypeIdentifiers

enum ScanError: LocalizedError {
    case noScanner
    case notReady
    case busy
    case failed(String)
    case noImage

    var errorDescription: String? {
        switch self {
        case .noScanner: return String(localized: "No scanner found. Check that the Canon TS3300 is on and connected.")
        case .notReady: return String(localized: "The scanner isn't ready yet. Wait a moment and try again.")
        case .busy: return String(localized: "A scan is already in progress.")
        case .failed(let reason): return String(localized: "The scan failed: \(reason)")
        case .noImage: return String(localized: "The scanner finished but didn't return an image.")
        }
    }
}

/// Finds scanners with ImageCaptureCore and scans single pages from the flatbed.
final class ScannerService: NSObject, ObservableObject {
    enum State: Equatable {
        case searching, opening, ready, scanning
        case failed(String)

        var label: String {
            switch self {
            case .searching: return String(localized: "Looking for scanners…")
            case .opening: return String(localized: "Connecting to scanner…")
            case .ready: return String(localized: "Scanner ready")
            case .scanning: return String(localized: "Scanning…")
            case .failed(let message): return message
            }
        }
    }

    enum ColorMode: String, CaseIterable, Identifiable {
        case color = "Color"
        case gray = "Grayscale"
        var id: String { rawValue }
        /// Shown in Settings. The raw value is what's saved in UserDefaults.
        var label: String {
            switch self {
            case .color: return String(localized: "Color")
            case .gray: return String(localized: "Grayscale")
            }
        }
    }

    @Published private(set) var scanners: [ICScannerDevice] = []
    @Published private(set) var selected: ICScannerDevice?
    @Published private(set) var state: State = .searching

    @Published var resolution: Int = UserDefaults.standard.object(forKey: "scanResolution") as? Int ?? 300 {
        didSet { UserDefaults.standard.set(resolution, forKey: "scanResolution") }
    }
    @Published var colorMode: ColorMode = ColorMode(rawValue: UserDefaults.standard.string(forKey: "scanColorMode") ?? "") ?? .color {
        didSet { UserDefaults.standard.set(colorMode.rawValue, forKey: "scanColorMode") }
    }

    private let browser = ICDeviceBrowser()
    private var continuation: CheckedContinuation<URL, Error>?
    private var scannedURL: URL?
    private let downloads: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ScanmanScans", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    override init() {
        super.init()
        browser.delegate = self
        let mask = ICDeviceTypeMask.scanner.rawValue
            | ICDeviceLocationTypeMask.local.rawValue
            | ICDeviceLocationTypeMask.shared.rawValue
            | ICDeviceLocationTypeMask.bonjour.rawValue
            | ICDeviceLocationTypeMask.remote.rawValue
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: mask)!
        browser.start()
    }

    var isReady: Bool { state == .ready }

    func select(_ scanner: ICScannerDevice) {
        guard scanner !== selected else { return }
        if let current = selected, current.hasOpenSession {
            current.requestCloseSession()
        }
        // A scan still waiting on the old scanner would otherwise never finish.
        finish(.failure(ScanError.failed(String(localized: "the scanner was disconnected"))))
        selected = scanner
        scanner.delegate = self
        state = .opening
        scanner.requestOpenSession()
    }

    /// Scans one page from the flatbed and returns the image file.
    func scan() async throws -> URL {
        guard let scanner = selected else { throw ScanError.noScanner }
        guard state == .ready else { throw state == .scanning ? ScanError.busy : ScanError.notReady }

        let unit = scanner.selectedFunctionalUnit
        unit.measurementUnit = .inches
        let wanted = resolution
        if let best = unit.supportedResolutions.min(by: { abs($0 - wanted) < abs($1 - wanted) }) {
            unit.resolution = best
        }
        unit.bitDepth = .depth8Bits
        unit.pixelDataType = colorMode == .color ? .RGB : .gray
        // Scan the whole glass so nothing on the page can fall outside the scan area.
        unit.scanArea = NSRect(origin: .zero, size: unit.physicalSize)

        scanner.transferMode = .fileBased
        scanner.downloadsDirectory = downloads
        scanner.documentName = "scan-\(Int(Date().timeIntervalSince1970 * 1000))"
        scanner.documentUTI = UTType.png.identifier

        state = .scanning
        scannedURL = nil
        return try await withCheckedThrowingContinuation { cont in
            continuation = cont
            scanner.requestScan()
        }
    }

    func cancelScan() {
        selected?.cancelScan()
    }

    private func finish(_ result: Result<URL, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

extension ScannerService: ICDeviceBrowserDelegate {
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let scanner = device as? ICScannerDevice else { return }
        scanners.append(scanner)
        if selected == nil { select(scanner) }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        scanners.removeAll { $0 === device }
        if device === selected {
            selected = nil
            state = .searching
            finish(.failure(ScanError.failed(String(localized: "the scanner was disconnected"))))
            if let next = scanners.first { select(next) }
        }
    }
}

extension ScannerService: ICScannerDeviceDelegate {
    func didRemove(_ device: ICDevice) {}

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        if let error {
            state = .failed(String(localized: "Couldn't connect to the scanner: \(error.localizedDescription)"))
        }
    }

    func deviceDidBecomeReady(_ device: ICDevice) {
        guard let scanner = device as? ICScannerDevice else { return }
        let flatbed = NSNumber(value: ICScannerFunctionalUnitType.flatbed.rawValue)
        if scanner.selectedFunctionalUnit.type != .flatbed,
           scanner.availableFunctionalUnitTypes.contains(flatbed) {
            scanner.requestSelect(.flatbed)
        } else {
            state = .ready
        }
    }

    func scannerDevice(_ scanner: ICScannerDevice, didSelect functionalUnit: ICScannerFunctionalUnit, error: Error?) {
        if let error {
            state = .failed(String(localized: "Couldn't use the flatbed: \(error.localizedDescription)"))
        } else {
            state = .ready
        }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {
        if device === selected {
            state = .searching
            finish(.failure(ScanError.failed(String(localized: "the scanner was disconnected"))))
        }
    }

    func scannerDevice(_ scanner: ICScannerDevice, didScanTo url: URL) {
        scannedURL = url
    }

    func scannerDevice(_ scanner: ICScannerDevice, didCompleteScanWithError error: Error?) {
        state = .ready
        if let error {
            finish(.failure(ScanError.failed(error.localizedDescription)))
        } else if let url = scannedURL {
            finish(.success(url))
        } else {
            finish(.failure(ScanError.noImage))
        }
    }
}
