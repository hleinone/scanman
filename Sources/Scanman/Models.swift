import Foundation
import CoreGraphics

/// One recognized line of text. `box` is normalized (0...1) with the origin at the
/// bottom-left of the page, which is what Vision returns and what PDF drawing uses.
struct TextLine: Codable, Hashable {
    var text: String
    var box: CGRect
    var confidence: Float
}

/// Result of checking that a page was captured fully and cleanly.
struct PageCheck: Codable, Hashable {
    enum Severity: String, Codable, Comparable {
        case ok, warning, error

        private var rank: Int { self == .ok ? 0 : self == .warning ? 1 : 2 }
        static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
    }

    enum Edge: String, Codable, CaseIterable {
        case top, bottom, left, right
    }

    struct Issue: Codable, Hashable {
        var severity: Severity
        var message: String
        var edge: Edge?
    }

    var issues: [Issue] = []
    /// Paper outline found in the scan, normalized, bottom-left origin. Nil if not found.
    var paperOutline: [CGPoint]?

    var worst: Severity { issues.map(\.severity).max() ?? .ok }
    var flaggedEdges: Set<Edge> { Set(issues.compactMap(\.edge)) }
}

struct Page: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var fileName: String
    var addedAt: Date = Date()
    /// Bumped whenever the image file changes so cached thumbnails are refreshed.
    var imageVersion: Int = 0
    var check: PageCheck?
    var ocrLines: [TextLine]?
    /// Text the user corrected by hand. When set, it replaces the OCR text.
    var editedText: String?
    /// Transcription from the optional Claude pass. Shown for comparison only; it reaches the
    /// export once the user picks Use AI Text (which copies it into `editedText`).
    var aiText: String?

    var isAnalyzed: Bool { check != nil }

    var recognizedText: String {
        ocrLines?.map(\.text).joined(separator: "\n") ?? ""
    }

    var finalText: String { editedText ?? recognizedText }

    /// What to store as `editedText` for a draft from the text editor: nothing if the draft
    /// is just the recognized text, so later OCR runs keep updating it.
    func editedText(forDraft draft: String) -> String? {
        draft == recognizedText ? nil : draft
    }

    /// The editor's draft after the page's text changed underneath it (OCR or a rescan
    /// finished). An untouched draft follows the new text; one the user has typed in is kept.
    static func draft(_ draft: String, afterFinalTextChangedFrom oldText: String, to newText: String) -> String {
        draft == oldText ? newText : draft
    }
}

/// Saved as `scanman.json` inside each document set folder. The order of `pages`
/// is the page order of the document.
struct SetManifest: Codable {
    var version: Int = 1
    var name: String
    var createdAt: Date = Date()
    /// Vision language code the set's pages are written in, or "" to detect it.
    /// Missing in manifests from before languages were per set; those mean Finnish.
    var ocrLanguage: String?
    var pages: [Page] = []
}
