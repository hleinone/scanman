import Foundation

/// What a set can be exported as: the original scans with their text, or the document text
/// made anew as a PDF, as Markdown, or as a web page. The last three leave the page markers
/// out. Whichever are chosen go into one folder named after the document (`Export`).
enum ExportFormat: String, CaseIterable {
    /// The scanned pages as a PDF, with an invisible text layer to search and copy.
    case scansPDF
    /// The document text typeset on A4 pages, with its images and tables.
    case textPDF
    /// The document text as Markdown, its images in the shared images folder.
    case markdown
    /// The document text as a web page (index.html), its images in the shared images folder.
    case website

    var title: String {
        switch self {
        case .scansPDF: String(localized: "Searchable PDF of the Scans")
        case .textPDF: String(localized: "PDF from the Document Text")
        case .markdown: String(localized: "Markdown")
        case .website: String(localized: "Web Page (index.html)")
        }
    }

    var help: String {
        switch self {
        case .scansPDF:
            String(localized: "The original scanned pages as a PDF, with their text as an invisible layer so that the PDF can be searched and its text copied.")
        case .textPDF:
            String(localized: "The document text typeset anew on A4 pages, with its headings, images and tables, without the scans.")
        case .markdown:
            String(localized: "The document text as a Markdown file, with its images in the images folder next to it.")
        case .website:
            String(localized: "The document text as a web page that opens in any browser, with its images in the images folder next to it.")
        }
    }

    /// The file's name in the export folder, for a document titled `name` (as a file name).
    func fileName(name: String) -> String {
        switch self {
        case .scansPDF: String(localized: "\(name) (original).pdf")
        case .textPDF: name + ".pdf"
        case .markdown: name + ".md"
        case .website: "index.html"
        }
    }

    /// Markdown and the web page link to crops in the images folder, which they share.
    var usesImages: Bool { self == .markdown || self == .website }
}

/// One export: the chosen formats, written into a folder named after the document's title in
/// `destination`. Pure, unit tested.
struct Export: Equatable {
    var formats: Set<ExportFormat>
    var destination: URL
    /// The document's title as a file name (`Library.folderName`), never empty.
    var name: String

    init(formats: Set<ExportFormat>, destination: URL, title: String) {
        self.formats = formats
        self.destination = destination
        let name = Library.folderName(for: title)
        self.name = name.isEmpty ? String(localized: "Untitled") : name
    }

    /// The folder all the files go into.
    var folder: URL { destination.appendingPathComponent(name, isDirectory: true) }

    /// The chosen formats in the order they're listed and written.
    var orderedFormats: [ExportFormat] { ExportFormat.allCases.filter(formats.contains) }

    func file(_ format: ExportFormat) -> URL { folder.appendingPathComponent(format.fileName(name: name)) }

    /// The shared images folder, when a chosen format links to images.
    var imagesFolder: URL? {
        formats.contains(where: \.usesImages)
            ? folder.appendingPathComponent(RichExport.imagesFolderName, isDirectory: true) : nil
    }

    /// What the folder will hold, as shown in the export dialog: the files, then the images
    /// folder (with a trailing slash).
    var contents: [String] {
        orderedFormats.map { $0.fileName(name: name) } + (imagesFolder == nil ? [] : [RichExport.imagesFolderName + "/"])
    }
}

/// The export dialog's last choices, remembered for every set.
enum ExportSettings {
    static let formatsKey = "exportFormats"
    static let destinationKey = "exportDestination"
    static let defaultFormats: Set<ExportFormat> = [.textPDF]

    static var formats: Set<ExportFormat> {
        get {
            guard let raw = UserDefaults.standard.stringArray(forKey: formatsKey) else { return defaultFormats }
            let formats = Set(raw.compactMap(ExportFormat.init(rawValue:)))
            return formats.isEmpty ? defaultFormats : formats
        }
        set { UserDefaults.standard.set(ExportFormat.allCases.filter(newValue.contains).map(\.rawValue), forKey: formatsKey) }
    }

    /// The folder last exported into; nil until one was chosen (the set's own folder then).
    static var destination: URL? {
        get { UserDefaults.standard.string(forKey: destinationKey).map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: destinationKey) }
    }
}
