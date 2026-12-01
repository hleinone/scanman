import Foundation

/// What a set can be exported as: the original scans with their text, or the document text
/// made anew as a PDF, as Markdown with its images, or as a web site. The last three leave
/// the page markers out.
enum ExportFormat: CaseIterable {
    /// The scanned pages as a PDF, with an invisible text layer to search and copy.
    case scansPDF
    /// The document text typeset on A4 pages, with its images and tables.
    case textPDF
    /// A folder with the document text as Markdown and its images.
    case markdownFolder
    /// A folder with the document text as a web page (index.html) and its images.
    case websiteFolder

    var title: String {
        switch self {
        case .scansPDF: String(localized: "Searchable PDF of the Scans")
        case .textPDF: String(localized: "PDF from the Document Text")
        case .markdownFolder: String(localized: "Markdown and Images (Folder)")
        case .websiteFolder: String(localized: "Website (Folder)")
        }
    }

    var help: String {
        switch self {
        case .scansPDF:
            String(localized: "The original scanned pages as a PDF, with their text as an invisible layer so that the PDF can be searched and its text copied.")
        case .textPDF:
            String(localized: "The document text typeset anew on A4 pages, with its headings, images and tables, without the scans.")
        case .markdownFolder:
            String(localized: "A folder with the document text as a Markdown file and its images in a subfolder. The folder can be moved as a whole.")
        case .websiteFolder:
            String(localized: "A folder with the document text as a web page (index.html) and its images in a subfolder. The folder can be moved as a whole and opened in any browser.")
        }
    }

    /// Where the export goes, in the set's folder and named after the set (`name`, as a
    /// folder name): the file to show in Finder. A folder export's file (its Markdown or its
    /// web page) is in a folder of its own, next to an images folder.
    func output(in setFolder: URL, name: String) -> URL {
        switch self {
        case .scansPDF:
            setFolder.appendingPathComponent(name + ".pdf")
        case .textPDF:
            setFolder.appendingPathComponent(String(localized: "\(name) (text).pdf"))
        case .markdownFolder:
            setFolder.appendingPathComponent(String(localized: "\(name) (Markdown)"), isDirectory: true)
                .appendingPathComponent(name + ".md")
        case .websiteFolder:
            setFolder.appendingPathComponent(String(localized: "\(name) (website)"), isDirectory: true)
                .appendingPathComponent("index.html")
        }
    }
}
