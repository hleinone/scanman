import Foundation

/// The set's text as one document, made by combining the pages (their lines joined over all
/// pages). Once made it is the set's text: edited by the user, and never compared with the
/// pages' own texts again.
/// (Manifests from earlier versions also have `fingerprint`, `joinedAt` and `edited`; they
/// are ignored.)
struct CombinedDocument: Codable, Equatable {
    /// Paragraphs separated by blank lines, with page marker lines (`DocumentText.markerLine`).
    var text: String
    /// The pages, in order, when the set was combined: marker line N is page `pageIDs[N-1]`
    /// even after pages are moved.
    var pageIDs: [UUID]
}

/// Page markers and sections of the document text. Pure, unit tested.
enum DocumentText {
    /// Starts a page marker line. A private-use character, so it never appears in real text;
    /// the editor shows the line as "— Page 4 —".
    static let markerPrefix: Character = "\u{E000}"
    /// `markerPrefix` as a UTF-16 unit, for `NSString`s.
    static let markerPrefixUnit: unichar = markerPrefix.utf16.first!

    /// The marker line for the start of source page `page` (1-based), e.g. "\u{E000}4".
    static func markerLine(page: Int) -> String { "\(markerPrefix)\(page)" }

    /// The page number if `line` is a marker line.
    static func page(ofMarkerLine line: String) -> Int? {
        guard line.first == markerPrefix else { return nil }
        return Int(line.dropFirst().filter(\.isNumber))
    }

    /// The pages' texts one after another, line by line, with a marker line before each page
    /// after the first.
    static func lineByLine(pages: [String]) -> String {
        pages.enumerated().map { index, text in
            index == 0 ? text : markerLine(page: index + 1) + "\n" + text
        }.joined(separator: "\n")
    }

    /// A section of the document text: the lines after a page marker line (for the first
    /// section, before any), up to the next marker line.
    struct Section: Equatable {
        /// The page number on the marker line it follows; nil for the first section.
        var marker: Int?
        /// Its lines, as indices into the text's lines (the marker line not included).
        var lines: Range<Int>
    }

    /// A document text's `lines` split at its page marker lines.
    static func sections(of lines: [String]) -> [Section] {
        var sections = [Section(marker: nil, lines: 0..<0)]
        for (index, line) in lines.enumerated() {
            if let number = page(ofMarkerLine: line) {
                sections.append(Section(marker: number, lines: (index + 1)..<(index + 1)))
            } else {
                sections[sections.count - 1].lines = sections[sections.count - 1].lines.lowerBound..<(index + 1)
            }
        }
        return sections
    }

    /// The lines (indices into `lines`) of page `number`'s section (1-based); for a page whose
    /// marker was deleted, of the section before it, which has its text.
    static func sectionLines(page number: Int, in lines: [String]) -> Range<Int> {
        let all = sections(of: lines)
        var found = all[0]
        for section in all.dropFirst() {
            guard let marker = section.marker, marker <= number else { break }
            found = section
        }
        return found.lines
    }

    /// The document text split at its page marker lines into each page's section, by page id:
    /// the text before the first marker is page 1's, the text after marker N is page N's (by
    /// `pageIDs`, the pages in their order when combined). A page whose marker the user
    /// deleted has no section (its text is in the page before it); a marker of a page no longer
    /// there adds its text to the page before it. A paragraph that continues on the next page
    /// is in the section where combining put it.
    static func pageSections(of text: String, pageIDs: [UUID]) -> [UUID: String] {
        let lines = text.components(separatedBy: "\n")
        var result: [UUID: [String]] = [:]
        var current: UUID? = pageIDs.first
        for section in sections(of: lines) {
            if let marker = section.marker, let id = pageIDs[safe: marker - 1] {
                current = id
                if result[id] == nil { result[id] = [] }
            }
            if let current, !section.lines.isEmpty { result[current, default: []] += lines[section.lines] }
        }
        return result.mapValues { $0.joined(separator: "\n").trimmingCharacters(in: .newlines) }
    }

    /// A document text split into its pages' sections, to add or remove whole pages.
    private struct PageSections {
        /// Each section's page and its lines (after its marker line; the first has none).
        var sections: [(id: UUID?, lines: [String])]

        init(sections: [(id: UUID?, lines: [String])]) { self.sections = sections }

        init(_ text: String, pageIDs: [UUID]) {
            let lines = text.components(separatedBy: "\n")
            sections = DocumentText.sections(of: lines).map { section in
                let id = section.marker.map { pageIDs[safe: $0 - 1] } ?? pageIDs.first
                return (id, Array(lines[section.lines]))
            }
        }

        /// The text again, markers numbered by `pageIDs` (a marker of no known page stays, as
        /// page 0: it's dropped only with its section).
        func text(pageIDs: [UUID]) -> String {
            var lines: [String] = []
            for (index, section) in sections.enumerated() {
                if index > 0 {
                    let number = section.id.flatMap { pageIDs.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                    lines.append(markerLine(page: number))
                }
                lines += section.lines
            }
            return lines.joined(separator: "\n")
        }
    }

    /// The document text with new pages' sections added, each after the section of the page
    /// before it in `pageOrder` (the pages' current order), with a marker; at the start for a
    /// page before all the others. `pageIDs` are the pages in the document (its markers'
    /// numbering), `newPages` the pages to add with their (joined) text. Returns the text and
    /// the document's pages after, with every marker numbered by them.
    static func addingPages(_ newPages: [(id: UUID, text: String)], to text: String, pageIDs: [UUID],
                            pageOrder: [UUID]) -> (text: String, pageIDs: [UUID]) {
        var parsed = PageSections(text, pageIDs: pageIDs)
        var ids = pageIDs
        for page in newPages where !ids.contains(page.id) {
            let body = page.text.trimmingCharacters(in: .newlines)
            let lines = ["", body, ""]
            let before = pageOrder.prefix { $0 != page.id }.last { ids.contains($0) }
            if let before, let index = ids.firstIndex(of: before) {
                ids.insert(page.id, at: index + 1)
                // After the last section of that page, or of the page before it in the document.
                let after = parsed.sections.lastIndex { $0.id == before }
                    ?? parsed.sections.lastIndex { s in s.id.map { ids.firstIndex(of: $0) ?? 0 < index } ?? false }
                    ?? 0
                // A blank line closes the section before.
                if parsed.sections[after].lines.last?.isEmpty == false { parsed.sections[after].lines.append("") }
                parsed.sections.insert((page.id, lines), at: after + 1)
            } else {
                // Before every page: it becomes the first section, the old first one gets a marker.
                ids.insert(page.id, at: 0)
                if parsed.sections[0].lines.first?.isEmpty == false { parsed.sections[0].lines.insert("", at: 0) }
                parsed.sections.insert((page.id, [body, ""]), at: 0)
            }
        }
        return (parsed.text(pageIDs: ids), ids)
    }

    /// The document text without the sections (and markers) of `removed` pages, and the
    /// document's pages after, every marker numbered by them.
    static func removingPages(_ removed: Set<UUID>, from text: String, pageIDs: [UUID]) -> (text: String, pageIDs: [UUID]) {
        var parsed = PageSections(text, pageIDs: pageIDs)
        parsed.sections.removeAll { $0.id.map(removed.contains) ?? false }
        if parsed.sections.isEmpty { parsed.sections = [(nil, [])] }
        let ids = pageIDs.filter { !removed.contains($0) }
        var result = parsed.text(pageIDs: ids)
        // The new first section's leading blank lines go.
        while result.hasPrefix("\n") { result.removeFirst() }
        return (result, ids)
    }

    /// The document text with its pages' sections in `order` (the pages' current order), and
    /// the document's pages after, every marker numbered by them. A section whose marker is
    /// of no known page, or of a page not in `order` (removed), goes with the section before
    /// it, as its text does in `pageSections`; pages in `order` but not in the document (added
    /// after combining) are left out. A blank line separates each section from the marker
    /// after it. Unchanged when the order is already the document's.
    static func reorderingPages(in text: String, pageIDs: [UUID], order: [UUID]) -> (text: String, pageIDs: [UUID]) {
        let inDocument = Set(pageIDs)
        let wanted = order.filter(inDocument.contains)
        let moving = Set(wanted)
        // Each moving page's sections, with the sections after it that aren't of a moving page.
        let parsed = PageSections(text, pageIDs: pageIDs)
        var groups: [UUID: [(id: UUID?, lines: [String])]] = [:]
        var leading: [(id: UUID?, lines: [String])] = []
        var current: UUID?
        for section in parsed.sections {
            if let id = section.id, moving.contains(id) { current = id }
            if let current { groups[current, default: []].append(section) } else { leading.append(section) }
        }
        var ids: [UUID] = []
        var result = PageSections(sections: leading)
        for id in wanted {
            ids.append(id)
            for section in groups[id] ?? [] {
                if let other = section.id, other != id, !ids.contains(other) { ids.append(other) }
                result.sections.append(section)
            }
        }
        // Removed pages with no section left: after the page before them.
        for (index, id) in pageIDs.enumerated() where !ids.contains(id) {
            let at = pageIDs[..<index].last(where: ids.contains).flatMap { ids.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            ids.insert(id, at: at)
        }
        guard ids != pageIDs else { return (text, pageIDs) }
        // Blank lines around every marker.
        for index in result.sections.indices.dropFirst() {
            if result.sections[index - 1].lines.last.map({ !$0.isEmpty }) ?? false { result.sections[index - 1].lines.append("") }
            if result.sections[index].lines.first.map({ !$0.isEmpty }) ?? true { result.sections[index].lines.insert("", at: 0) }
        }
        var lines = result.text(pageIDs: ids).components(separatedBy: "\n")
        while lines.first?.isEmpty == true, lines.count > 1 { lines.removeFirst() }
        while lines.last?.isEmpty == true, lines.count > 1 { lines.removeLast() }
        return (lines.joined(separator: "\n") + (text.hasSuffix("\n") ? "\n" : ""), ids)
    }

    /// Where the marker line of page `number` starts (UTF-16 offset); 0 for page 1, nil when
    /// the text has no marker for it.
    static func markerOffset(page number: Int, in text: String) -> Int? {
        if number <= 1 { return 0 }
        var offset = 0
        for line in text.components(separatedBy: "\n") {
            if page(ofMarkerLine: line) == number { return offset }
            offset += (line as NSString).length + 1
        }
        return nil
    }

    /// The document text with page `number`'s section (between its marker and the next one)
    /// replaced by `replacement`, the markers kept; nil when the page has no marker.
    static func replacingPageSection(page number: Int, in text: String, with replacement: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        let all = sections(of: lines)
        guard let section = number <= 1 ? all.first : all.first(where: { $0.marker == number }) else { return nil }
        let start = section.lines.lowerBound, end = section.lines.upperBound
        let body = replacement.trimmingCharacters(in: .newlines)
        // A blank line keeps it apart from the marker after it, as combining does.
        var new = body.isEmpty ? [] : body.components(separatedBy: "\n")
        if end < lines.count, !new.isEmpty { new.append("") }
        if start > 0, !new.isEmpty, new.first?.isEmpty == false { new.insert("", at: 0) }
        lines.replaceSubrange(start..<end, with: new)
        return lines.joined(separator: "\n")
    }

    /// Whether combining put the start of a page's own text (`pageText`) at the end of the
    /// section before its marker (`previousSection`): a paragraph continued across the page break,
    /// so the page's section of the document doesn't start where its own text does. Compared by letters
    /// and digits only, so joined lines and hyphenation don't matter.
    static func paragraphContinuesFromPrevious(pageText: String, previousSection: String) -> Bool {
        func letters(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let start = letters(pageText.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "")
        guard start.count >= 8 else { return false }
        let lastParagraph = previousSection.components(separatedBy: "\n\n").last { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        return letters(lastParagraph).contains(String(start.prefix(24)))
    }

    /// The text around page `number`'s marker to check: from the start of the last paragraph
    /// before it to the end of the first paragraph after it (UTF-16 range), or nil.
    static func boundaryRange(page number: Int, in text: String) -> NSRange? {
        guard number > 1, let marker = markerOffset(page: number, in: text) else { return nil }
        let ns = text as NSString
        let before = ns.substring(to: marker).trimmingCharacters(in: .newlines)
        let paragraphStart = (before as NSString).range(of: "\n\n", options: .backwards)
        let start = paragraphStart.location == NSNotFound ? 0 : NSMaxRange(paragraphStart)
        let markerLine = ns.lineRange(for: NSRange(location: marker, length: 0))
        var location = NSMaxRange(markerLine)
        // Past blank lines, then to the end of the paragraph.
        while location < ns.length, ns.character(at: location) == 0x0A { location += 1 }
        let rest = ns.range(of: "\n\n", options: [], range: NSRange(location: location, length: ns.length - location))
        let end = rest.location == NSNotFound ? ns.length : rest.location
        return NSRange(location: start, length: max(end - start, 0))
    }

    /// Where source page `number` (1-based) starts, between blocks; the rest is the text's
    /// Markdown, parsed as CommonMark with GitHub's extensions (`MarkdownBlocks`).
    /// Without `markPageBreaks` (the exports made from the text), the page marker lines are
    /// left out altogether and the text flows over the page boundaries.
    static func blocks(of text: String, markPageBreaks: Bool) -> [Block] {
        markPageBreaks ? sourcedBlocks(of: text, markPageBreaks: true).map(\.block)
                       : MarkdownBlocks.parse(removingPageMarkers(text))
    }

    /// The text without its page marker lines, as if they had never been there: no blank
    /// line is left in their place, and a paragraph cut by one flows on.
    static func removingPageMarkers(_ text: String) -> String {
        var out: [String] = []
        let lines = text.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            guard page(ofMarkerLine: line) == nil else { continue }
            // A blank line after a marker whose line before it was blank too would double it.
            let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if blank, index > 0, page(ofMarkerLine: lines[index - 1]) != nil,
               out.last.map({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? true {
                continue
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    /// `blocks(of:markPageBreaks:)` with the range of `text` (UTF-16, as in `NSString`) each
    /// block was made from: its lines, without the last line break. The preview uses them to
    /// keep its place in step with the Markdown.
    static func sourcedBlocks(of text: String, markPageBreaks: Bool) -> [(block: Block, source: NSRange)] {
        let lines = text.components(separatedBy: "\n")
        var starts: [Int] = []
        var location = 0
        for line in lines {
            starts.append(location)
            location += (line as NSString).length + 1
        }
        func range(_ first: Int, _ last: Int) -> NSRange {
            let last = min(max(last, first), lines.count - 1)
            return NSRange(location: starts[first], length: starts[last] + (lines[last] as NSString).length - starts[first])
        }
        var blocks: [(block: Block, source: NSRange)] = []
        var segment: [String] = []
        var segmentStart = 0
        func flush() {
            if !segment.isEmpty {
                for (block, span) in MarkdownBlocks.parseWithLines(segment.joined(separator: "\n")) {
                    blocks.append((block, range(segmentStart + span.lowerBound, segmentStart + span.upperBound)))
                }
            }
            segment = []
        }
        for (index, line) in lines.enumerated() {
            if let page = page(ofMarkerLine: line) {
                flush()
                if markPageBreaks { blocks.append((.pageMarker(page), range(index, index))) }
            } else {
                if segment.isEmpty { segmentStart = index }
                segment.append(line)
            }
        }
        flush()
        return blocks
    }
}
