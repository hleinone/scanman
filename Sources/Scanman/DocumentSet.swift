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
        let migrated = set.migratePerPageJoining()
        // Drop pages whose file name isn't a plain name in `pages/`: a manifest from elsewhere
        // could point at any file, which Remove, Rescan or Rotate would then trash or delete.
        // Pages whose image is just missing are kept (with their text) and marked instead, since
        // the folder may only be out of reach for a moment.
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
                                   pages: pages, document: document)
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
        pages[index].editedText = text
        saveReportingErrors()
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

    /// Saves a freshly joined document text, replacing any earlier one.
    func setJoinedDocument(_ text: String) {
        document = JoinedDocument(text: text, fingerprint: pagesFingerprint)
        saveReportingErrors()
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
    var pagesWithGaps: [(number: Int, gaps: Int)] {
        pages.enumerated().compactMap { index, page in
            let gaps = Gaps.count(in: page.finalText)
            return gaps > 0 ? (index + 1, gaps) : nil
        }
    }

    /// Lines used to be joined per page, which broke words and paragraphs that continue on
    /// the next page. Put such pages back to their line-by-line text. Returns true if any.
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
            pages[index].figures = Self.figures(pages[index].figureList, withSuggestions: analysis.figureSuggestions,
                                                ids: &ids)
            saveReportingErrors()
        case .failure(let error):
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
            pages[index].aiText = applied.text
            pages[index].figures = applied.figures
            saveReportingErrors()
        case .failure(let error):
            lastError = String(localized: "Couldn't improve page \(index + 1) with AI: \(error.localizedDescription)")
        }
    }

    // MARK: Image areas

    /// Every figure id used in the set, so new ones don't clash.
    var figureIDs: Set<String> { Set(pages.flatMap { $0.figureList.map(\.id) }) }

    /// The page's figures with on-device suggestions refreshed: earlier suggestions are
    /// replaced, and new ones that overlap a kept figure are left out.
    static func figures(_ current: [Figure], withSuggestions suggestions: [CGRect], ids: inout Set<String>) -> [Figure] {
        var figures = current.filter { $0.source != .vision }
        for rect in suggestions where !figures.contains(where: { Figure.overlap($0.rect, rect) > 0.3 }) {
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
        var numbers: [String: String] = [:]
        for figure in transcription.figures {
            let id = Figure.newID(avoiding: ids)
            ids.insert(id)
            numbers[String(figure.number)] = id
            let caption = figure.description.trimmingCharacters(in: .whitespaces)
            figures.append(Figure(id: id, rect: figure.rect, source: .ai, caption: caption.isEmpty ? nil : caption))
        }
        let aiRects = figures.filter { $0.source == .ai }.map(\.rect)
        let suggestions = page.figureList.filter { s in
            s.source == .vision && !aiRects.contains { Figure.overlap($0, s.rect) > 0.3 }
        }
        figures += suggestions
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
        var editedText: String?
        var aiText: String?
        var document: JoinedDocument?
    }

    func figureSnapshot(_ pageID: UUID) -> FigureSnapshot? {
        guard let page = page(pageID) else { return nil }
        return FigureSnapshot(figures: page.figures, editedText: page.editedText, aiText: page.aiText, document: document)
    }

    func restore(_ snapshot: FigureSnapshot, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return }
        pages[index].figures = snapshot.figures
        pages[index].editedText = snapshot.editedText
        pages[index].aiText = snapshot.aiText
        document = snapshot.document
        saveReportingErrors()
    }

    /// A new image area drawn by the user; its placeholder goes into the page's text at the
    /// line nearest the area's top. Returns the new figure's id.
    @discardableResult
    func addFigure(_ rect: CGRect, page pageID: UUID) -> String? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        let id = Figure.newID(avoiding: figureIDs)
        pages[index].figures = pages[index].figureList + [Figure(id: id, rect: rect, source: .user)]
        insertPlaceholder(for: id, at: index)
        dropRecognizedTextInsideAreas(at: index)
        saveReportingErrors()
        return id
    }

    /// A moved or resized area. A suggestion that's changed counts as kept.
    func updateFigure(_ id: String, rect: CGRect, page pageID: UUID) {
        updateFigure(id, quad: Quad(rect: rect), page: pageID)
    }

    /// An area whose corners were moved. A suggestion that's changed counts as kept.
    func updateFigure(_ id: String, quad: Quad, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }),
              let f = pages[index].figureList.firstIndex(where: { $0.id == id }) else { return }
        var figures = pages[index].figureList
        figures[f].quad = quad
        let wasSuggestion = figures[f].source == .vision
        if wasSuggestion { figures[f].source = .user }
        pages[index].figures = figures
        if wasSuggestion { insertPlaceholder(for: id, at: index) }
        dropRecognizedTextInsideAreas(at: index)
        saveReportingErrors()
    }

    /// Keeps a suggestion: it becomes the user's, with a placeholder in the text.
    func keepFigure(_ id: String, page pageID: UUID) {
        guard let figure = page(pageID)?.figureList.first(where: { $0.id == id }) else { return }
        updateFigure(id, quad: figure.quad, page: pageID)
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
        pages[index].figures = pages[index].figureList.filter { $0.id != id }
        let page = pages[index]
        if Self.lines(page.finalText, referTo: id) {
            pages[index].editedText = page.editedText(forDraft: Self.removingPlaceholders(of: id, from: page.finalText))
        }
        if let ai = page.aiText, Self.lines(ai, referTo: id) {
            pages[index].aiText = Self.removingPlaceholders(of: id, from: ai)
        }
        if var doc = document, Self.lines(doc.text, referTo: id) {
            doc.text = Self.removingPlaceholders(of: id, from: doc.text)
            document = doc
        }
        saveReportingErrors()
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

    private func insertPlaceholder(for id: String, at index: Int) {
        let page = pages[index]
        guard let figure = page.figureList.first(where: { $0.id == id }), !Self.lines(page.finalText, referTo: id) else { return }
        let lines = page.finalText.isEmpty ? [] : page.finalText.components(separatedBy: "\n")
        var rows: [CGRect] = []
        if let image = try? ImageFiles.load(url(for: page)),
           let gray = ImageFiles.grayscalePixels(image, maxSide: 1400) {
            rows = Gaps.detectRows(pixels: gray.pixels, width: gray.width, height: gray.height)
        }
        let at = Gaps.insertionIndex(forTop: figure.rect.minY, textLines: lines,
                                     ocrLines: (page.ocrLines ?? []).map { ($0.text, $0.box) }, rows: rows)
        let placeholder = Markdown.placeholder(id: id, description: figure.caption ?? String(localized: "Image"))
        pages[index].editedText = page.editedText(forDraft: Self.inserting(placeholder, at: at, into: lines))
    }

    /// Where each suggested area's placeholder would go in `text` (the page text being
    /// edited) if it were kept: before line `beforeLine`. For the automatic OCR text, that's
    /// where `Page.recognizedText` would put it; for edited text, where keeping inserts it.
    static func suggestionAnchors(for page: Page, text: String) -> [(id: String, beforeLine: Int)] {
        let lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        return page.figureList.filter { $0.source == .vision }.map { suggestion in
            if page.editedText == nil {
                var kept = page
                kept.figures = page.figureList.map { f in
                    var f = f
                    if f.id == suggestion.id { f.source = .user }
                    return f
                }
                let simulated = kept.recognizedText.components(separatedBy: "\n")
                guard let k = simulated.firstIndex(where: { Markdown.figureID(inLine: $0) == suggestion.id }) else {
                    return (suggestion.id, lines.count)
                }
                // The next line of text after it, found in the text being edited.
                let next = simulated[(k + 1)...].first { !Markdown.isImageLine($0) }
                return (suggestion.id, next.flatMap { lines.firstIndex(of: $0) } ?? lines.count)
            }
            return (suggestion.id, Gaps.insertionIndex(forTop: suggestion.rect.minY, textLines: lines,
                                                       ocrLines: (page.ocrLines ?? []).map { ($0.text, $0.box) }, rows: []))
        }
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
