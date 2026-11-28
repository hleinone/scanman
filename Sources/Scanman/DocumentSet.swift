import Foundation
import CoreGraphics

/// A document set: one folder on disk holding page images in `pages/` and a
/// `scanman.json` manifest that records page order, check results and OCR text.
final class DocumentSet: ObservableObject, Identifiable, Hashable {
    static let manifestName = "scanman.json"

    let id = UUID()
    @Published private(set) var folder: URL
    @Published private(set) var name: String
    @Published private(set) var pages: [Page]
    /// Language the pages are written in (Vision code, "" = detect). Used for OCR and AI.
    @Published private(set) var ocrLanguage: String
    @Published private(set) var analyzing: Set<UUID> = []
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
        self.ocrLanguage = manifest.ocrLanguage ?? AppSettings.defaultOCRLanguage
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
        // Drop pages whose image was removed outside the app.
        let before = set.pages.count
        set.pages.removeAll { !FileManager.default.fileExists(atPath: set.url(for: $0).path) }
        if set.pages.count != before || !FileManager.default.fileExists(atPath: url.path) {
            try set.save()
        }
        return set
    }

    func url(for page: Page) -> URL { pagesFolder.appendingPathComponent(page.fileName) }

    func page(_ id: UUID) -> Page? { pages.first { $0.id == id } }

    // MARK: Saving

    func save() throws {
        try FileManager.default.createDirectory(at: pagesFolder, withIntermediateDirectories: true)
        let manifest = SetManifest(name: name, createdAt: createdAt, ocrLanguage: ocrLanguage, pages: pages)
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

    /// Replaces a page's image (a rescan) and clears its old check and text.
    @discardableResult
    func replaceImage(of id: UUID, with source: URL, move: Bool) throws -> Page {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return try addPage(imageAt: source, move: move) }
        let old = url(for: pages[index])
        let fileName = try storeImage(source, move: move)
        try? FileManager.default.removeItem(at: old)
        pages[index].fileName = fileName
        pages[index].imageVersion += 1
        pages[index].check = nil
        pages[index].ocrLines = nil
        pages[index].editedText = nil
        pages[index].aiText = nil
        pages[index].reflowedFrom = nil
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
        pages[index].reflowedFrom = nil
        try save()
    }

    func move(fromOffsets: IndexSet, toOffset: Int) {
        pages.move(fromOffsets: fromOffsets, toOffset: toOffset)
        saveReportingErrors()
    }

    func remove(_ id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        let page = pages.remove(at: index)
        // Move to the Trash rather than deleting, so a mistake can be undone in Finder.
        try? FileManager.default.trashItem(at: url(for: page), resultingItemURL: nil)
        saveReportingErrors()
    }

    /// Saves the page's text. `leavingJoinedLines` (and going back to the recognized text)
    /// also ends the joined-lines state, for text that has the paper's line breaks again.
    func setEditedText(_ text: String?, for id: UUID, leavingJoinedLines: Bool = false) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        pages[index].editedText = text
        if text == nil || leavingJoinedLines { pages[index].reflowedFrom = nil }
        saveReportingErrors()
    }

    /// Saves joined-lines text, remembering `original` for Undo Join Lines.
    func applyReflow(_ result: String, original: String, for id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        if pages[index].reflowedFrom == nil { pages[index].reflowedFrom = original }
        pages[index].editedText = pages[index].editedText(forDraft: result)
        saveReportingErrors()
    }

    /// Restores the text from before Join Lines (edits made since then are dropped).
    func undoReflow(for id: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == id }),
              let original = pages[index].reflowedFrom else { return }
        pages[index].reflowedFrom = nil
        pages[index].editedText = pages[index].editedText(forDraft: original)
        saveReportingErrors()
    }

    /// Joins lines on every page that has text, isn't joined yet and has no [?] gaps,
    /// keeping the proposed hyphen choices. Returns how many pages were joined.
    @discardableResult
    func reflowAllPages() -> Int {
        let preference = Reflow.spellCheckerPreference(language: ocrLanguage)
        var count = 0
        for index in pages.indices where Self.canReflowAutomatically(pages[index]) {
            let original = pages[index].finalText
            let result = Reflow.reflow(original, prefersHyphen: preference)
            guard result != original else { continue }
            pages[index].reflowedFrom = original
            pages[index].editedText = pages[index].editedText(forDraft: result)
            count += 1
        }
        if count > 0 { saveReportingErrors() }
        return count
    }

    static func canReflowAutomatically(_ page: Page) -> Bool {
        !page.isReflowed && !page.finalText.isEmpty && Gaps.count(in: page.finalText) == 0
    }

    /// Changes the set's text language. Pages already read keep their text until read again.
    func setLanguage(_ language: String) throws {
        guard language != ocrLanguage else { return }
        ocrLanguage = language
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

    // MARK: Analysis (page check + OCR)

    func analyze(_ id: UUID) {
        guard let page = page(id), !analyzing.contains(id) else { return }
        analyzing.insert(id)
        let imageURL = url(for: page)
        let version = page.imageVersion
        let language = ocrLanguage
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Result { try PageAnalyzer.analyze(imageURL: imageURL, language: language) }
            await self?.finishAnalysis(id: id, version: version, result: result)
        }
    }

    @MainActor
    private func finishAnalysis(id: UUID, version: Int, result: Result<PageAnalyzer.Analysis, Error>) {
        analyzing.remove(id)
        guard let index = pages.firstIndex(where: { $0.id == id }),
              pages[index].imageVersion == version else { return }
        switch result {
        case .success(let analysis):
            pages[index].check = analysis.check
            pages[index].ocrLines = analysis.lines
            pages[index].reflowedFrom = nil
            saveReportingErrors()
        case .failure(let error):
            lastError = String(localized: "Couldn't read page \(index + 1): \(error.localizedDescription)")
        }
    }

    func analyzeAllPending() {
        for page in pages where !page.isAnalyzed { analyze(page.id) }
    }

    func reanalyzeAll() {
        for page in pages { analyze(page.id) }
    }

    // MARK: AI transcription (optional, Claude API)

    /// Sends one page to Claude. The OCR (or edited) text goes along as a hint.
    func improveWithAI(_ id: UUID, apiKey: String) {
        guard !improving.contains(id) else { return }
        startAI(id, apiKey: apiKey, fromQueue: false)
    }

    /// Sends every page that has no AI text yet, at most two at a time.
    func improveAllWithAI(apiKey: String) {
        let ids = pages.filter { $0.aiText == nil && !improving.contains($0.id) }.map(\.id)
        guard !ids.isEmpty else { return }
        aiQueueKey = apiKey
        aiQueue.append(contentsOf: ids)
        improving.formUnion(ids)
        pumpAIQueue()
    }

    /// Pages that Improve All with AI would send.
    var pagesNeedingAI: Int {
        pages.filter { $0.aiText == nil && !improving.contains($0.id) }.count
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
        let language = ocrLanguage
        Task.detached(priority: .userInitiated) { [weak self] in
            let result: Result<String, Error>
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
    private func finishAI(id: UUID, version: Int, result: Result<String, Error>, fromQueue: Bool) {
        improving.remove(id)
        if fromQueue {
            aiQueueRunning -= 1
            pumpAIQueue()
        }
        guard let index = pages.firstIndex(where: { $0.id == id }),
              pages[index].imageVersion == version else { return }
        switch result {
        case .success(let text):
            pages[index].aiText = text
            saveReportingErrors()
        case .failure(let error):
            lastError = String(localized: "Couldn't improve page \(index + 1) with AI: \(error.localizedDescription)")
        }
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
