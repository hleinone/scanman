import Foundation
import CoreGraphics

/// A page's text as recognized: its OCR lines laid out as Markdown, around its image areas.
extension Page {
    /// The page's text from OCR: the recognized lines, except those inside an image area
    /// (text that's part of a picture, like a printed form or a sign), with an image tag line
    /// for each area where it is on the page, tables as Markdown tables, and headings marked.
    var recognizedText: String {
        let lines = ocrLines ?? []
        let areas = figureList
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
        // Each area's image tag goes before the first item whose centre is below its top.
        var out = items.map(\.lines)
        let placements = areas.map { figure in
            (index: items.firstIndex { $0.center > figure.rect.minY } ?? items.count,
             line: Markdown.tag(id: figure.id, description: figure.caption ?? String(localized: "Image")),
             top: figure.rect.minY)
        }
        // Insert from the end so earlier indices stay valid; areas at the same place keep their order.
        for placement in placements.sorted(by: { ($0.index, $0.top) > ($1.index, $1.top) }) {
            out.insert([placement.line], at: placement.index)
        }
        return out.flatMap { $0 }.joined(separator: "\n")
    }

    /// Recognized lines that lie inside an image area.
    var recognizedLinesInsideAreas: [String] {
        let areas = figureList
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
}
