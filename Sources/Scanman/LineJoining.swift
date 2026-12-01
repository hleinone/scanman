import Foundation

/// "Join lines": turns text with the paper's line breaks into paragraphs. Lines within a
/// paragraph are joined with a space, end-of-line hyphenation is removed (unless the word is
/// really written with a hyphen), and paragraph
/// breaks (blank lines, short last lines, list items) are kept. Markdown headings, image
/// lines and tables stay blocks of their own. Page marker lines
/// (`DocumentText.markerLine`) are looked through, so words and paragraphs that continue on
/// the next page are joined too; the marker then moves to the end of that paragraph.
/// Pure, unit tested.
enum LineJoining {
    /// The text joined, with a hyphen at a line end kept when the macOS spell checker knows
    /// the word only with it (`spellCheckerPreference`) in `language` (a Vision code).
    static func join(_ text: String, language: String) -> String {
        join(text, prefersHyphen: spellCheckerPreference(language: language))
    }

    /// The text joined. `prefersHyphen(hyphenated, joined)` can say that a word broken over
    /// two lines is really written with a hyphen (e.g. from a spell checker); nil if unknown,
    /// and then the hyphen is removed.
    static func join(_ text: String, prefersHyphen: (String, String) -> Bool? = { _, _ in nil }) -> String {
        plan(text, prefersHyphen: prefersHyphen).result
    }

    /// How two neighbouring lines are put together.
    private enum Joint: Equatable {
        case paragraphBreak
        case lineBreak      // kept as its own line, e.g. list items
        case space
        case keepHyphen     // "EU-" + "maat" → "EU-maat"
        case removeHyphen   // "kirjas-" + "tossa" → "kirjastossa"
    }

    private struct Plan {
        /// Non-blank, non-marker lines, trimmed (code as it is; list items and quotes keep their indentation).
        var lines: [String]
        /// Page markers that came right before line i (from the text's marker lines).
        var markersBefore: [Int: [Int]] = [:]
        /// Markers after the last line (e.g. empty last pages).
        var trailingMarkers: [Int] = []
        /// joints[i] is between lines[i] and lines[i + 1].
        var joints: [Joint]

        /// The joined text. Paragraphs are separated by blank lines; page markers stand on
        /// their own between paragraphs.
        var result: String {
            var out = ""
            func emit(_ markers: [Int]) {
                for page in markers {
                    out += (out.isEmpty ? "" : "\n\n") + DocumentText.markerLine(page: page)
                }
            }
            emit(markersBefore[0] ?? [])
            guard let first = lines.first else {
                emit(trailingMarkers)
                return out
            }
            out += (out.isEmpty ? "" : "\n\n") + first
            // Markers met inside a paragraph wait for its end.
            var deferred: [Int] = []
            for (i, joint) in joints.enumerated() {
                let next = lines[i + 1]
                let markers = markersBefore[i + 1] ?? []
                switch joint {
                case .paragraphBreak, .lineBreak:
                    let pending = deferred + markers
                    deferred = []
                    emit(pending)
                    out += (joint == .paragraphBreak || !pending.isEmpty ? "\n\n" : "\n") + next
                case .space:
                    deferred += markers
                    out += " " + next
                case .keepHyphen:
                    deferred += markers
                    if out.last == "¬" || out.last == "\u{00AD}" { out = String(out.dropLast()) + "-" }
                    out += next
                case .removeHyphen:
                    deferred += markers
                    out = String(out.dropLast()) + next
                }
            }
            emit(deferred + trailingMarkers)
            return out
        }
    }

    static let hyphenMarks: Set<Character> = ["-", "¬", "\u{00AD}"]
    static let sentenceEnds: Set<Character> = [".", "!", "?", ":", "…", "\"", "”", "»", "’", "'"]

    /// Works out how to join the lines (see `join`).
    private static func plan(_ text: String, prefersHyphen: (String, String) -> Bool?) -> Plan {
        var lines: [String] = []
        var breakBefore: [Bool] = []
        var markersBefore: [Int: [Int]] = [:]
        var pendingMarkers: [Int] = []
        var pendingBreak = false
        // Lines of code (fenced or indented) are kept exactly, blank ones included.
        var code: [Bool] = []
        var fence: Character?
        var previousBlank = true
        for raw in text.components(separatedBy: "\n") {
            if let marker = DocumentText.page(ofMarkerLine: raw) {
                pendingMarkers.append(marker)
                continue
            }
            var line = raw.trimmingCharacters(in: .whitespaces)
            let fenceLine = line.hasPrefix("```") || line.hasPrefix("~~~")
            let indentedCode = fence == nil && (raw.hasPrefix("    ") || raw.hasPrefix("\t")) && !line.isEmpty
                && !Markdown.isListItem(line) && (previousBlank || code.last == true)
            if fence != nil || fenceLine || indentedCode {
                if let open = fence {
                    if fenceLine && line.first == open { fence = nil }
                } else if fenceLine {
                    fence = line.first
                }
                if !pendingMarkers.isEmpty { markersBefore[lines.count] = pendingMarkers }
                pendingMarkers = []
                lines.append(raw.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression))
                breakBefore.append(pendingBreak)
                code.append(true)
                pendingBreak = false
                previousBlank = false
                continue
            }
            previousBlank = line.isEmpty
            // List items and quotes keep their indentation (nesting).
            if Markdown.isListItem(line) || line.hasPrefix(">") {
                line = String(raw.prefix { $0 == " " || $0 == "\t" }) + line
            }
            if line.isEmpty {
                // Runs of blank lines are one paragraph break.
                pendingBreak = !lines.isEmpty
            } else {
                if !pendingMarkers.isEmpty { markersBefore[lines.count] = pendingMarkers }
                pendingMarkers = []
                lines.append(line)
                breakBefore.append(pendingBreak)
                code.append(false)
                pendingBreak = false
            }
        }
        var plan = Plan(lines: lines, markersBefore: markersBefore, trailingMarkers: pendingMarkers, joints: [])
        guard lines.count > 1 else { return plan }

        let lengths = lines.filter { !isListItem($0) && !Markdown.isStandalone($0) && !Markdown.isTableLine($0) }.map(\.count)
        let median = lengths.median ?? 0

        for i in 0..<(lines.count - 1) {
            let line = lines[i], next = lines[i + 1]
            let quote = isQuote(line), nextQuote = isQuote(next)
            if code[i] || code[i + 1] {
                // Code stays line by line; blocks of it are set apart from the text.
                plan.joints.append(code[i] && code[i + 1] && !breakBefore[i + 1] ? .lineBreak : .paragraphBreak)
            } else if quote || nextQuote {
                // A quote's lines stay its own; it's never joined into a paragraph.
                plan.joints.append(quote && nextQuote && !breakBefore[i + 1] ? .lineBreak : .paragraphBreak)
            } else if isSetextUnderline(next) && !breakBefore[i + 1] {
                // "Title" over "=====" is a heading: kept together.
                plan.joints.append(.lineBreak)
            } else if isSetextUnderline(line) || isRule(line) || isRule(next) {
                plan.joints.append(.paragraphBreak)
            } else if Markdown.isTableLine(line) && Markdown.isTableLine(next) && !breakBefore[i + 1] {
                // A table's rows stay as they are.
                plan.joints.append(.lineBreak)
            } else if breakBefore[i + 1] || Markdown.isStandalone(line) || Markdown.isStandalone(next)
                        || Markdown.isTableLine(line) || Markdown.isTableLine(next) {
                plan.joints.append(.paragraphBreak)
            } else if isListItem(next) {
                plan.joints.append(isListItem(line) ? .lineBreak : .paragraphBreak)
            } else if endsParagraph(line, next: next, median: median) {
                plan.joints.append(.paragraphBreak)
            } else if let joint = hyphenJoint(line, next, prefersHyphen: prefersHyphen) {
                plan.joints.append(joint)
            } else {
                plan.joints.append(.space)
            }
        }
        return plan
    }

    // MARK: Rules

    /// "> quoted".
    static func isQuote(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix(">") }

    /// "=====" or "-----" under a line: a setext heading's underline.
    static func isSetextUnderline(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.count >= 3 && (t.allSatisfy { $0 == "=" } || t.allSatisfy { $0 == "-" })
    }

    /// "***", "___", "- - -": a horizontal rule.
    static func isRule(_ line: String) -> Bool {
        let t = line.filter { !$0.isWhitespace }
        return t.count >= 3 && (t.allSatisfy { $0 == "*" } || t.allSatisfy { $0 == "_" } || t.allSatisfy { $0 == "-" })
    }

    /// "- item", "• item", "* item", "+ item", "1. item", "2) item".
    static func isListItem(_ line: String) -> Bool { Markdown.isListItem(line) }

    /// A short line ending a sentence, followed by a line that starts like a new paragraph.
    static func endsParagraph(_ line: String, next: String, median: Int) -> Bool {
        guard let last = line.last, sentenceEnds.contains(last) else { return false }
        guard median > 0, Double(line.count) < Double(median) * 0.6 else { return false }
        guard let first = next.first else { return false }
        return first.isUppercase || first.isNumber || "-–—•*".contains(first)
    }

    /// Joint for a line ending in a hyphen right after a letter, or nil if it doesn't. The
    /// hyphen is removed unless it's a real one or `prefersHyphen` says the word has it.
    private static func hyphenJoint(_ line: String, _ next: String, prefersHyphen: (String, String) -> Bool?) -> Joint? {
        guard let mark = line.last, hyphenMarks.contains(mark),
              let beforeMark = line.dropLast().last, beforeMark.isLetter || beforeMark.isNumber,
              let first = next.first
        else { return nil }
        let head = String(line.dropLast().reversed().prefix { $0.isLetter || $0.isNumber }.reversed())
        let tail = String(next.prefix { $0.isLetter || $0.isNumber || $0 == "-" })
        // "Etelä-" + "Suomi", "EU-" + "maat", "2-" + "3": a real hyphen.
        if !first.isLowercase || head.allSatisfy({ $0.isUppercase || $0.isNumber }) {
            return .keepHyphen
        }
        return prefersHyphen(head + "-" + tail, head + tail) == true ? .keepHyphen : .removeHyphen
    }

    /// Hyphen preference from the macOS spell checker for a Vision language code ("fi-FI"):
    /// true when only the hyphenated form is a word ("linja-auto"), false when the joined
    /// form is ("kirjoittaa"), nil when the checker doesn't know the language or either form.
    static func spellCheckerPreference(language: String) -> (String, String) -> Bool? {
        let checker = NSSpellCheckerProxy.shared
        guard let code = checker.language(forTextLanguage: language) else { return { _, _ in nil } }
        return { hyphenated, joined in
            let hyphenOK = checker.isWord(hyphenated, language: code)
            let joinedOK = checker.isWord(joined, language: code)
            if hyphenOK && !joinedOK { return true }
            if joinedOK { return false }
            return nil
        }
    }
}
