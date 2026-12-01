import Foundation

/// Reading the pages: the page check and OCR on this Mac, and the optional Claude pass (one
/// page, or a queue of them at most `aiQueueLimit` at a time).
extension DocumentSet {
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

    /// A page's analysis arrived. If its image changed while it was read (rotated, or
    /// rescanned), the result is of the old image: the new one is read instead (`read` skipped
    /// it while this one was running), and a refresh of the document waiting for the page gets
    /// that text.
    @MainActor
    func finishReading(id: UUID, version: Int, result: Result<PageAnalyzer.Analysis, Error>) {
        reading.remove(id)
        guard let index = pages.firstIndex(where: { $0.id == id }) else {
            documentRefreshes[id] = nil
            return
        }
        guard pages[index].imageVersion == version else {
            read(id)
            return
        }
        switch result {
        case .success(let analysis):
            pages[index].check = analysis.check
            pages[index].ocrLines = analysis.lines
            pages[index].textStyleVersion = TextStyleAnalysis.version
            var ids = usedFigureIDs
            let before = Set(pages[index].figureList.map(\.id))
            pages[index].figures = Self.figures(pages[index].figureList, withDetected: analysis.detectedFigures,
                                                dismissed: pages[index].dismissedFigures ?? [], ids: &ids)
            // New detected areas go into the text (hand-edited text too: it's only an addition).
            let added = pages[index].figureList.filter { !before.contains($0.id) }
            for figure in added { insertTag(for: figure.id, at: index) }
            if !added.isEmpty { dropRecognizedTextInsideAreas(at: index) }
            saveReportingErrors()
            refreshDocument(id, kind: .readAgain, with: pages[index].recognizedText)
        case .failure(let error):
            documentRefreshes[id] = nil
            lastError = String(localized: "Couldn't read page \(shownNumber(of: id) ?? index + 1): \(error.localizedDescription)")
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
        let draft = page.text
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
            var ids = usedFigureIDs
            let applied = Self.applying(transcription, to: pages[index], keeping: document?.text ?? "", ids: &ids)
            pages[index].figures = applied.figures
            // Detected areas Claude didn't mark itself keep their tags in its text too.
            var text = applied.text
            for figure in applied.figures where figure.source == .vision && !Markdown.hasTag(figure.id, in: text) {
                let lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
                let tag = Markdown.tag(id: figure.id, description: figure.caption ?? String(localized: "Image"))
                text = Markdown.inserting(tag, at: insertionIndex(for: figure, on: pages[index], lines: lines), into: lines)
            }
            pages[index].aiText = text
            saveReportingErrors()
            refreshDocument(id, kind: .ai, with: text)
        case .failure(let error):
            documentRefreshes[id] = nil
            lastError = String(localized: "Couldn't improve page \(shownNumber(of: id) ?? index + 1) with AI: \(error.localizedDescription)")
        }
    }
}
