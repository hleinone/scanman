import CoreGraphics

/// Tables reconstructed from recognized lines' boxes: lines are grouped into rows by height on
/// the page, and a run of rows whose cells line up in the same columns is a table. Works on
/// any macOS from the OCR the page already has. (Vision's own document recognition, macOS 26+,
/// found no table on a typical scanned personnel list and merged two columns on another, so
/// it isn't used.) Pure, unit tested.
enum TableDetection {
    typealias Line = (text: String, box: CGRect)

    struct Table: Equatable {
        /// Cells by row, top first; "" for a blank cell.
        var rows: [[String]]
        /// The first row is a header.
        var hasHeader: Bool
        /// Indices (into the lines given) of the lines that make up the table.
        var lineIndices: Set<Int>
        /// Top of the table (normalized, origin top-left).
        var top: CGFloat
    }

    /// How far apart (as a share of the page width) left edges may be and still be one column.
    static let columnTolerance: CGFloat = 0.025
    /// Table cells are short; longer lines side by side are columns of prose, not a table.
    static let maxCellLength = 60
    static let maxMedianCellLength = 30

    private struct Cell { var index: Int; var text: String; var box: CGRect }
    private struct Row { var cells: [Cell]; var mid: CGFloat; var top: CGFloat }

    /// The tables among `lines` (boxes normalized, origin bottom-left, as Vision gives them).
    static func tables(in lines: [Line]) -> [Table] {
        guard lines.count >= 6 else { return [] }
        let heights = lines.map(\.box.height).sorted()
        let lineHeight = heights[heights.count / 2]

        // Rows, top first.
        var rows: [Row] = []
        for (index, line) in lines.enumerated().sorted(by: { $0.element.box.midY > $1.element.box.midY }) {
            let cell = Cell(index: index, text: line.text, box: line.box)
            if let last = rows.last, abs(last.mid - line.box.midY) <= lineHeight * 0.6 {
                rows[rows.count - 1].cells.append(cell)
                let n = CGFloat(rows[rows.count - 1].cells.count)
                rows[rows.count - 1].mid = (last.mid * (n - 1) + line.box.midY) / n
                rows[rows.count - 1].top = min(last.top, 1 - line.box.maxY)
            } else {
                rows.append(Row(cells: [cell], mid: line.box.midY, top: 1 - line.box.maxY))
            }
        }
        for i in rows.indices { rows[i].cells.sort { $0.box.minX < $1.box.minX } }

        // Columns: left edges shared by at least three rows of two or more cells.
        let multi = rows.filter { $0.cells.count >= 2 }
        var anchors: [(x: CGFloat, rows: Int)] = []
        for x in multi.flatMap({ $0.cells.map(\.box.minX) }).sorted() {
            if let last = anchors.last, x - last.x <= columnTolerance { continue }
            let count = multi.filter { $0.cells.contains { abs($0.box.minX - x) <= columnTolerance } }.count
            anchors.append((x, count))
        }
        let columns = anchors.filter { $0.rows >= 3 }.map(\.x)
        guard columns.count >= 2 else { return [] }

        func column(of cell: Cell) -> Int? { columns.firstIndex { abs($0 - cell.box.minX) <= columnTolerance } }
        /// A row whose cells each start at a column and end before the next one.
        func fits(_ row: Row) -> Bool {
            row.cells.allSatisfy { cell in
                guard let c = column(of: cell), cell.text.count <= maxCellLength else { return false }
                return c + 1 >= columns.count || cell.box.maxX < columns[c + 1] + columnTolerance / 2
            }
        }

        var tables: [Table] = []
        var i = 0
        while i < rows.count {
            guard rows[i].cells.count >= 2, fits(rows[i]) else { i += 1; continue }
            var j = i
            while j + 1 < rows.count, fits(rows[j + 1]) { j += 1 }
            // A one-cell row at the end is more likely the text after the table.
            while j > i, rows[j].cells.count < 2 { j -= 1 }
            let run = Array(rows[i...j])
            let cells = run.flatMap(\.cells)
            let lengths = cells.map(\.text.count).sorted()
            let used = Set(cells.compactMap { column(of: $0) })
            if run.filter({ $0.cells.count >= 2 }).count >= 3, used.count >= 2,
               lengths[lengths.count / 2] <= maxMedianCellLength {
                let usedColumns = used.sorted()
                let grid = run.map { row -> [String] in
                    var out = Array(repeating: "", count: usedColumns.count)
                    for cell in row.cells {
                        guard let c = column(of: cell), let k = usedColumns.firstIndex(of: c) else { continue }
                        out[k] = out[k].isEmpty ? cell.text : out[k] + " " + cell.text
                    }
                    return out
                }
                // A header stands apart: a clearly bigger gap under it than between the other rows.
                var hasHeader = false
                if run.count >= 4 {
                    let gaps = zip(run.dropFirst(), run.dropFirst(2)).map { $0.mid - $1.mid }.sorted()
                    hasHeader = run[0].mid - run[1].mid > 1.5 * gaps[gaps.count / 2]
                }
                tables.append(Table(rows: grid, hasHeader: hasHeader, lineIndices: Set(cells.map(\.index)),
                                    top: run[0].top))
            }
            i = j + 1
        }
        return tables
    }

    /// The table as Markdown pipe-table lines. Without a header, the header row is empty.
    static func markdown(_ table: Table) -> [String] {
        guard let width = table.rows.map(\.count).max(), width > 0 else { return [] }
        func line(_ cells: [String]) -> String {
            "| " + (0..<width).map { k in
                (k < cells.count ? cells[k] : "").replacingOccurrences(of: "|", with: "\\|")
            }.joined(separator: " | ") + " |"
        }
        var body = table.rows
        let header = table.hasHeader ? body.removeFirst() : Array(repeating: "", count: width)
        return [line(header), "|" + String(repeating: " --- |", count: width)] + body.map(line)
    }
}
