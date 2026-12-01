import Foundation
import CoreGraphics

/// A document set: one folder on disk holding page images in `pages/` and a
/// `scanman.json` manifest that records page order, check results and OCR text. The document
/// text is in `DocumentSet+Document.swift`, reading the pages in `DocumentSet+Reading.swift`
/// and image areas in `DocumentSet+Figures.swift`. Used on the main thread only; its work off
/// it (reading, AI, measuring) comes back to it to change the set.
@MainActor
final class DocumentSet: ObservableObject, Identifiable, Hashable {
    static let manifestName = "scanman.json"

    let id = UUID()
    // `pages`, `document`, `reading`, `improving`, `boundaryToCheck` and the queues below are
    // changed only by DocumentSet itself; its extensions are in files of their own, so their
    // setters can't be private.
    @Published private(set) var folder: URL
    @Published private(set) var name: String
    @Published var pages: [Page] { didSet { gapsCache = nil } }
    /// Language the pages are written in (Vision code, "" = detect). Used for OCR and AI.
    @Published private(set) var textLanguage: String
    /// The document text, once the set is combined (Viimeistely).
    @Published var document: CombinedDocument? { didSet { gapsCache = nil } }
    /// The document's details (Tiedot), as the user set them.
    @Published private(set) var metadata = DocumentMetadata()
    @Published var reading: Set<UUID> = []
    /// Pages whose image file isn't in `pages/` (removed outside the app, or on a drive that's
    /// out of reach). Their text is kept; `checkImages()` looks again.
    @Published private(set) var missingImages: Set<UUID> = []
    /// Pages being sent to (or waiting for) the Claude API.
    @Published var improving: Set<UUID> = []
    @Published var lastError: String?
    /// A page boundary for the document view to select (`BoundaryCheck`).
    @Published var boundaryToCheck: BoundaryCheck?

    private let createdAt: Date

    /// `pagesWithGaps`, kept until the pages or the document change (the views ask for it on
    /// every redraw, typing included).
    var gapsCache: [(page: UUID, number: Int, gaps: Int)]?

    /// Pages from Improve All with AI that haven't been sent yet, and how many are in flight.
    var aiQueue: [UUID] = []
    var aiQueueRunning = 0
    var aiQueueKey: String?
    static let aiQueueLimit = 2

    /// Pages read again or sent to Claude after combining, whose new text is to go into the
    /// document text when it arrives, with their text before.
    var documentRefreshes: [UUID: (kind: DocumentRefresh, previousText: String)] = [:]
    /// Called with the document as it was, after a page's section of it was replaced (for undo).
    var onDocumentSectionReplaced: ((CombinedDocument) -> Void)?

    var pagesFolder: URL { folder.appendingPathComponent("pages", isDirectory: true) }
    var manifestURL: URL { folder.appendingPathComponent(Self.manifestName) }

    nonisolated static func == (a: DocumentSet, b: DocumentSet) -> Bool { a.id == b.id }
    nonisolated func hash(into h: inout Hasher) { h.combine(id) }

    private init(folder: URL, manifest: SetManifest) {
        self.folder = folder
        self.name = manifest.name
        self.pages = manifest.pages
        self.textLanguage = manifest.textLanguage ?? AppSettings.defaultTextLanguage
        self.document = manifest.document
        self.metadata = manifest.metadata ?? DocumentMetadata()
        self.createdAt = manifest.createdAt
    }

    /// Opens the set in `folder`, creating an empty manifest if there is none.
    static func open(folder: URL) throws -> DocumentSet {
        let url = folder.appendingPathComponent(manifestName)
        var manifest: SetManifest
        if FileManager.default.fileExists(atPath: url.path) {
            manifest = try decoder.decode(SetManifest.self, from: Data(contentsOf: url))
        } else {
            manifest = SetManifest(name: folder.lastPathComponent)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let set = DocumentSet(folder: folder, manifest: manifest)
        // Drop pages whose file name isn't a plain name in `pages/`: a manifest from elsewhere
        // could point at any file, which Remove, Rescan or Rotate would then trash or delete.
        // Pages whose image is just missing are kept (with their text) and marked instead, since
        // the folder may only be out of reach for a moment.
        let before = set.pages.count
        set.pages.removeAll { !isPlainFileName($0.fileName) }
        set.checkImages()
        if set.pages.count != before || !FileManager.default.fileExists(atPath: url.path) {
            try set.save()
        }
        return set
    }

    func url(for page: Page) -> URL { pagesFolder.appendingPathComponent(page.fileName) }

    /// True for a file name with no folder parts, so it stays inside `pages/`.
    static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    func page(_ id: UUID) -> Page? { pages.first { $0.id == id } }

    func isImageMissing(_ id: UUID) -> Bool { missingImages.contains(id) }

    /// Looks again for every page's image file, e.g. when the set is shown.
    func checkImages() {
        let missing = Set(pages.filter { !FileManager.default.fileExists(atPath: url(for: $0).path) }.map(\.id))
        if missing != missingImages { missingImages = missing }
    }

    /// Checks one page's image file and updates `missingImages`. True if it's there.
    func imageExists(_ page: Page) -> Bool {
        let exists = FileManager.default.fileExists(atPath: url(for: page).path)
        if exists { missingImages.remove(page.id) } else { missingImages.insert(page.id) }
        return exists
    }

    /// Page `id`'s place in the page list (1-based), or nil. After combining, pages moved in
    /// the list keep their numbers in the document (`markerNumber(of:)`) until it's reordered.
    func listNumber(of id: UUID) -> Int? {
        pages.firstIndex { $0.id == id }.map { $0 + 1 }
    }

    /// The number page `id` is called by in dialogs, messages and the scan's label: its
    /// document marker's number once combined (`markerNumber(of:)`), its place in the list for
    /// a page not in the document (and before combining, when the two are the same).
    func shownNumber(of id: UUID) -> Int? {
        markerNumber(of: id) ?? listNumber(of: id)
    }

    // MARK: Saving

    /// Writes the manifest. Not when the set's folder is gone: the set may have just been moved
    /// to the Trash while a view still saves its typed text, and its folder isn't made again.
    func save() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: pagesFolder, withIntermediateDirectories: true)
        let manifest = SetManifest(name: name, createdAt: createdAt, textLanguage: textLanguage,
                                   pages: pages, document: document,
                                   metadata: metadata == DocumentMetadata() ? nil : metadata)
        try Self.encoder.encode(manifest).write(to: manifestURL, options: .atomic)
    }

    func saveReportingErrors() {
        do { try save() } catch { lastError = String(localized: "Couldn't save \(name): \(error.localizedDescription)") }
    }

    // MARK: Editing pages

    /// Adds an image as the last page. Scans are moved in; imported files are copied.
    @discardableResult
    func addPage(imageAt source: URL, move: Bool) throws -> Page {
        let fileName = try storeImage(source, move: move)
        let page = Page(fileName: fileName)
        pages.append(page)
        try save()
        return page
    }

    /// Replaces a page's image (a rescan) and clears its old check and text.
    @discardableResult
    func replaceImage(of id: UUID, with source: URL, move: Bool) throws -> Page {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return try addPage(imageAt: source, move: move) }
        let old = url(for: pages[index])
        let fileName = try storeImage(source, move: move)
        // To the Trash, as Remove Page does, so the old scan can still be found in Finder.
        try? FileManager.default.trashItem(at: old, resultingItemURL: nil)
        pages[index].fileName = fileName
        pages[index].imageVersion += 1
        // A refresh of the document asked for the old image is dropped; for the new scan it's
        // asked again (Replace in Document).
        documentRefreshes[id] = nil
        missingImages.remove(id)
        pages[index].check = nil
        pages[index].ocrLines = nil
        pages[index].editedText = nil
        pages[index].aiText = nil
        pages[index].figures = nil
        try save()
        return pages[index]
    }

    func rotate(_ id: UUID, clockwise: Bool) throws {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let old = url(for: pages[index])
        let image = try ImageFiles.load(old)
        guard let rotated = ImageFiles.rotate(image, clockwise: clockwise) else { throw ImageFileError.unreadable(old) }
        let fileName = UUID().uuidString + ".png"
        try ImageFiles.writePNG(rotated, to: pagesFolder.appendingPathComponent(fileName), dpi: ImageFiles.dpi(of: old))
        try? FileManager.default.trashItem(at: old, resultingItemURL: nil)
        pages[index].fileName = fileName
        pages[index].imageVersion += 1
        documentRefreshes[id] = nil
        pages[index].check = nil
        pages[index].ocrLines = nil
        pages[index].aiText = nil
        pages[index].figures = pages[index].figures?.map { $0.rotated(clockwise: clockwise) }
        try save()
    }

    func move(fromOffsets: IndexSet, toOffset: Int) {
        pages.move(fromOffsets: fromOffsets, toOffset: toOffset)
        saveReportingErrors()
    }

    func remove(_ id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let page = pages.remove(at: index)
        missingImages.remove(id)
        documentRefreshes[id] = nil
        // Move to the Trash rather than deleting, so a mistake can be undone in Finder.
        try? FileManager.default.trashItem(at: url(for: page), resultingItemURL: nil)
        saveReportingErrors()
    }

    func setEditedText(_ text: String?, for id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let before = Markdown.tagIDs(in: pages[index].text)
        pages[index].editedText = text
        let after = Markdown.tagIDs(in: pages[index].text)
        // A detected area whose tag line was deleted is dismissed, as if removed on the scan;
        // its tag coming back (Undo, paste) brings it back.
        for figure in pages[index].figureList where figure.source == .vision
            && before.contains(figure.id) && !after.contains(figure.id) {
            dismiss(figure.id, at: index)
        }
        for figure in pages[index].dismissedFigures ?? [] where after.contains(figure.id) && !before.contains(figure.id) {
            pages[index].dismissedFigures?.removeAll { $0.id == figure.id }
            pages[index].figures = pages[index].figureList + [figure]
        }
        saveReportingErrors()
    }

    /// Changes the set's text language. Pages already read keep their text until read again.
    func setTextLanguage(_ language: String) throws {
        guard language != textLanguage else { return }
        textLanguage = language
        try save()
    }

    /// Dismisses (or restores) one page-check warning the user has looked at.
    func setIssueDismissed(_ dismissed: Bool, page id: UUID, issue index: Int) {
        guard let p = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[p].check?.setDismissed(dismissed, at: index)
        saveReportingErrors()
    }

    func rename(to newName: String) throws {
        let clean = Library.folderName(for: newName)
        guard !clean.isEmpty, clean != folder.lastPathComponent else {
            name = newName
            try save()
            return
        }
        let target = folder.deletingLastPathComponent().appendingPathComponent(clean, isDirectory: true)
        if FileManager.default.fileExists(atPath: target.path) {
            throw NSError(domain: "Scanman", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "A set named \(clean) already exists.")])
        }
        try FileManager.default.moveItem(at: folder, to: target)
        // The stage remembered for the set goes with it to its new folder.
        let stage = savedStage
        savedStage = nil
        folder = target
        savedStage = stage
        name = newName
        try save()
    }

    func setMetadata(_ new: DocumentMetadata) {
        guard new != metadata else { return }
        metadata = new
        saveReportingErrors()
    }

    // MARK: Helpers

    private func storeImage(_ source: URL, move: Bool) throws -> String {
        try FileManager.default.createDirectory(at: pagesFolder, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
        let fileName = UUID().uuidString + "." + ext
        let target = pagesFolder.appendingPathComponent(fileName)
        if move {
            try FileManager.default.moveItem(at: source, to: target)
        } else {
            try FileManager.default.copyItem(at: source, to: target)
        }
        return fileName
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
