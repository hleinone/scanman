import Foundation
import CoreGraphics

/// A document set: one folder on disk holding page images in `pages/` and a
/// `scanman.json` manifest that records page order, check results and OCR text.
final class DocumentSet: ObservableObject, Identifiable, Hashable {
    static let manifestName = "scanman.json"
    /// Selection tag of the "Document text" row in the page list.
    static let documentRowID = UUID(uuidString: "00000000-0000-0000-0000-00000000D0C5")!

    /// The page list's selection after `added` joins the set: the new page only for a set's
    /// first page or when nothing is selected, so a scan or import finishing doesn't pull the
    /// user away from the page they're working on.
    static func selection(afterAdding added: UUID, current: UUID?, hadPages: Bool) -> UUID? {
        !hadPages || current == nil ? added : current
    }

    let id = UUID()
    @Published private(set) var folder: URL
    @Published private(set) var name: String
    @Published private(set) var pages: [Page]
    /// Language the pages are written in (Vision code, "" = detect). Used for OCR and AI.
    @Published private(set) var textLanguage: String
    /// The set's text with lines joined over all pages (Join Lines…), if made.
    @Published private(set) var document: JoinedDocument?
    /// The document's details (Tiedot), as the user set them.
    @Published private(set) var metadata = DocumentMetadata()
    @Published private(set) var reading: Set<UUID> = []
    /// Pages whose image file isn't in `pages/` (removed outside the app, or on a drive that's
    /// out of reach). Their text is kept; `checkImages()` looks again.
    @Published private(set) var missingImages: Set<UUID> = []
    /// Pages being sent to (or waiting for) the Claude API.
    @Published private(set) var improving: Set<UUID> = []
    @Published var lastError: String?

    private let createdAt: Date

    /// Pages from Improve All with AI that haven't been sent yet, and how many are in flight.
    private var aiQueue: [UUID] = []
    private var aiQueueRunning = 0
    private var aiQueueKey: String?
    private static let aiQueueLimit = 2

    var pagesFolder: URL { folder.appendingPathComponent("pages", isDirectory: true) }
    var manifestURL: URL { folder.appendingPathComponent(Self.manifestName) }

    static func == (a: DocumentSet, b: DocumentSet) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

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
        }
        let set = DocumentSet(folder: folder, manifest: manifest)
        var migrated = set.migratePerPageJoining()
        if manifest.detectedFiguresInText != true, set.addDetectedFiguresToText() > 0 { migrated = true }
        // Drop pages whose file name isn't a plain name in `pages/`: a manifest from elsewhere
        // could point at any file, which Remove, Rescan or Rotate would then trash or delete.
        // Pages whose image is just missing are kept (with their text) and marked instead, since
        // the folder may only be out of reach for a moment.
        // A document from before its pages were kept: keep them now, while they still match.
        if set.document != nil, set.document?.pageIDs == nil {
            set.document?.pageIDs = set.documentPageIDs
            migrated = true
        }
        let before = set.pages.count
        set.pages.removeAll { !isPlainFileName($0.fileName) }
        set.checkImages()
        if migrated || set.pages.count != before || !FileManager.default.fileExists(atPath: url.path) {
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
    private func imageExists(_ page: Page) -> Bool {
        let exists = FileManager.default.fileExists(atPath: url(for: page).path)
        if exists { missingImages.remove(page.id) } else { missingImages.insert(page.id) }
        return exists
    }

    // MARK: Saving

    func save() throws {
        try FileManager.default.createDirectory(at: pagesFolder, withIntermediateDirectories: true)
        let manifest = SetManifest(name: name, createdAt: createdAt, textLanguage: textLanguage,
                                   pages: pages, document: document, detectedFiguresInText: true,
                                   metadata: metadata == DocumentMetadata() ? nil : metadata)
        try Self.encoder.encode(manifest).write(to: manifestURL, options: .atomic)
    }

    private func saveReportingErrors() {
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

    /// True when rescanning the page would discard text the user corrected or got from AI.
    static func rescanLosesText(_ page: Page?) -> Bool {
        guard let page else { return false }
        return page.editedText != nil || page.aiText != nil
    }

    /// Replaces a page's image (a rescan) and clears its old check and text.
    @discardableResult
    func replaceImage(of id: UUID, with source: URL, move: Bool) throws -> Page {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return try addPage(imageAt: source, move: move) }
        let old = url(for: pages[index])
        let fileName = try storeImage(source, move: move)
        try? FileManager.default.removeItem(at: old)
        pages[index].fileName = fileName
        pages[index].imageVersion += 1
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
        try? FileManager.default.removeItem(at: old)
        pages[index].fileName = fileName
        pages[index].imageVersion += 1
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
        // Move to the Trash rather than deleting, so a mistake can be undone in Finder.
        try? FileManager.default.trashItem(at: url(for: page), resultingItemURL: nil)
        saveReportingErrors()
    }

    func setEditedText(_ text: String?, for id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let before = Self.figureIDs(in: pages[index].finalText)
        pages[index].editedText = text
        let after = Self.figureIDs(in: pages[index].finalText)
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

    static func figureIDs(in text: String) -> Set<String> {
        Set(text.components(separatedBy: "\n").compactMap(Markdown.figureID(inLine:)))
    }

    // MARK: Joined document text

    /// Fingerprint of the current page texts, compared with the joined document's.
    var pagesFingerprint: String {
        DocumentText.fingerprint(pages: pages.map { (id: $0.id, text: $0.finalText) })
    }

    /// True when pages have changed since their lines were joined.
    var documentIsStale: Bool {
        guard let document else { return false }
        return document.fingerprint != pagesFingerprint
    }

    /// The pages' texts in order, line by line, with page markers: the input of Join Lines.
    var combinedPageText: String {
        DocumentText.combine(pages: pages.map(\.finalText))
    }

    /// Joins the pages' lines into the document text when there's none yet, or when it's out of
    /// date and hasn't been edited by hand (then joining again loses nothing). Returns true if
    /// it joined.
    @discardableResult
    func joinLinesIfNeeded() -> Bool {
        // Combining is the user's step: only a document already made follows the pages.
        guard !pages.isEmpty, let document else { return false }
        if document.edited || !documentIsStale { return false }
        joinLines()
        return true
    }

    /// Joins the pages' lines over the whole set, replacing the document text. Hyphens at line
    /// ends are removed unless the spell checker knows the word with its hyphen.
    func joinLines() {
        setJoinedDocument(joinedPreview)
    }

    /// The pages' lines joined as combining would, without saving or combining the set.
    var joinedPreview: String {
        LineJoining.plan(combinedPageText, prefersHyphen: LineJoining.spellCheckerPreference(language: textLanguage)).result
    }

    /// Keeps the hand-edited document text although pages have changed since joining.
    func acceptDocumentAsIs() {
        guard var doc = document else { return }
        doc.fingerprint = pagesFingerprint
        document = doc
        saveReportingErrors()
    }

    /// Puts back an earlier document text (Undo of Join Again).
    func restoreDocument(_ doc: JoinedDocument?) {
        document = doc
        saveReportingErrors()
    }

    /// Saves a freshly joined document text, replacing any earlier one.
    func setJoinedDocument(_ text: String) {
        document = JoinedDocument(text: text, fingerprint: pagesFingerprint, pageIDs: pages.map(\.id))
        saveReportingErrors()
    }

    func setMetadata(_ new: DocumentMetadata) {
        guard new != metadata else { return }
        metadata = new
        saveReportingErrors()
    }

    /// The details for the exports, with the defaults filled in.
    var exportMetadata: DocumentMetadata { metadata.resolved(setName: name, textLanguage: textLanguage) }

    /// The set is combined: its document text exists, and is now the text that's edited
    /// (the pages' own texts are read-only).
    var isCombined: Bool { document != nil }

    /// The pages in the order the document's markers number them. A document joined before
    /// this was kept has as many pages as its highest marker, in the pages' current order.
    var documentPageIDs: [UUID] {
        if let ids = document?.pageIDs { return ids }
        guard let text = document?.text else { return pages.map(\.id) }
        let highest = text.components(separatedBy: "\n").compactMap(DocumentText.page(ofMarkerLine:)).max() ?? 1
        return Array(pages.map(\.id).prefix(highest))
    }

    /// Pages added after combining, not in the document text yet (in page order).
    var pagesNotInDocument: [UUID] {
        guard isCombined else { return [] }
        let inDocument = Set(documentPageIDs)
        return pages.map(\.id).filter { !inDocument.contains($0) }
    }

    /// Pages removed after combining whose sections are still in the document text.
    var removedPagesInDocument: [UUID] {
        guard isCombined else { return [] }
        let present = Set(pages.map(\.id))
        return documentPageIDs.filter { !present.contains($0) }
    }

    /// Lisää asiakirjaan: the new pages' texts, lines joined, go into the document text, each
    /// after the page before it, with its marker. Returns the document before, for undo.
    @discardableResult
    func addNewPagesToDocument() -> JoinedDocument? {
        guard var doc = document else { return nil }
        let new = pagesNotInDocument.compactMap { id in page(id).map { (id: id, text: joinedText(of: $0.finalText)) } }
        guard !new.isEmpty else { return nil }
        let before = doc
        let result = DocumentText.addingPages(new, to: doc.text, pageIDs: documentPageIDs, pageOrder: pages.map(\.id))
        doc.text = result.text
        doc.pageIDs = result.pageIDs
        doc.fingerprint = pagesFingerprint
        document = doc
        saveReportingErrors()
        return before
    }

    /// Poista asiakirjasta: removed pages' sections (and markers) go from the document text.
    @discardableResult
    func removeRemovedPagesFromDocument() -> JoinedDocument? {
        guard var doc = document else { return nil }
        let removed = removedPagesInDocument
        guard !removed.isEmpty else { return nil }
        let before = doc
        let result = DocumentText.removingPages(Set(removed), from: doc.text, pageIDs: documentPageIDs)
        doc.text = result.text
        doc.pageIDs = result.pageIDs
        doc.fingerprint = pagesFingerprint
        document = doc
        saveReportingErrors()
        return before
    }

    /// A page's text with its lines joined into paragraphs, as combining does.
    private func joinedText(of text: String) -> String {
        LineJoining.plan(text, prefersHyphen: LineJoining.spellCheckerPreference(language: textLanguage)).result
    }

    /// Each page's part of the document text (`DocumentText.pageSlices`); empty before combining.
    var documentSlices: [UUID: String] {
        guard let document else { return [:] }
        return DocumentText.pageSlices(of: document.text, pageIDs: documentPageIDs)
    }

    /// The document marker number of page `id` (1-based), or nil.
    func documentPageNumber(of id: UUID) -> Int? {
        documentPageIDs.firstIndex(of: id).map { $0 + 1 }
    }

    /// After combining, page `id`'s part of the document text set to `text` as it is (gaps
    /// filled in it), the markers and the rest kept.
    func setDocumentSlice(of id: UUID, to text: String) {
        guard let doc = document, let number = documentPageNumber(of: id),
              let new = DocumentText.replacingPageSlice(page: number, in: doc.text, with: text) else { return }
        saveDocumentText(new)
    }

    /// Whether a paragraph of the page before page `id` continues into it, so replacing the
    /// page's part may repeat or leave out words at the boundary (`paragraphContinuesFromPrevious`).
    func paragraphContinuesIntoPage(_ id: UUID, pageText: String? = nil) -> Bool {
        guard let number = documentPageNumber(of: id), number > 1, let page = page(id),
              let previous = documentSlices[documentPageIDs[number - 2]] else { return false }
        return DocumentText.paragraphContinuesFromPrevious(pageText: pageText ?? page.finalText, previousPart: previous)
    }

    /// The page boundary to check after a page's part of the document was replaced while a
    /// paragraph continued across it: the document view selects it.
    struct BoundaryCheck: Equatable {
        var page: Int
        var token: Int
    }
    @Published private(set) var boundaryToCheck: BoundaryCheck?

    /// After combining, a new image area drawn on page `pageID`'s scan: its tag goes into the
    /// page's part of the document text, where the area is on the page.
    @discardableResult
    func addFigureToDocument(_ rect: CGRect, id: String? = nil, page pageID: UUID) -> String? {
        guard let page = page(pageID), let doc = document, let number = documentPageNumber(of: pageID) else { return nil }
        let lines = doc.text.components(separatedBy: "\n")
        let section = Self.documentSection(page: number, in: lines)
        let local = Array(lines[section])
        let at = section.lowerBound + insertionIndex(for: Figure(id: "", rect: rect, source: .user), on: page, lines: local)
        return addImageFromDocument(rect: rect, id: id, beforeLine: at, page: pageID)
    }

    /// How a page's new text is to go into the document text when it arrives (after combining).
    enum DocumentRefresh { case readAgain, ai }
    private var documentRefreshes: [UUID: (kind: DocumentRefresh, previousText: String)] = [:]
    /// Called with the document as it was, after a page's part of it was replaced (for undo).
    var onDocumentSliceReplaced: ((JoinedDocument) -> Void)?

    /// Lue uudelleen after combining: the page is read again and its part of the document text
    /// replaced with the new text. While it's already being read (just rescanned), its result
    /// is used.
    func readAgainIntoDocument(_ id: UUID) {
        guard let page = page(id) else { return }
        documentRefreshes[id] = (.readAgain, page.finalText)
        if !reading.contains(id) { read(id) }
    }

    /// Paranna tekoälyllä after combining: Claude's text replaces the page's part of the
    /// document text.
    func improveWithAIIntoDocument(_ id: UUID, apiKey: String) {
        guard let page = page(id) else { return }
        documentRefreshes[id] = (.ai, page.finalText)
        improveWithAI(id, apiKey: apiKey)
    }

    /// The page's new text arrived: into the document, if it was asked for.
    private func refreshDocument(_ id: UUID, kind: DocumentRefresh, with text: String) {
        guard let refresh = documentRefreshes[id], refresh.kind == kind else { return }
        documentRefreshes[id] = nil
        let crossing = paragraphContinuesIntoPage(id, pageText: refresh.previousText)
        if let before = replaceDocumentSlice(of: id, with: text, previousPageText: refresh.previousText) {
            onDocumentSliceReplaced?(before)
            if crossing, let number = documentPageNumber(of: id) {
                boundaryToCheck = BoundaryCheck(page: number, token: (boundaryToCheck?.token ?? 0) + 1)
            }
        }
    }

    /// Lue uudelleen or Paranna tekoälyllä after combining: page `id`'s part of the document
    /// text is replaced by `pageText` with its lines joined; the markers and the rest of the
    /// document stay as they are. `previousPageText` is the page's text before it was read
    /// again: if the document was up to date with that, it is up to date now too. Returns the
    /// document before, for undo, or nil if nothing was replaced (no document, or the page's
    /// marker was deleted).
    @discardableResult
    func replaceDocumentSlice(of id: UUID, with pageText: String, previousPageText: String) -> JoinedDocument? {
        guard var doc = document, let number = documentPageNumber(of: id) else { return nil }
        let joined = LineJoining.plan(pageText, prefersHyphen: LineJoining.spellCheckerPreference(language: textLanguage)).result
        guard let text = DocumentText.replacingPageSlice(page: number, in: doc.text, with: joined) else { return nil }
        let before = doc
        doc.text = text
        let previous = DocumentText.fingerprint(pages: pages.map { (id: $0.id, text: $0.id == id ? previousPageText : $0.finalText) })
        if doc.fingerprint == previous { doc.fingerprint = pagesFingerprint }
        document = doc
        saveReportingErrors()
        return before
    }

    /// Saves the user's edits to the joined document text.
    func saveDocumentText(_ text: String) {
        guard var doc = document, doc.text != text else { return }
        doc.text = text
        doc.edited = true
        document = doc
        saveReportingErrors()
    }

    /// Pages whose text still has [?] gaps: (page number, gap count).
    /// After combining, the gaps in each page's part of the document text.
    var pagesWithGaps: [(number: Int, gaps: Int)] {
        let slices = documentSlices
        return pages.enumerated().compactMap { index, page in
            let gaps = Gaps.count(in: slices[page.id] ?? page.finalText)
            return gaps > 0 ? (index + 1, gaps) : nil
        }
    }

    /// Lines used to be joined per page, which broke words and paragraphs that continue on
    /// the next page. Put such pages back to their line-by-line text. Returns true if any.
    /// Detected areas used to be only suggested, outside the text, until kept. Now they're in
    /// the text like any other area: those left from before get their tags. Returns how many.
    @discardableResult
    func addDetectedFiguresToText() -> Int {
        var count = 0
        for index in pages.indices {
            for figure in pages[index].figureList where figure.source == .vision {
                insertPlaceholder(for: figure.id, at: index)
                count += 1
            }
            if pages[index].figureList.contains(where: { $0.source == .vision }) { dropRecognizedTextInsideAreas(at: index) }
        }
        return count
    }

    private func migratePerPageJoining() -> Bool {
        var changed = false
        for index in pages.indices {
            guard let original = pages[index].reflowedFrom else { continue }
            pages[index].editedText = pages[index].editedText(forDraft: original)
            pages[index].reflowedFrom = nil
            changed = true
        }
        return changed
    }

    /// Changes the set's text language. Pages already read keep their text until read again.
    func setLanguage(_ language: String) throws {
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
        folder = target
        name = newName
        try save()
    }

    // MARK: Reading (page check + OCR)

    func read(_ id: UUID) {
        guard let page = page(id), !reading.contains(id), imageExists(page) else { return }
        reading.insert(id)
        let imageURL = url(for: page)
        let version = page.imageVersion
        let language = textLanguage
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result { try PageAnalyzer.analyze(imageURL: imageURL, language: language) }
            await self?.finishReading(id: id, version: version, result: result)
        }
    }

    @MainActor
    private func finishReading(id: UUID, version: Int, result: Result<PageAnalyzer.Analysis, Error>) {
        reading.remove(id)
        guard let index = pages.firstIndex(where: { $0.id == id }),
              pages[index].imageVersion == version else { return }
        switch result {
        case .success(let analysis):
            pages[index].check = analysis.check
            pages[index].ocrLines = analysis.lines
            pages[index].textStyleVersion = TextStyleAnalysis.version
            var ids = figureIDs
            let before = Set(pages[index].figureList.map(\.id))
            pages[index].figures = Self.figures(pages[index].figureList, withDetected: analysis.figureSuggestions,
                                                dismissed: pages[index].dismissedFigures ?? [], ids: &ids)
            // New detected areas go into the text (hand-edited text too: it's only an addition).
            let added = pages[index].figureList.filter { !before.contains($0.id) }
            for figure in added { insertPlaceholder(for: figure.id, at: index) }
            if !added.isEmpty { dropRecognizedTextInsideAreas(at: index) }
            saveReportingErrors()
            refreshDocument(id, kind: .readAgain, with: pages[index].recognizedText)
        case .failure(let error):
            documentRefreshes[id] = nil
            lastError = String(localized: "Couldn't read page \(index + 1): \(error.localizedDescription)")
        }
    }

    func readUnreadPages() {
        for page in pages where !page.hasBeenRead { read(page.id) }
    }

    /// Pages read before text styles were measured get them now, from their scans, without
    /// reading the text again (so headings can be found in their automatic text).
    func measureTextStyles() {
        for page in pages where !(page.ocrLines ?? []).isEmpty && page.textStyleVersion != TextStyleAnalysis.version
            && !missingImages.contains(page.id) {
            let url = url(for: page), id = page.id, version = page.imageVersion, lines = page.ocrLines!
            Task.detached(priority: .utility) { [weak self] in
                guard let image = try? ImageFiles.load(url) else { return }
                let measured = TextStyleAnalysis.measured(lines, in: image)
                await self?.finishMeasuring(id: id, version: version, was: lines, measured: measured)
            }
        }
    }

    @MainActor
    private func finishMeasuring(id: UUID, version: Int, was lines: [TextLine], measured: [TextLine]) {
        // Only if nothing has read the page in the meantime.
        guard let index = pages.firstIndex(where: { $0.id == id }),
              pages[index].imageVersion == version, pages[index].ocrLines == lines else { return }
        pages[index].ocrLines = measured
        pages[index].textStyleVersion = TextStyleAnalysis.version
        saveReportingErrors()
    }

    func readAllAgain() {
        for page in pages { read(page.id) }
    }

    // MARK: AI transcription (optional, Claude API)

    /// Sends one page to Claude. The OCR (or edited) text goes along as a hint.
    func improveWithAI(_ id: UUID, apiKey: String) {
        guard !improving.contains(id) else { return }
        startAI(id, apiKey: apiKey, fromQueue: false)
    }

    /// Sends every page that has no AI text yet, at most two at a time.
    func improveAllWithAI(apiKey: String) {
        let ids = pages.filter { $0.aiText == nil && !improving.contains($0.id) && !missingImages.contains($0.id) }.map(\.id)
        guard !ids.isEmpty else { return }
        aiQueueKey = apiKey
        aiQueue.append(contentsOf: ids)
        improving.formUnion(ids)
        pumpAIQueue()
    }

    /// Pages that Improve All with AI would send.
    var pagesNeedingAI: Int {
        pages.filter { $0.aiText == nil && !improving.contains($0.id) && !missingImages.contains($0.id) }.count
    }

    private func pumpAIQueue() {
        guard let apiKey = aiQueueKey else { return }
        while aiQueueRunning < Self.aiQueueLimit, !aiQueue.isEmpty {
            let id = aiQueue.removeFirst()
            guard page(id) != nil else { improving.remove(id); continue }
            aiQueueRunning += 1
            startAI(id, apiKey: apiKey, fromQueue: true)
        }
        if aiQueue.isEmpty && aiQueueRunning == 0 { aiQueueKey = nil }
    }

    private func startAI(_ id: UUID, apiKey: String, fromQueue: Bool) {
        guard let page = page(id) else {
            improving.remove(id)
            if fromQueue { aiQueueRunning -= 1; pumpAIQueue() }
            return
        }
        improving.insert(id)
        let imageURL = url(for: page)
        let version = page.imageVersion
        let draft = page.finalText
        let language = textLanguage
        Task.detached(priority: .userInitiated) { [weak self] in
            let result: Result<ClaudeTranscriber.Transcription, Error>
            do {
                result = .success(try await ClaudeTranscriber.transcribe(
                    imageURL: imageURL, draft: draft, language: language, apiKey: apiKey))
            } catch {
                result = .failure(error)
            }
            await self?.finishAI(id: id, version: version, result: result, fromQueue: fromQueue)
        }
    }

    @MainActor
    private func finishAI(id: UUID, version: Int, result: Result<ClaudeTranscriber.Transcription, Error>, fromQueue: Bool) {
        improving.remove(id)
        if fromQueue {
            aiQueueRunning -= 1
            pumpAIQueue()
        }
        guard let index = pages.firstIndex(where: { $0.id == id }),
              pages[index].imageVersion == version else { return }
        switch result {
        case .success(let transcription):
            var ids = figureIDs
            let applied = Self.applying(transcription, to: pages[index], keeping: document?.text ?? "", ids: &ids)
            pages[index].figures = applied.figures
            // Detected areas Claude didn't mark itself keep their tags in its text too.
            var text = applied.text
            for figure in applied.figures where figure.source == .vision && !Self.lines(text, referTo: figure.id) {
                let lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
                let placeholder = Markdown.placeholder(id: figure.id, description: figure.caption ?? String(localized: "Image"))
                text = Self.inserting(placeholder, at: insertionIndex(for: figure, on: pages[index], lines: lines), into: lines)
            }
            pages[index].aiText = text
            saveReportingErrors()
            refreshDocument(id, kind: .ai, with: text)
        case .failure(let error):
            documentRefreshes[id] = nil
            lastError = String(localized: "Couldn't improve page \(index + 1) with AI: \(error.localizedDescription)")
        }
    }

    // MARK: Image areas

    /// Every figure id used in the set, so new ones don't clash.
    var figureIDs: Set<String> { Set(pages.flatMap { $0.figureList.map(\.id) }) }

    /// The page's figures with newly detected areas added: ones that overlap an area already
    /// there, or one the user removed (`dismissed`), are left out.
    static func figures(_ current: [Figure], withDetected detected: [CGRect], dismissed: [Figure],
                        ids: inout Set<String>) -> [Figure] {
        var figures = current
        for rect in detected where !(figures + dismissed).contains(where: { Figure.overlap($0.rect, rect) > 0.3 }) {
            let id = Figure.newID(avoiding: ids)
            ids.insert(id)
            figures.append(Figure(id: id, rect: rect, source: .vision))
        }
        return figures
    }

    /// Claude's transcription for a page: `figure:N` placeholders become figure ids, and the
    /// boxes become the page's AI figures. Earlier AI figures go, unless the page's own text
    /// or `documentText` still uses them; suggestions overlapping an AI figure go too.
    static func applying(_ transcription: ClaudeTranscriber.Transcription, to page: Page, keeping documentText: String,
                         ids: inout Set<String>) -> (text: String, figures: [Figure]) {
        let inUse = Set((page.editedText ?? "").components(separatedBy: "\n").compactMap(Markdown.figureID(inLine:))
            + documentText.components(separatedBy: "\n").compactMap(Markdown.figureID(inLine:)))
        var figures = page.figureList.filter { $0.source == .user || ($0.source == .ai && inUse.contains($0.id)) }
        let detected = page.figureList.filter { $0.source == .vision }
        var numbers: [String: String] = [:]
        for figure in transcription.figures {
            let id = Figure.newID(avoiding: ids)
            ids.insert(id)
            numbers[String(figure.number)] = id
            let caption = figure.description.trimmingCharacters(in: .whitespaces)
            figures.append(Figure(id: id, rect: figure.rect, source: .ai, caption: caption.isEmpty ? nil : caption))
        }
        let aiRects = figures.filter { $0.source == .ai }.map(\.rect)
        // Detected areas stay, unless one of Claude's is the same picture.
        figures += detected.filter { s in inUse.contains(s.id) || !aiRects.contains { Figure.overlap($0, s.rect) > 0.3 } }
        let text = transcription.text.components(separatedBy: "\n").map { line -> String in
            guard let number = Markdown.figureID(inLine: line), let id = numbers[number],
                  let description = Markdown.image(inLine: line)?.description else { return line }
            return Markdown.placeholder(id: id, description: description)
        }.joined(separator: "\n")
        return (text, figures)
    }

    // MARK: Editing image areas

    /// A page's image areas and the texts that refer to them, for undo.
    struct FigureSnapshot {
        var figures: [Figure]?
        var dismissed: [Figure]?
        var editedText: String?
        var aiText: String?
        var document: JoinedDocument?
    }

    func figureSnapshot(_ pageID: UUID) -> FigureSnapshot? {
        guard let page = page(pageID) else { return nil }
        return FigureSnapshot(figures: page.figures, dismissed: page.dismissedFigures, editedText: page.editedText, aiText: page.aiText, document: document)
    }

    func restore(_ snapshot: FigureSnapshot, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return }
        pages[index].figures = snapshot.figures
        pages[index].dismissedFigures = snapshot.dismissed
        pages[index].editedText = snapshot.editedText
        pages[index].aiText = snapshot.aiText
        document = snapshot.document
        saveReportingErrors()
    }

    /// A new image area drawn by the user; its placeholder goes into the page's text at the
    /// line nearest the area's top, unless the text already has a tag for `id`. Returns the
    /// figure's id.
    @discardableResult
    func addFigure(_ rect: CGRect, id given: String? = nil, page pageID: UUID) -> String? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        // A given id is one whose tag is already in the text (Add Image, or a typed tag).
        let id = given ?? Figure.newID(avoiding: figureIDs)
        pages[index].figures = pages[index].figureList + [Figure(id: id, rect: rect, source: .user)]
        let final = insertPlaceholder(for: id, at: index)
        dropRecognizedTextInsideAreas(at: index)
        saveReportingErrors()
        return final
    }

    /// A moved or resized area.
    func updateFigure(_ id: String, rect: CGRect, page pageID: UUID) {
        updateFigure(id, quad: Quad(rect: rect), page: pageID)
    }

    /// An area whose corners were moved.
    func updateFigure(_ id: String, quad: Quad, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }),
              let f = pages[index].figureList.firstIndex(where: { $0.id == id }) else { return }
        var figures = pages[index].figureList
        figures[f].quad = quad
        pages[index].figures = figures
        dropRecognizedTextInsideAreas(at: index)
        saveReportingErrors()
    }

    /// Add Image: a new tag before line `line` of the page's text, with its area right away at
    /// an estimated place for the user to adjust. A removed detected area near that place is
    /// taken back; otherwise the area spans the text column from where that line is on the scan,
    /// a quarter of the page tall. The text isn't trimmed for the area (it's only a guess).
    /// Returns the new figure's id.
    @discardableResult
    func addImage(beforeLine line: Int, page pageID: UUID) -> String? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        let page = pages[index]
        var lines = page.finalText.isEmpty ? [] : page.finalText.components(separatedBy: "\n")
        let at = min(max(line, 0), lines.count)
        let id = newFigureID(also: page.finalText)
        let figure = estimatedFigure(id: id, top: Self.estimatedTop(beforeLine: at, of: lines, on: page), at: index)
        lines.insert(Markdown.placeholder(id: id, description: String(localized: "Image")), at: at)
        pages[index].figures = pages[index].figureList + [figure]
        pages[index].editedText = page.editedText(forDraft: lines.joined(separator: "\n"))
        saveReportingErrors()
        return id
    }

    /// An id used nowhere in the set, nor in `text`, nor by a dismissed area.
    private func newFigureID(also text: String) -> String {
        Figure.newID(avoiding: figureIDs.union(pages.flatMap { ($0.dismissedFigures ?? []).map(\.id) })
            .union(Self.figureIDs(in: text)).union(Self.figureIDs(in: document?.text ?? "")))
    }

    /// A new image's area on page `index` from `top` down: a removed detected area near there
    /// (taken back), else the text column, a quarter of the page tall.
    private func estimatedFigure(id: String, top: CGFloat, at index: Int) -> Figure {
        let page = pages[index]
        if let near = (page.dismissedFigures ?? []).filter({ abs($0.rect.minY - top) < 0.12 })
            .min(by: { abs($0.rect.minY - top) < abs($1.rect.minY - top) }) {
            pages[index].dismissedFigures?.removeAll { $0.id == near.id }
            if pages[index].dismissedFigures?.isEmpty == true { pages[index].dismissedFigures = nil }
            return Figure(id: id, quad: near.quad, source: .vision, caption: near.caption)
        }
        return Figure(id: id, rect: Self.estimatedArea(top: top, on: page), source: .user)
    }

    // MARK: Image areas from the document text

    /// The lines of page `number`'s part of the document text (1-based), and where they start.
    static func documentSection(page number: Int, in lines: [String]) -> Range<Int> {
        var start = 0, end = lines.count
        for (i, line) in lines.enumerated() {
            guard let page = DocumentText.page(ofMarkerLine: line) else { continue }
            if page <= number { start = i + 1 } else { end = i; break }
        }
        return start..<max(start, end)
    }

    /// An image area made from the document text, on page `pageID`: drawn on the scan (`rect`),
    /// or estimated from where line `line` of the document text is on that page. A tag `id`
    /// already in the document text gets the area; otherwise a new tag goes before `line`.
    /// The page's own text gets the tag too. A document text not edited by hand is joined
    /// again from the pages instead; one edited by hand stays up to date if it was.
    @discardableResult
    func addImageFromDocument(rect: CGRect?, id given: String? = nil, beforeLine line: Int, page pageID: UUID) -> String? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }), var doc = document else { return nil }
        let wasCurrent = !documentIsStale
        var lines = doc.text.components(separatedBy: "\n")
        let at = min(max(line, 0), lines.count)
        let id = given ?? newFigureID(also: pages[index].finalText)
        let figure: Figure
        if let rect {
            figure = Figure(id: id, rect: rect, source: .user)
        } else {
            let section = Self.documentSection(page: documentPageNumber(of: pageID) ?? index + 1, in: lines)
            let local = Array(lines[section])
            let top = Self.estimatedTop(beforeLine: min(max(at - section.lowerBound, 0), local.count), of: local, on: pages[index])
            figure = estimatedFigure(id: id, top: top, at: index)
        }
        pages[index].figures = pages[index].figureList + [figure]
        let final = insertPlaceholder(for: id, at: index, adopting: given == nil)
        if rect != nil { dropRecognizedTextInsideAreas(at: index) }
        if doc.edited {
            if given == nil {
                lines.insert(Markdown.placeholder(id: final, description: String(localized: "Image")), at: at)
                doc.text = lines.joined(separator: "\n")
            }
            if wasCurrent { doc.fingerprint = pagesFingerprint }
            document = doc
            saveReportingErrors()
        } else {
            joinLines()
        }
        return final
    }

    /// After an area was changed from the document text: a document text not edited by hand
    /// follows the pages; one edited by hand stays up to date if it was.
    func documentFollowsAreaChange(wasCurrent: Bool) {
        guard let doc = document else { return }
        if !doc.edited { joinLines() } else if wasCurrent { acceptDocumentAsIs() }
    }

    /// Where on the scan (normalized, from the top) the text before line `at` ends: below the
    /// nearest line above that matches a recognized line (or an image tag's area), else above
    /// the nearest one below, else in proportion.
    static func estimatedTop(beforeLine at: Int, of lines: [String], on page: Page) -> CGFloat {
        func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let ocr = (page.ocrLines ?? []).map { (key: key($0.text), top: 1 - $0.box.maxY, bottom: 1 - $0.box.minY) }
        func span(_ i: Int) -> (top: CGFloat, bottom: CGFloat)? {
            if let id = Markdown.figureID(inLine: lines[i]), let figure = page.figureList.first(where: { $0.id == id }) {
                return (figure.rect.minY, figure.rect.maxY)
            }
            let k = key(lines[i])
            guard k.count >= 3 else { return nil }
            // A paragraph of joined lines: from its first recognized line to its last.
            let inside = ocr.filter { $0.key.count >= 6 && k.contains($0.key) }
            if inside.count >= 2, let first = inside.min(by: { $0.top < $1.top }), let last = inside.max(by: { $0.bottom < $1.bottom }) {
                return (first.top, last.bottom)
            }
            return ocr.first { $0.key == k || (min($0.key.count, k.count) >= 6 && ($0.key.hasPrefix(k) || k.hasPrefix($0.key))) }
                .map { ($0.top, $0.bottom) }
        }
        for i in stride(from: at - 1, through: 0, by: -1) { if let s = span(i) { return min(s.bottom + 0.01, 1) } }
        if at < lines.count { for i in at..<lines.count { if let s = span(i) { return max(s.top - 0.01, 0) } } }
        return lines.isEmpty ? 0.1 : 0.1 + 0.8 * CGFloat(at) / CGFloat(lines.count)
    }

    /// A new image's estimated area: the text column's width, from `top`, a quarter of the page
    /// tall, kept on the page.
    static func estimatedArea(top: CGFloat, on page: Page) -> CGRect {
        let boxes = (page.ocrLines ?? []).map(\.box).filter { $0.width > 0.2 }
        let left = boxes.map(\.minX).min() ?? 0.1, right = boxes.map(\.maxX).max() ?? 0.9
        let height: CGFloat = 0.25
        let y = min(max(top, 0.02), 0.98 - height)
        return CGRect(x: left, y: y, width: max(right - left, 0.2), height: height)
    }

    /// Brings back a detected area the user removed, with its tag at its place in the text.
    func restoreDetectedFigure(_ id: String, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }),
              let figure = pages[index].dismissedFigures?.first(where: { $0.id == id }) else { return }
        pages[index].dismissedFigures?.removeAll { $0.id == id }
        if pages[index].dismissedFigures?.isEmpty == true { pages[index].dismissedFigures = nil }
        pages[index].figures = pages[index].figureList + [figure]
        insertPlaceholder(for: id, at: index)
        dropRecognizedTextInsideAreas(at: index)
        saveReportingErrors()
    }


    /// Sovita kulmat: moves the area's corners onto the edges of the photo or card Vision finds
    /// there, if it finds one close to the area. Returns false when it finds none.
    @discardableResult
    func fitFigureCorners(_ id: String, page pageID: UUID) -> Bool {
        guard let page = page(pageID), let figure = page.figureList.first(where: { $0.id == id }),
              let image = try? ImageFiles.load(url(for: page)),
              let quad = QuadImage.detectedQuad(in: image, near: figure.quad) else { return false }
        updateFigure(id, quad: quad, page: pageID)
        return true
    }

    /// Removes an area and its placeholders from the page's texts and the document text.
    func removeFigure(_ id: String, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return }
        let text = pages[index].finalText
        dismiss(id, at: index)
        if Self.lines(text, referTo: id) {
            pages[index].editedText = pages[index].editedText(forDraft: Self.removingPlaceholders(of: id, from: text))
        }
        saveReportingErrors()
    }

    /// Takes the area off the page (a detected one is remembered as dismissed) and its tags out
    /// of Claude's text and the document text. The page's own text is the caller's.
    private func dismiss(_ id: String, at index: Int) {
        if let figure = pages[index].figureList.first(where: { $0.id == id }), figure.source == .vision {
            pages[index].dismissedFigures = (pages[index].dismissedFigures ?? []).filter { $0.id != id } + [figure]
        }
        pages[index].figures = pages[index].figureList.filter { $0.id != id }
        let page = pages[index]
        if let ai = page.aiText, Self.lines(ai, referTo: id) {
            pages[index].aiText = Self.removingPlaceholders(of: id, from: ai)
        }
        if var doc = document, Self.lines(doc.text, referTo: id) {
            doc.text = Self.removingPlaceholders(of: id, from: doc.text)
            document = doc
        }
    }

    /// Text that's part of a picture leaves the page text. A page whose text is still the
    /// automatic OCR text needs nothing here: `Page.recognizedText` leaves those lines out and
    /// follows every change of the areas (and undo). A page whose text was edited by hand (or
    /// taken from Claude) can't be rebuilt without losing the edits, so only lines that are
    /// exactly an in-area OCR line are removed from it, and nothing is ever put back.
    private func dropRecognizedTextInsideAreas(at index: Int) {
        let page = pages[index]
        guard let edited = page.editedText else { return }
        let inside = Set(page.recognizedLinesInsideAreas.map { $0.trimmingCharacters(in: .whitespaces) })
        guard !inside.isEmpty else { return }
        let kept = edited.components(separatedBy: "\n").filter { !inside.contains($0.trimmingCharacters(in: .whitespaces)) }
        pages[index].editedText = page.editedText(forDraft: kept.joined(separator: "\n"))
    }

    @discardableResult
    private func insertPlaceholder(for id: String, at index: Int, adopting: Bool = true) -> String {
        let page = pages[index]
        guard let figure = page.figureList.first(where: { $0.id == id }), !Self.lines(page.finalText, referTo: id) else { return id }
        let lines = page.finalText.isEmpty ? [] : page.finalText.components(separatedBy: "\n")
        let at = insertionIndex(for: figure, on: page, lines: lines)
        // A tag already there with no area (typed, or from Add Image) right where this one
        // would go is taken to mean this picture: the area gets its id instead of a second tag.
        let used = figureIDs.union((page.dismissedFigures ?? []).map(\.id))
        let waiting = lines.enumerated().compactMap { i, line in
            Markdown.figureID(inLine: line).flatMap { used.contains($0) ? nil : (i, $0) }
        }
        if adopting, let (_, tagID) = waiting.filter({ abs($0.0 - at) <= 2 }).min(by: { abs($0.0 - at) < abs($1.0 - at) }) {
            pages[index].figures = page.figureList.map { $0.id == id ? Figure(id: tagID, quad: $0.quad, source: $0.source, caption: $0.caption) : $0 }
            return tagID
        }
        let placeholder = Markdown.placeholder(id: id, description: figure.caption ?? String(localized: "Image"))
        pages[index].editedText = page.editedText(forDraft: Self.inserting(placeholder, at: at, into: lines))
        return id
    }

    /// Where `figure`'s tag goes among `lines`: before the line nearest the area's top.
    private func insertionIndex(for figure: Figure, on page: Page, lines: [String]) -> Int {
        var rows: [CGRect] = []
        if let image = try? ImageFiles.load(url(for: page)),
           let gray = ImageFiles.grayscalePixels(image, maxSide: 1400) {
            rows = Gaps.detectRows(pixels: gray.pixels, width: gray.width, height: gray.height)
        }
        return Gaps.insertionIndex(forTop: figure.rect.minY, textLines: lines,
                                   ocrLines: (page.ocrLines ?? []).map { ($0.text, $0.box) }, rows: rows)
    }

    /// Text with `line` inserted before line `index` (or at the end).
    static func inserting(_ line: String, at index: Int, into lines: [String]) -> String {
        var lines = lines
        lines.insert(line, at: min(max(index, 0), lines.count))
        return lines.joined(separator: "\n")
    }

    static func lines(_ text: String, referTo id: String) -> Bool {
        text.components(separatedBy: "\n").contains { Markdown.figureID(inLine: $0) == id }
    }

    /// Text without the placeholder lines of figure `id`.
    static func removingPlaceholders(of id: String, from text: String) -> String {
        text.components(separatedBy: "\n").filter { Markdown.figureID(inLine: $0) != id }.joined(separator: "\n")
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
