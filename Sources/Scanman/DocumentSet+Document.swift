import Foundation

/// The document text: made by combining the pages (Viimeistely), then edited by the user. Each
/// page has its section of it, between page markers.
extension DocumentSet {
    /// The pages' texts in order, line by line, with page markers: what combining joins.
    var pagesLineByLine: String {
        DocumentText.lineByLine(pages: pages.map(\.text))
    }

    /// Combines the pages into the document text (replacing any earlier one): their lines
    /// joined into paragraphs over the whole set. Hyphens at line ends are removed unless the
    /// spell checker knows the word with its hyphen.
    func combine() {
        setCombinedDocument(combinedPreview)
    }

    /// The document text combining would make, without saving or combining the set.
    var combinedPreview: String {
        LineJoining.join(pagesLineByLine, language: textLanguage)
    }

    /// Puts back an earlier document text (Undo of Combine Again).
    func restoreDocument(_ doc: CombinedDocument?) {
        document = doc
        saveReportingErrors()
    }

    /// Registers undo of a change that replaced the whole document (Combine Again, the pages
    /// banners, a page's section replaced): Undo puts `document` back, and registers Redo of
    /// the document it replaced, and so on, as often as the user goes back and forth.
    func registerDocumentUndo(_ undoManager: UndoManager?, restoring document: CombinedDocument?, actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { set in
            let current = set.document
            set.restoreDocument(document)
            set.registerDocumentUndo(undoManager, restoring: current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    /// Saves a freshly combined document text, replacing any earlier one.
    func setCombinedDocument(_ text: String) {
        document = CombinedDocument(text: text, pageIDs: pages.map(\.id))
        saveReportingErrors()
    }

    /// The details for the exports, with the defaults filled in.
    var exportMetadata: DocumentMetadata { metadata.resolved(setName: name, textLanguage: textLanguage) }

    /// The set is combined: its document text exists, and is now the text that's edited
    /// (the pages' own texts are read-only).
    var isCombined: Bool { document != nil }

    /// The pages in the order the document's markers number them (before combining, the
    /// pages' order).
    var documentPageIDs: [UUID] { document?.pageIDs ?? pages.map(\.id) }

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

    /// Lisää asiakirjaan: the new pages' texts, lines joined as combining does, go into the
    /// document text, each after the page before it, with its marker. Returns the document
    /// before, for undo.
    @discardableResult
    func addNewPagesToDocument() -> CombinedDocument? {
        guard var doc = document else { return nil }
        let new = pagesNotInDocument.compactMap { id in page(id).map { (id: id, text: LineJoining.join($0.text, language: textLanguage)) } }
        guard !new.isEmpty else { return nil }
        let before = doc
        let result = DocumentText.addingPages(new, to: doc.text, pageIDs: documentPageIDs, pageOrder: pages.map(\.id))
        doc.text = result.text
        doc.pageIDs = result.pageIDs
        document = doc
        saveReportingErrors()
        return before
    }

    /// Poista asiakirjasta: removed pages' sections (and markers) go from the document text.
    @discardableResult
    func removeRemovedPagesFromDocument() -> CombinedDocument? {
        guard var doc = document else { return nil }
        let removed = removedPagesInDocument
        guard !removed.isEmpty else { return nil }
        let before = doc
        let result = DocumentText.removingPages(Set(removed), from: doc.text, pageIDs: documentPageIDs)
        doc.text = result.text
        doc.pageIDs = result.pageIDs
        document = doc
        saveReportingErrors()
        return before
    }

    /// The pages in the document's order (its markers' numbering), then the pages not in it
    /// (in the list's order): the order of every export.
    var pagesInDocumentOrder: [Page] {
        let byID = Dictionary(pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let inDocument = documentPageIDs.compactMap { byID[$0] }
        let ids = Set(inDocument.map(\.id))
        return inDocument + pages.filter { !ids.contains($0.id) }
    }

    /// Pages moved in the list after combining: the document's sections are still in the
    /// order they were, until the user reorders it.
    var pageOrderChanged: Bool {
        guard isCombined else { return false }
        let present = Set(pages.map(\.id)), inDocument = Set(documentPageIDs)
        return documentPageIDs.filter(present.contains) != pages.map(\.id).filter(inDocument.contains)
    }

    /// Järjestä asiakirja: the document's page sections put in the pages' current order, the
    /// markers numbered anew. Returns the document before, for undo.
    @discardableResult
    func reorderDocumentToPageOrder() -> CombinedDocument? {
        guard var doc = document, pageOrderChanged else { return nil }
        let before = doc
        let result = DocumentText.reorderingPages(in: doc.text, pageIDs: documentPageIDs, order: pages.map(\.id))
        doc.text = result.text
        doc.pageIDs = result.pageIDs
        document = doc
        saveReportingErrors()
        return before
    }

    /// Each page's section of the document text (`DocumentText.pageSections`); empty before combining.
    var documentSections: [UUID: String] {
        guard let document else { return [:] }
        return DocumentText.pageSections(of: document.text, pageIDs: documentPageIDs)
    }

    /// The number of page `id`'s marker in the document text (1-based; the page's place when
    /// combined, or after the document was last reordered), or nil for a page not in it.
    /// Before combining, the page's place in the list.
    func markerNumber(of id: UUID) -> Int? {
        documentPageIDs.firstIndex(of: id).map { $0 + 1 }
    }

    /// After combining, page `id`'s section of the document text set to `text` as it is (gaps
    /// filled in it), the markers and the rest kept.
    func setDocumentSection(of id: UUID, to text: String) {
        guard let doc = document, let number = markerNumber(of: id),
              let new = DocumentText.replacingPageSection(page: number, in: doc.text, with: text) else { return }
        saveDocumentText(new)
    }

    /// Whether a paragraph of the page before page `id` continues into it, so replacing the
    /// page's section may repeat or leave out words at the boundary (`paragraphContinuesFromPrevious`).
    func paragraphContinuesIntoPage(_ id: UUID, pageText: String? = nil) -> Bool {
        guard let number = markerNumber(of: id), number > 1, let page = page(id),
              let previous = documentSections[documentPageIDs[number - 2]] else { return false }
        return DocumentText.paragraphContinuesFromPrevious(pageText: pageText ?? page.text, previousSection: previous)
    }

    /// The page boundary to check after a page's section of the document was replaced while a
    /// paragraph continued across it: the document view selects it.
    struct BoundaryCheck: Equatable {
        var page: Int
        var token: Int
    }

    // MARK: A page's new text into the document

    /// Where a page's new text comes from, to go into its section of the document text (after
    /// combining) when it arrives.
    enum DocumentRefresh {
        /// Lue uudelleen: the page read again.
        case readAgain
        /// Paranna tekoälyllä: Claude's text.
        case ai
        /// A new scan of the page, being read (its text arrives as with `readAgain`).
        case rescanned
    }

    /// Lue uudelleen after combining: the page is read again and its section of the document text
    /// replaced with the new text. While it's already being read (just rescanned), its result
    /// is used.
    func readAgainIntoDocument(_ id: UUID) {
        guard let page = page(id) else { return }
        documentRefreshes[id] = (.readAgain, page.text)
        if !reading.contains(id) { read(id) }
    }

    /// Paranna tekoälyllä after combining: Claude's text replaces the page's section of the
    /// document text.
    func improveWithAIIntoDocument(_ id: UUID, apiKey: String) {
        guard let page = page(id) else { return }
        documentRefreshes[id] = (.ai, page.text)
        improveWithAI(id, apiKey: apiKey)
    }

    /// The page's new text arrived: into the document, if it was asked for.
    func refreshDocument(_ id: UUID, kind: DocumentRefresh, with text: String) {
        guard let refresh = documentRefreshes[id], refresh.kind == kind else { return }
        documentRefreshes[id] = nil
        let crossing = paragraphContinuesIntoPage(id, pageText: refresh.previousText)
        if let before = replaceDocumentSection(of: id, with: text) {
            onDocumentSectionReplaced?(before)
            if crossing, let number = markerNumber(of: id) {
                boundaryToCheck = BoundaryCheck(page: number, token: (boundaryToCheck?.token ?? 0) + 1)
            }
        }
    }

    /// Lue uudelleen or Paranna tekoälyllä after combining: page `id`'s section of the document
    /// text is replaced by `pageText` with its lines joined; the markers and the rest of the
    /// document stay as they are. Returns the document before, for undo, or nil if nothing was
    /// replaced (no document, or the page's marker was deleted).
    @discardableResult
    func replaceDocumentSection(of id: UUID, with pageText: String) -> CombinedDocument? {
        guard var doc = document, let number = markerNumber(of: id) else { return nil }
        let joined = LineJoining.join(pageText, language: textLanguage)
        guard let text = DocumentText.replacingPageSection(page: number, in: doc.text, with: joined) else { return nil }
        let before = doc
        doc.text = text
        document = doc
        saveReportingErrors()
        return before
    }

    /// Saves the user's edits to the document text.
    func saveDocumentText(_ text: String) {
        guard var doc = document, doc.text != text else { return }
        doc.text = text
        document = doc
        saveReportingErrors()
    }

    /// Pages whose text still has [?] gaps: (page, its shown number, gap count), in the
    /// document's order. After combining, the gaps in each page's section of the document text.
    var pagesWithGaps: [(page: UUID, number: Int, gaps: Int)] {
        if let gapsCache { return gapsCache }
        let slices = documentSections
        let gaps = pagesInDocumentOrder.compactMap { page -> (page: UUID, number: Int, gaps: Int)? in
            let gaps = Gaps.count(in: slices[page.id] ?? page.text)
            return gaps > 0 ? (page.id, shownNumber(of: page.id) ?? 1, gaps) : nil
        }
        gapsCache = gaps
        return gaps
    }
}
