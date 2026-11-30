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
        /// The message as it was when the check ran. Shown only for checks saved before
        /// `kind` existed; otherwise the text is built from `kind` in the current language.
        var message: String
        var edge: Edge?
        var kind: Kind?
        /// For `.tilted`: the angle in whole degrees.
        var degrees: Int?
        /// Set when the user has looked at the page and dismissed this warning.
        var dismissed: Bool = false

        init(severity: Severity, kind: Kind, edge: Edge? = nil, degrees: Int? = nil) {
            self.severity = severity
            self.kind = kind
            self.edge = edge
            self.degrees = degrees
            self.message = IssueText.text(kind, edge: edge, degrees: degrees)
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            severity = try c.decode(Severity.self, forKey: .severity)
            message = try c.decode(String.self, forKey: .message)
            edge = try c.decodeIfPresent(Edge.self, forKey: .edge)
            kind = try c.decodeIfPresent(Kind.self, forKey: .kind)
            degrees = try c.decodeIfPresent(Int.self, forKey: .degrees)
            dismissed = try c.decodeIfPresent(Bool.self, forKey: .dismissed) ?? false
        }

        /// The message in the app's current language.
        var displayMessage: String {
            if let kind { return IssueText.text(kind, edge: edge, degrees: degrees) }
            if let legacy = IssueText.recognize(message) {
                return IssueText.text(legacy.kind, edge: legacy.edge, degrees: legacy.degrees)
            }
            return message
        }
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
    static func text(_ kind: PageCheck.Issue.Kind, edge: PageCheck.Edge?, degrees: Int?, bundle: Bundle = .main) -> String {
        switch kind {
        case .textAtEdge:
            switch edge ?? .top {
            case .top: return String(localized: "Text runs into the top edge, so part of the page is probably cut off. Move the page and rescan.", bundle: bundle)
            case .bottom: return String(localized: "Text runs into the bottom edge, so part of the page is probably cut off. Move the page and rescan.", bundle: bundle)
            case .left: return String(localized: "Text runs into the left edge, so part of the page is probably cut off. Move the page and rescan.", bundle: bundle)
            case .right: return String(localized: "Text runs into the right edge, so part of the page is probably cut off. Move the page and rescan.", bundle: bundle)
            }
        case .inkAtEdge:
            switch edge ?? .top {
            case .top: return String(localized: "There is ink right at the top edge. Check that nothing is cut off there.", bundle: bundle)
            case .bottom: return String(localized: "There is ink right at the bottom edge. Check that nothing is cut off there.", bundle: bundle)
            case .left: return String(localized: "There is ink right at the left edge. Check that nothing is cut off there.", bundle: bundle)
            case .right: return String(localized: "There is ink right at the right edge. Check that nothing is cut off there.", bundle: bundle)
            }
        case .tilted:
            let degrees = degrees ?? 0
            return String(localized: "The page is tilted by about \(degrees)°. Straighten it against the scanner's corner mark and rescan.", bundle: bundle)
        case .blank:
            return String(localized: "The page looks blank. Check it was placed face down.", bundle: bundle)
        case .noText:
            return String(localized: "No text was found on this page.", bundle: bundle)
        case .hardToRead:
            return String(localized: "The text was hard to read, which is common for handwriting. Check and correct the text on the right.", bundle: bundle)
        }
    }

    /// Works out what a message saved by an older version was about, in any of the app's
    /// languages, so it can be shown in the current language with current wording.
    static func recognize(_ message: String) -> (kind: PageCheck.Issue.Kind, edge: PageCheck.Edge?, degrees: Int?)? {
        let older: [String: PageCheck.Issue.Kind] = [
            "The text was hard to read, which is common for handwriting. Check and correct the text below.": .hardToRead,
            "Tekstiä oli vaikea lukea, mikä on tavallista käsialalle. Tarkista ja korjaa teksti alla.": .hardToRead,
        ]
        if let kind = older[message] { return (kind, nil, nil) }
        if let degrees = tiltDegrees(in: message) { return (.tilted, nil, degrees) }

        for bundle in languageBundles {
            for kind in PageCheck.Issue.Kind.allCases where kind != .tilted {
                let edges: [PageCheck.Edge?] = (kind == .textAtEdge || kind == .inkAtEdge) ? PageCheck.Edge.allCases : [nil]
                for edge in edges where text(kind, edge: edge, degrees: nil, bundle: bundle) == message {
                    return (kind, edge, nil)
                }
            }
        }
        return nil
    }

    private static func tiltDegrees(in message: String) -> Int? {
        for pattern in [#"^The page is tilted by about (\d+)°"#, #"^Sivu on noin (\d+)° vinossa"#] {
            if let r = message.range(of: pattern, options: .regularExpression) {
                return Int(message[r].filter(\.isNumber))
            }
        }
        return nil
    }

    /// The main bundle plus each of its .lproj tables, so messages in any language match.
    private static let languageBundles: [Bundle] = {
        var bundles = [Bundle.main]
        for code in Bundle.main.localizations where code != "Base" {
            if let path = Bundle.main.path(forResource: code, ofType: "lproj"), let b = Bundle(path: path) {
                bundles.append(b)
            }
        }
        return bundles
    }()
}

/// An image area on a page: a picture, photo, drawing, map or stamp to export as an image.
/// The text refers to it with a placeholder line, `![caption](figure:ID)`.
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

    /// Short and unique within the set, so placeholders stay readable.
    var id: String
    /// The area's four corners (normalized, origin top-left of the upright page image).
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

    // Areas used to be rectangles (`rect`); those load as the same four corners. The bounding
    // box is still written as `rect`, so an earlier Scanman can open the set.
    private enum CodingKeys: String, CodingKey { case id, quad, rect, source, caption }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        if let quad = try c.decodeIfPresent(Quad.self, forKey: .quad) {
            self.quad = quad
        } else {
            quad = Quad(rect: try c.decode(CGRect.self, forKey: .rect))
        }
        source = try c.decode(Source.self, forKey: .source)
        caption = try c.decodeIfPresent(String.self, forKey: .caption)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(quad, forKey: .quad)
        try c.encode(rect, forKey: .rect)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(caption, forKey: .caption)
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
    /// Detected areas the user removed: left out when the page is read again, and offered
    /// back by Add Image.
    var dismissedFigures: [Figure]?
    /// Which version of `TextStyleAnalysis` measured the lines (nil: none yet).
    var textStyleVersion: Int?
    /// Legacy: from when lines could be joined per page, the text before joining. Pages are
    /// migrated back to that text when a set is opened (`DocumentSet.open`); never set now.
    var reflowedFrom: String?

    var hasBeenRead: Bool { check != nil }

    var figureList: [Figure] { figures ?? [] }

    /// The page's text from OCR: the recognized lines, except those inside a confirmed image
    /// area (text that's part of a picture, like a printed form or a sign), with a placeholder
    /// line for each confirmed area where it is on the page, tables as Markdown tables, and
    /// headings marked.
    var recognizedText: String {
        let lines = ocrLines ?? []
        let areas = confirmedFigures
        let kept = areas.isEmpty ? lines : lines.filter { !Self.isInside($0.box, areas) }
        // Tables (rows of cells that line up) become Markdown tables where their first line was.
        let tables = TableDetection.tables(in: kept.map { ($0.text, $0.box) })
        var tableOf: [Int: Int] = [:]
        for (t, table) in tables.enumerated() { for i in table.lineIndices { tableOf[i] = t } }
        // Headings (bold or larger, set-apart short lines) get Markdown hashes; a heading on
        // several lines becomes one.
        var headingOf: [Int: (level: Int, lines: [Int])] = [:]
        let others = kept.indices.filter { tableOf[$0] == nil }
        for heading in HeadingDetection.headings(in: others.map { (kept[$0].text, kept[$0].box, kept[$0].stroke) }) {
            let members = heading.lines.map { others[$0] }
            for m in members { headingOf[m] = (heading.level, members) }
        }
        var items: [(lines: [String], center: CGFloat)] = []
        var placedTables: Set<Int> = []
        for (i, line) in kept.enumerated() {
            if let t = tableOf[i] {
                if placedTables.insert(t).inserted { items.append((TableDetection.markdown(tables[t]), tables[t].top)) }
                continue
            }
            if let heading = headingOf[i] {
                // The whole heading goes where its first line is (in reading order).
                guard i == heading.lines.min() else { continue }
                let text = heading.lines.sorted { kept[$0].box.midY > kept[$1].box.midY }.map { kept[$0].text }
                    .joined(separator: " ")
                items.append(([String(repeating: "#", count: heading.level) + " " + text], 1 - line.box.midY))
                continue
            }
            let emphasis = AppSettings.detectEmphasis ? line.styledText : nil
            items.append(([emphasis ?? line.text], 1 - line.box.midY))
        }
        guard !areas.isEmpty else { return items.flatMap(\.lines).joined(separator: "\n") }
        // Each area's placeholder goes before the first item whose centre is below its top.
        var out = items.map(\.lines)
        let placements = areas.map { figure in
            (index: items.firstIndex { $0.center > figure.rect.minY } ?? items.count,
             line: Markdown.placeholder(id: figure.id, description: figure.caption ?? String(localized: "Image")),
             top: figure.rect.minY)
        }
        // Insert from the end so earlier indices stay valid; areas at the same place keep their order.
        for placement in placements.sorted(by: { ($0.index, $0.top) > ($1.index, $1.top) }) {
            out.insert([placement.line], at: placement.index)
        }
        return out.flatMap { $0 }.joined(separator: "\n")
    }

    /// Image areas that count: all of them (detected ones too, since they're no longer only
    /// suggested).
    var confirmedFigures: [Figure] { figureList }

    /// Recognized lines that lie inside a confirmed image area.
    var recognizedLinesInsideAreas: [String] {
        let areas = confirmedFigures
        guard !areas.isEmpty else { return [] }
        return (ocrLines ?? []).filter { Self.isInside($0.box, areas) }.map(\.text)
    }

    /// Whether a recognized line's box (normalized, origin bottom-left) lies mostly (60% or
    /// more of its area) inside one of the areas (origin top-left).
    static func isInside(_ box: CGRect, _ areas: [Figure]) -> Bool {
        let line = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
        let area = line.width * line.height
        guard area > 0 else { return false }
        return areas.contains { $0.quad.intersectionArea(with: line) >= 0.6 * area }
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
    var textLanguage: String?
    var pages: [Page] = []
    /// The whole set's text with lines joined into paragraphs, if made.
    var document: JoinedDocument?
    /// Set once detected areas from before they were added to the text automatically have
    /// been given their tags (`DocumentSet.open`).
    var detectedFiguresInText: Bool?
    /// The document's details (Tiedot), if any were set.
    var metadata: DocumentMetadata?

    /// `textLanguage` keeps its original key, so existing sets open unchanged.
    enum CodingKeys: String, CodingKey {
        case version, name, createdAt, pages, document, detectedFiguresInText, metadata
        case textLanguage = "ocrLanguage"
    }
}
