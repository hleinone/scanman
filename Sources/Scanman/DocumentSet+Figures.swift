import Foundation
import CoreGraphics

/// Image areas on the pages, and their image tags in the pages' texts and the document text.
extension DocumentSet {
    /// Every figure id the set's pages have an area for, so new ones don't clash.
    var usedFigureIDs: Set<String> { Set(pages.flatMap { $0.figureList.map(\.id) }) }

    // MARK: Areas from reading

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

    /// Claude's transcription for a page: `figure:N` image tags become figure ids, and the
    /// boxes become the page's AI figures. Earlier AI figures go, unless the page's own text
    /// or `documentText` still uses them; detected areas overlapping an AI figure go too.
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
            return Markdown.tag(id: id, description: description)
        }.joined(separator: "\n")
        return (text, figures)
    }

    // MARK: Editing image areas

    /// A page's image areas and the texts with their tags, for undo.
    struct FigureSnapshot {
        var figures: [Figure]?
        var dismissed: [Figure]?
        var editedText: String?
        var aiText: String?
        var document: CombinedDocument?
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

    /// Changes page `pageID`'s image areas (and the tags in its texts and the document text) as
    /// one undoable step named `actionName`; undoing registers the way back, so Redo works too.
    func editFigures(page pageID: UUID, actionName: String, undoManager: UndoManager?, _ change: () -> Void) {
        guard let before = figureSnapshot(pageID) else { return }
        change()
        registerFigureUndo(undoManager, page: pageID, restoring: before, actionName: actionName)
    }

    private func registerFigureUndo(_ undoManager: UndoManager?, page pageID: UUID, restoring snapshot: FigureSnapshot,
                                    actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { set in
            guard let current = set.figureSnapshot(pageID) else { return }
            set.restore(snapshot, page: pageID)
            set.registerFigureUndo(undoManager, page: pageID, restoring: current, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }

    /// A new image area drawn on page `pageID`'s scan. Its tag goes into the text that's
    /// edited: before combining the page's own text, after combining the page's section of the
    /// document text; at the line nearest the area's top, unless that text already has a tag
    /// for `id` (typed by hand). Returns the figure's id.
    @discardableResult
    func addFigure(_ rect: CGRect, id: String? = nil, page pageID: UUID) -> String? {
        isCombined ? addFigureToDocument(rect, id: id, page: pageID) : addFigureToPageText(rect, id: id, page: pageID)
    }

    /// Before combining: a new area's tag goes into the page's text.
    private func addFigureToPageText(_ rect: CGRect, id given: String?, page pageID: UUID) -> String? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        // A given id is one whose tag is already in the text (Add Image, or a typed tag).
        let id = given ?? Figure.newID(avoiding: usedFigureIDs)
        pages[index].figures = pages[index].figureList + [Figure(id: id, rect: rect, source: .user)]
        let final = insertTag(for: id, at: index)
        dropRecognizedTextInsideAreas(at: index)
        saveReportingErrors()
        return final
    }

    /// After combining, a new image area drawn on page `pageID`'s scan: its tag goes into the
    /// page's section of the document text, where the area is on the page.
    private func addFigureToDocument(_ rect: CGRect, id: String?, page pageID: UUID) -> String? {
        guard let page = page(pageID), let doc = document, let number = documentPageNumber(of: pageID) else { return nil }
        let lines = doc.text.components(separatedBy: "\n")
        let section = DocumentText.sectionLines(page: number, in: lines)
        let local = Array(lines[section])
        let at = section.lowerBound + insertionIndex(for: Figure(id: "", rect: rect, source: .user), on: page, lines: local)
        return addImageFromDocument(rect: rect, id: id, beforeLine: at, page: pageID)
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

    /// An id used nowhere in the set, nor in `text`, nor by a dismissed area.
    private func newFigureID(also text: String) -> String {
        Figure.newID(avoiding: usedFigureIDs.union(pages.flatMap { ($0.dismissedFigures ?? []).map(\.id) })
            .union(Markdown.tagIDs(in: text)).union(Markdown.tagIDs(in: document?.text ?? "")))
    }

    /// An image area drawn on page `pageID`'s scan (`rect`) for the document text. A tag `id`
    /// already in the document text gets the area; otherwise a new tag goes before `line`.
    /// The page's own text gets the tag too.
    @discardableResult
    func addImageFromDocument(rect: CGRect, id given: String? = nil, beforeLine line: Int, page pageID: UUID) -> String? {
        guard let index = pages.firstIndex(where: { $0.id == pageID }), var doc = document else { return nil }
        var lines = doc.text.components(separatedBy: "\n")
        let at = min(max(line, 0), lines.count)
        let id = given ?? newFigureID(also: pages[index].text)
        let figure = Figure(id: id, rect: rect, source: .user)
        pages[index].figures = pages[index].figureList + [figure]
        let final = insertTag(for: id, at: index, adopting: given == nil)
        dropRecognizedTextInsideAreas(at: index)
        if given == nil {
            lines.insert(Markdown.tag(id: final, description: String(localized: "Image")), at: at)
            doc.text = lines.joined(separator: "\n")
            document = doc
        }
        saveReportingErrors()
        return final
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

    /// Removes an area and its image tags from the page's texts and the document text.
    func removeFigure(_ id: String, page pageID: UUID) {
        guard let index = pages.firstIndex(where: { $0.id == pageID }) else { return }
        let text = pages[index].text
        dismiss(id, at: index)
        if Markdown.hasTag(id, in: text) {
            pages[index].editedText = pages[index].editedText(forDraft: Markdown.removingTags(id, from: text))
        }
        saveReportingErrors()
    }

    /// Takes the area off the page (a detected one is remembered as dismissed) and its tags out
    /// of Claude's text and the document text. The page's own text is the caller's.
    func dismiss(_ id: String, at index: Int) {
        if let figure = pages[index].figureList.first(where: { $0.id == id }), figure.source == .vision {
            pages[index].dismissedFigures = (pages[index].dismissedFigures ?? []).filter { $0.id != id } + [figure]
        }
        pages[index].figures = pages[index].figureList.filter { $0.id != id }
        let page = pages[index]
        if let ai = page.aiText, Markdown.hasTag(id, in: ai) {
            pages[index].aiText = Markdown.removingTags(id, from: ai)
        }
        if var doc = document, Markdown.hasTag(id, in: doc.text) {
            doc.text = Markdown.removingTags(id, from: doc.text)
            document = doc
        }
    }

    /// Text that's part of a picture leaves the page text. A page whose text is still the
    /// automatic OCR text needs nothing here: `Page.recognizedText` leaves those lines out and
    /// follows every change of the areas (and undo). A page whose text was edited by hand (or
    /// taken from Claude) can't be rebuilt without losing the edits, so only lines that are
    /// exactly an in-area OCR line are removed from it, and nothing is ever put back.
    func dropRecognizedTextInsideAreas(at index: Int) {
        let page = pages[index]
        guard let edited = page.editedText else { return }
        let inside = Set(page.recognizedLinesInsideAreas.map { $0.trimmingCharacters(in: .whitespaces) })
        guard !inside.isEmpty else { return }
        let kept = edited.components(separatedBy: "\n").filter { !inside.contains($0.trimmingCharacters(in: .whitespaces)) }
        pages[index].editedText = page.editedText(forDraft: kept.joined(separator: "\n"))
    }

    @discardableResult
    /// Puts figure `id`'s image tag into page `index`'s text, before the line nearest the
    /// area's top, unless it has one. With `adopting`, a tag without an area near there is
    /// taken to be this one. Returns the figure's id (the adopted tag's, if so).
    func insertTag(for id: String, at index: Int, adopting: Bool = true) -> String {
        let page = pages[index]
        guard let figure = page.figureList.first(where: { $0.id == id }), !Markdown.hasTag(id, in: page.text) else { return id }
        let lines = page.text.isEmpty ? [] : page.text.components(separatedBy: "\n")
        let at = insertionIndex(for: figure, on: page, lines: lines)
        // A tag already there with no area (typed, or from Add Image) right where this one
        // would go is taken to mean this picture: the area gets its id instead of a second tag.
        let used = usedFigureIDs.union((page.dismissedFigures ?? []).map(\.id))
        let waiting = lines.enumerated().compactMap { i, line in
            Markdown.figureID(inLine: line).flatMap { used.contains($0) ? nil : (i, $0) }
        }
        if adopting, let (_, tagID) = waiting.filter({ abs($0.0 - at) <= 2 }).min(by: { abs($0.0 - at) < abs($1.0 - at) }) {
            pages[index].figures = page.figureList.map { $0.id == id ? Figure(id: tagID, quad: $0.quad, source: $0.source, caption: $0.caption) : $0 }
            return tagID
        }
        let tag = Markdown.tag(id: id, description: figure.caption ?? String(localized: "Image"))
        pages[index].editedText = page.editedText(forDraft: Markdown.inserting(tag, at: at, into: lines))
        return id
    }

    /// Where `figure`'s tag goes among `lines`: before the line nearest the area's top.
    func insertionIndex(for figure: Figure, on page: Page, lines: [String]) -> Int {
        var rows: [CGRect] = []
        if let image = try? ImageFiles.load(url(for: page)),
           let gray = ImageFiles.grayscalePixels(image, maxSide: 1400) {
            rows = ScanRows.detect(pixels: gray.pixels, width: gray.width, height: gray.height)
        }
        return ScanRows.insertionIndex(forTop: figure.rect.minY, textLines: lines,
                                   ocrLines: (page.ocrLines ?? []).map { ($0.text, $0.box) }, rows: rows)
    }

    // MARK: Migrations

    /// Detected areas used to be only suggested, outside the text, until kept. Now they're in
    /// the text like any other area: those left from before get their tags. Returns how many.
    @discardableResult
    func addDetectedFiguresToText() -> Int {
        var count = 0
        for index in pages.indices {
            for figure in pages[index].figureList where figure.source == .vision {
                insertTag(for: figure.id, at: index)
                count += 1
            }
            if pages[index].figureList.contains(where: { $0.source == .vision }) { dropRecognizedTextInsideAreas(at: index) }
        }
        return count
    }
}
