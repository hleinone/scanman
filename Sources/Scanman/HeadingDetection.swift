import CoreGraphics

/// Headings among recognized lines: a short line, set apart from the text above it and not
/// ending a sentence, that's printed bold (thicker strokes than the page's typical line) or
/// clearly larger. Adjacent such lines are one heading. Pure, unit tested.
enum HeadingDetection {
    typealias Line = (text: String, box: CGRect, stroke: Double?)

    struct Heading: Equatable {
        /// Indices of its lines, top first.
        var lines: [Int]
        /// 1 or 2.
        var level: Int
    }

    static let boldRatio = 1.3
    static let largeRatio: CGFloat = 1.35
    static let maxLength = 90
    static let maxLines = 3

    static func headings(in lines: [Line]) -> [Heading] {
        guard lines.count >= 3 else { return [] }
        let heights = lines.map(\.box.height).sorted()
        let lineHeight = heights[heights.count / 2]
        let strokes = lines.compactMap(\.stroke).sorted()
        let typicalStroke = strokes.isEmpty ? nil : strokes[strokes.count / 2]
        let order = lines.indices.sorted { lines[$0].box.midY > lines[$1].box.midY }

        func large(_ i: Int) -> Bool { lines[i].box.height >= lineHeight * largeRatio }
        func candidate(_ i: Int) -> Bool {
            let text = lines[i].text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, text.count <= maxLength, let last = text.last,
                  !".,;:!?…".contains(last), !Markdown.isListItem(text) else { return false }
            let bold = typicalStroke.flatMap { t in lines[i].stroke.map { $0 >= t * boldRatio } } ?? false
            return bold || large(i)
        }
        /// Space between the bottom of line a and the top of line b (b below a).
        func gap(_ a: Int, _ b: Int) -> CGFloat { lines[a].box.minY - lines[b].box.maxY }

        var headings: [Heading] = []
        var k = 0
        while k < order.count {
            guard candidate(order[k]) else { k += 1; continue }
            var group = [order[k]]
            while group.count < maxLines, k + group.count < order.count {
                let next = order[k + group.count]
                guard candidate(next), gap(group.last!, next) < lineHeight * 0.5 else { break }
                group.append(next)
            }
            // Set apart from what's above it (or the first thing on the page).
            let isolated = k == 0 || gap(order[k - 1], group[0]) >= lineHeight * 0.4
            if isolated {
                let level = (group.contains(where: large) || group.count >= 2 || k == 0) ? 1 : 2
                headings.append(Heading(lines: group, level: level))
            }
            k += group.count
        }
        return headings
    }
}
