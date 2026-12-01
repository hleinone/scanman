import XCTest
@testable import Scanman

final class TableTests: XCTestCase {
    /// A line at a top (origin top-left) and left edge, Vision-style box (origin bottom-left).
    private func line(_ text: String, top: CGFloat, x: CGFloat, width: CGFloat = 0.12) -> TableDetection.Line {
        (text, CGRect(x: x, y: 1 - top - 0.014, width: width, height: 0.014))
    }

    /// Role | title | name, with a second person under one role, as on a list of members.
    private var personnel: [TableDetection.Line] {
        let rows: [(String?, String, String)] = [
            ("Puheenjohtaja", "toimitusjohtaja", "Virtanen"), ("Sihteeri", "kamreeri", "Koskinen"),
            ("Rahastonhoitaja", "kirjanpitäjä", "Laine"), (nil, "tilintarkastaja", "Heikkinen"),
            ("Jäsen", "opettaja", "Järvinen"),
        ]
        var lines = [line("Jäsenluettelo kyläyhdistyksestä", top: 0.07, x: 0.19, width: 0.6)]
        for (i, row) in rows.enumerated() {
            let top = 0.11 + CGFloat(i) * 0.016
            // Columns' tops differ a little, as on a slightly tilted scan.
            if let role = row.0 { lines.append(line(role, top: top + 0.003, x: 0.194)) }
            lines.append(line(row.1, top: top + 0.001, x: 0.405))
            lines.append(line(row.2, top: top, x: 0.62))
        }
        lines.append(line("Lähde: arkisto, jossa lista on säilytetty.", top: 0.3, x: 0.19, width: 0.6))
        return lines
    }

    func testFindsAThreeColumnTableWithBlankCells() throws {
        let tables = TableDetection.tables(in: personnel)
        XCTAssertEqual(tables.count, 1)
        let table = try XCTUnwrap(tables.first)
        XCTAssertEqual(table.rows.count, 5)
        XCTAssertEqual(table.rows[0], ["Puheenjohtaja", "toimitusjohtaja", "Virtanen"])
        XCTAssertEqual(table.rows[3], ["", "tilintarkastaja", "Heikkinen"])
        XCTAssertFalse(table.hasHeader)
        // The title and the note after it aren't part of it.
        XCTAssertFalse(table.lineIndices.contains(0))
        XCTAssertFalse(table.lineIndices.contains(personnel.count - 1))
        XCTAssertEqual(TableDetection.markdown(table), [
            "|  |  |  |", "| --- | --- | --- |",
            "| Puheenjohtaja | toimitusjohtaja | Virtanen |", "| Sihteeri | kamreeri | Koskinen |",
            "| Rahastonhoitaja | kirjanpitäjä | Laine |", "|  | tilintarkastaja | Heikkinen |",
            "| Jäsen | opettaja | Järvinen |",
        ])
    }

    func testTwoColumnProseIsNotATable() {
        let prose = (0..<8).flatMap { i -> [TableDetection.Line] in
            let top = 0.1 + CGFloat(i) * 0.02
            return [line("Eila souti iltaisin saaren ympäri ja", top: top, x: 0.08, width: 0.4),
                    line("seuran johtokunta oli jo keväällä merkinnyt kaikki pyydykset", top: top, x: 0.52, width: 0.4)]
        }
        XCTAssertEqual(TableDetection.tables(in: prose), [])
        // A letter's name and date on one line isn't a table either.
        XCTAssertEqual(TableDetection.tables(in: [line("Matti Meikäläinen", top: 0.05, x: 0.1),
                                                  line("Kaupunki, 1.1.1990", top: 0.05, x: 0.6)]), [])
    }

    func testHeaderWhenTheFirstRowStandsApart() throws {
        var lines: [TableDetection.Line] = [line("Tehtävä", top: 0.1, x: 0.2), line("Nimi", top: 0.1, x: 0.5)]
        for i in 0..<4 {
            let top = 0.14 + CGFloat(i) * 0.016
            lines += [line("tehtävä \(i)", top: top, x: 0.2), line("nimi \(i)", top: top, x: 0.5)]
        }
        let table = try XCTUnwrap(TableDetection.tables(in: lines).first)
        XCTAssertTrue(table.hasHeader)
        XCTAssertEqual(Array(TableDetection.markdown(table).prefix(2)), ["| Tehtävä | Nimi |", "| --- | --- |"])
    }

    func testPageTextJoinLinesAndBlocks() throws {
        var page = Page(fileName: "p.png")
        page.ocrLines = personnel.map { TextLine(text: $0.text, box: $0.box, confidence: 1) }
        let text = page.recognizedText
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "Jäsenluettelo kyläyhdistyksestä")
        XCTAssertEqual(lines[1], "|  |  |  |")
        XCTAssertEqual(lines.last, "Lähde: arkisto, jossa lista on säilytetty.")
        // Join Lines leaves the table as it is, as a block of its own.
        let joined = LineJoining.join(text)
        XCTAssertTrue(joined.contains("|  |  |  |\n| --- | --- | --- |\n| Puheenjohtaja | toimitusjohtaja | Virtanen |"), joined)
        XCTAssertTrue(joined.contains("Jäsenluettelo kyläyhdistyksestä\n\n|"), joined)
        // Export blocks: a table without a header.
        let blocks = DocumentText.blocks(of: joined, markPageBreaks: false)
        guard case .table(let table) = blocks[1] else { return XCTFail("\(blocks)") }
        XCTAssertTrue(table.header.isEmpty)
        XCTAssertEqual(table.rows.count, 5)
        XCTAssertEqual(table.rows[3].map(\.plainText), ["", "tilintarkastaja", "Heikkinen"])
        // Markdown export keeps it; HTML makes a table.
        XCTAssertTrue(RichExport.markdown(joined, resolved: [:]).contains("|  | tilintarkastaja | Heikkinen |"))
        let html = RichExport.html(blocks, resolved: [:], metadata: DocumentMetadata().resolved(setName: "T", textLanguage: "fi"))
        XCTAssertTrue(html.contains("<table>"))
        XCTAssertTrue(html.contains("<tr><td></td><td>tilintarkastaja</td><td>Heikkinen</td></tr>"))
        XCTAssertFalse(html.contains("<thead>"))
    }

    func testTableCellsParse() {
        XCTAssertEqual(Markdown.tableCells("| a | b \\| c |  |"), ["a", "b | c", ""])
        XCTAssertTrue(Markdown.isTableSeparator("| --- | :---: |"))
        XCTAssertFalse(Markdown.isTableSeparator("| a | --- |"))
        XCTAssertTrue(Markdown.isTableLine("| x |"))
        XCTAssertFalse(Markdown.isTableLine("a | b"))
    }

    func testTextPDFWithATable() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("table-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try TextPDFExporter.export(blocks: [.table(.init(alignments: [.none, .none], header: [[.text("a")], [.text("b")]],
                                                          rows: [[[], [.text("c")]]])), .paragraph([.text("Loppu.")])],
                                   metadata: DocumentMetadata().resolved(setName: "T", textLanguage: ""), to: url)
        let pdf = try XCTUnwrap(CGPDFDocument(url as CFURL))
        XCTAssertEqual(pdf.numberOfPages, 1)
    }
}
