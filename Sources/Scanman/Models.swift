import Foundation
import CoreGraphics

/// One recognized line of text. `box` is normalized (0...1) with the origin at the
/// bottom-left of the page, which is what Vision returns and what PDF drawing uses.
struct TextLine: Codable, Hashable {
    var text: String
    var box: CGRect
    var confidence: Float
    /// How thick the line's strokes are, relative to its height (`TextStyleAnalysis.stroke`):
    /// bold text is thicker. Missing until measured.
    var stroke: Double? = nil
    /// The text with emphasis found in the scan (**bold**, *italic*, <u>underline</u>), when
    /// any; used only with the experimental setting on (`AppSettings.detectEmphasis`).
    var styledText: String? = nil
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
        enum Kind: String, Codable, CaseIterable {
            case textAtEdge, inkAtEdge, tilted, blank, noText, hardToRead
        }

        var severity: Severity
        var kind: Kind
        var edge: Edge?
        /// For `.tilted`: the angle in whole degrees.
        var degrees: Int?
        /// Set when the user has looked at the page and dismissed this warning.
        var dismissed: Bool = false

        init(severity: Severity, kind: Kind, edge: Edge? = nil, degrees: Int? = nil) {
            self.severity = severity
            self.kind = kind
            self.edge = edge
            self.degrees = degrees
        }

        // Checks saved by earlier versions also have the message as it was then (`message`);
        // it's ignored, the text is made from `kind` in the current language.
        private enum CodingKeys: String, CodingKey { case severity, kind, edge, degrees, dismissed }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            severity = try c.decode(Severity.self, forKey: .severity)
            kind = try c.decode(Kind.self, forKey: .kind)
            edge = try c.decodeIfPresent(Edge.self, forKey: .edge)
            degrees = try c.decodeIfPresent(Int.self, forKey: .degrees)
            dismissed = try c.decodeIfPresent(Bool.self, forKey: .dismissed) ?? false
        }

        /// The message in the app's current language.
        var message: String { IssueText.text(kind, edge: edge, degrees: degrees) }
    }

    var issues: [Issue] = []
    /// Paper outline found in the scan, normalized, bottom-left origin. Nil if not found.
    var paperOutline: [CGPoint]?

    /// Issues the user hasn't dismissed. These decide the page's status and edge marks.
    var activeIssues: [Issue] { issues.filter { !$0.dismissed } }
    var dismissedCount: Int { issues.count - activeIssues.count }
    var worst: Severity { activeIssues.map(\.severity).max() ?? .ok }
    var flaggedEdges: Set<Edge> { Set(activeIssues.compactMap(\.edge)) }

    /// Same check with one issue dismissed or restored.
    mutating func setDismissed(_ dismissed: Bool, at index: Int) {
        guard issues.indices.contains(index) else { return }
        issues[index].dismissed = dismissed
    }
}

/// Text of the page-check messages. Whole sentences per edge, so each language can phrase
/// the edge naturally.
enum IssueText {
    static func text(_ kind: PageCheck.Issue.Kind, edge: PageCheck.Edge?, degrees: Int?) -> String {
        switch kind {
        case .textAtEdge:
            switch edge ?? .top {
            case .top: return String(localized: "Text runs into the top edge, so part of the page is probably cut off. Move the page and rescan.")
            case .bottom: return String(localized: "Text runs into the bottom edge, so part of the page is probably cut off. Move the page and rescan.")
            case .left: return String(localized: "Text runs into the left edge, so part of the page is probably cut off. Move the page and rescan.")
            case .right: return String(localized: "Text runs into the right edge, so part of the page is probably cut off. Move the page and rescan.")
            }
        case .inkAtEdge:
            switch edge ?? .top {
            case .top: return String(localized: "There is ink right at the top edge. Check that nothing is cut off there.")
            case .bottom: return String(localized: "There is ink right at the bottom edge. Check that nothing is cut off there.")
            case .left: return String(localized: "There is ink right at the left edge. Check that nothing is cut off there.")
            case .right: return String(localized: "There is ink right at the right edge. Check that nothing is cut off there.")
            }
        case .tilted:
            let degrees = degrees ?? 0
            return String(localized: "The page is tilted by about \(degrees)°. Straighten it against the scanner's corner mark and rescan.")
        case .blank:
            return String(localized: "The page looks blank. Check it was placed face down.")
        case .noText:
            return String(localized: "No text was found on this page.")
        case .hardToRead:
            return String(localized: "The text was hard to read, which is common for handwriting. Check and correct the text on the right.")
        }
    }
}

/// An image area on a page: a picture, photo, drawing, map or stamp to export as an image.
/// The text refers to it with an image tag line, `![caption](figure:ID)`.
struct Figure: Codable, Hashable, Identifiable {
    enum Source: String, Codable {
        /// Found by Claude along with the transcription.
        case ai
        /// Found by on-device detection. Added to the text like the others; removing it
        /// remembers it (`Page.dismissedFigures`) so reading the page again doesn't bring it back.
        case vision
        /// Drawn or kept by the user.
        case user
    }

    /// Short and unique within the set, so image tags stay readable.
    var id: String
    /// The area's four corners (normalized, origin top-left of the upright page image).
    /// (Areas saved by earlier versions also have their bounding box as `rect`; it's ignored.)
    var quad: Quad
    var source: Source
    var caption: String?

    /// The bounding box of the corners. Setting it makes the area that rectangle.
    var rect: CGRect {
        get { quad.boundingBox }
        set { quad = Quad(rect: newValue) }
    }

    init(id: String, quad: Quad, source: Source, caption: String? = nil) {
        self.id = id
        self.quad = quad
        self.source = source
        self.caption = caption
    }

    init(id: String, rect: CGRect, source: Source, caption: String? = nil) {
        self.init(id: id, quad: Quad(rect: rect), source: source, caption: caption)
    }

    static let idCharacters = Array("abcdefghijkmnpqrstuvwxyz23456789")

    static func newID(avoiding used: Set<String>) -> String {
        while true {
            let id = String((0..<6).map { _ in idCharacters.randomElement()! })
            if !used.contains(id) { return id }
        }
    }

    /// The same area after the page is turned a quarter turn.
    func rotated(clockwise: Bool) -> Figure {
        var copy = self
        copy.quad = quad.rotated(clockwise: clockwise)
        return copy
    }

    /// Intersection over union of two normalized rects.
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull, i.width > 0, i.height > 0 else { return 0 }
        let inter = i.width * i.height
        return inter / (a.width * a.height + b.width * b.height - inter)
    }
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
    /// Image areas on the page. Missing in manifests from before image areas.
    var figures: [Figure]?
    /// Detected areas the user removed: left out when the page is read again.
    var dismissedFigures: [Figure]?
    /// Which version of `TextStyleAnalysis` measured the lines (nil: none yet).
    var textStyleVersion: Int?

    var hasBeenRead: Bool { check != nil }

    var figureList: [Figure] { figures ?? [] }

    /// The page's text: the one edited by hand (or taken from Claude), else the recognized one.
    var text: String { editedText ?? recognizedText }

    /// What to store as `editedText` for a draft from the text editor: nothing if the draft
    /// is just the recognized text, so later OCR runs keep updating it.
    func editedText(forDraft draft: String) -> String? {
        draft == recognizedText ? nil : draft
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
    var textLanguage: String?
    var pages: [Page] = []
    /// The document text, once the set is combined.
    var document: CombinedDocument?
    /// The document's details (Tiedot), if any were set.
    var metadata: DocumentMetadata?

    /// `textLanguage` keeps its original key, so existing sets open unchanged. (Keys of earlier
    /// versions no longer used, such as `detectedFiguresInText`, are ignored.)
    enum CodingKeys: String, CodingKey {
        case version, name, createdAt, pages, document, metadata
        case textLanguage = "ocrLanguage"
    }
}
