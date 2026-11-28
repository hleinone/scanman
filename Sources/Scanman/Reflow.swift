import Foundation

/// "Join lines": turns text with the paper's line breaks into paragraphs. Lines within a
/// paragraph are joined with a space, end-of-line hyphenation is removed, and paragraph
/// breaks (blank lines, short last lines, list items) are kept. Pure, unit tested.
enum Reflow {
    /// A line that ended in a hyphen and was joined with the next one.
    struct HyphenJoin: Identifiable, Equatable {
        let id: Int
        /// The word as written across the lines, e.g. "linja-auto".
        let hyphenated: String
        /// The word without the hyphen, e.g. "linjaauto".
        let joined: String
        /// Proposed choice: true removes the hyphen.
        var removeHyphen: Bool
    }

    /// How two neighbouring lines are put together.
    enum Joint: Equatable {
        case paragraphBreak
        case lineBreak      // kept as its own line, e.g. list items
        case space
        case keepHyphen     // "EU-" + "maat" → "EU-maat"
        case hyphen(Int)    // a HyphenJoin, decided by the user
    }

    struct Plan: Equatable {
        /// Non-blank lines, trimmed.
        var lines: [String]
        /// joints[i] is between lines[i] and lines[i + 1].
        var joints: [Joint]
        var hyphens: [HyphenJoin]

        /// The reflowed text with the hyphen choices in `hyphens`.
        var result: String {
            guard var out = lines.first else { return "" }
            for (i, joint) in joints.enumerated() {
                let next = lines[i + 1]
                switch joint {
                case .paragraphBreak: out += "\n\n" + next
                case .lineBreak: out += "\n" + next
                case .space: out += " " + next
                case .keepHyphen:
                    if out.last == "¬" || out.last == "\u{00AD}" { out = String(out.dropLast()) + "-" }
                    out += next
                case .hyphen(let id):
                    if hyphens.first(where: { $0.id == id })?.removeHyphen ?? true {
                        out = String(out.dropLast()) + next
                    } else {
                        if out.last == "¬" || out.last == "\u{00AD}" { out = String(out.dropLast()) + "-" }
                        out += next
                    }
                }
            }
            return out
        }
    }

    static let hyphenMarks: Set<Character> = ["-", "¬", "\u{00AD}"]
    static let sentenceEnds: Set<Character> = [".", "!", "?", ":", "…", "\"", "”", "»", "’", "'"]

    /// Works out how to join the lines. `prefersHyphen(hyphenated, joined)` can say that a
    /// word is really written with a hyphen (e.g. from a spell checker); return nil if unknown.
    static func plan(_ text: String, prefersHyphen: (String, String) -> Bool? = { _, _ in nil }) -> Plan {
        // Collapse runs of blank lines into one paragraph break.
        var lines: [String] = []
        var breakBefore: [Bool] = []
        var pendingBreak = false
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                pendingBreak = !lines.isEmpty
            } else {
                lines.append(line)
                breakBefore.append(pendingBreak)
                pendingBreak = false
            }
        }
        guard lines.count > 1 else { return Plan(lines: lines, joints: [], hyphens: []) }

        let lengths = lines.filter { !isListItem($0) }.map(\.count).sorted()
        let median = lengths.isEmpty ? 0 : lengths[lengths.count / 2]

        var joints: [Joint] = []
        var hyphens: [HyphenJoin] = []
        for i in 0..<(lines.count - 1) {
            let line = lines[i], next = lines[i + 1]
            if breakBefore[i + 1] {
                joints.append(.paragraphBreak)
            } else if isListItem(next) {
                joints.append(isListItem(line) ? .lineBreak : .paragraphBreak)
            } else if endsParagraph(line, next: next, median: median) {
                joints.append(.paragraphBreak)
            } else if let joint = hyphenJoint(line, next, id: hyphens.count, prefersHyphen: prefersHyphen) {
                if case .hyphen = joint.0, let h = joint.1 { hyphens.append(h) }
                joints.append(joint.0)
            } else {
                joints.append(.space)
            }
        }
        return Plan(lines: lines, joints: joints, hyphens: hyphens)
    }

    static func reflow(_ text: String, prefersHyphen: (String, String) -> Bool? = { _, _ in nil }) -> String {
        plan(text, prefersHyphen: prefersHyphen).result
    }

    // MARK: Rules

    /// "- item", "• item", "* item", "1. item", "2) item".
    static func isListItem(_ line: String) -> Bool {
        line.range(of: #"^([-–•*]|\d{1,3}[.)])\s"#, options: .regularExpression) != nil
    }

    /// A short line ending a sentence, followed by a line that starts like a new paragraph.
    static func endsParagraph(_ line: String, next: String, median: Int) -> Bool {
        guard let last = line.last, sentenceEnds.contains(last) else { return false }
        guard median > 0, Double(line.count) < Double(median) * 0.6 else { return false }
        guard let first = next.first else { return false }
        return first.isUppercase || first.isNumber || "-–—•*".contains(first)
    }

    /// Joint for a line ending in a hyphen right after a letter, or nil if it doesn't.
    static func hyphenJoint(_ line: String, _ next: String, id: Int,
                            prefersHyphen: (String, String) -> Bool?) -> (Joint, HyphenJoin?)? {
        guard let mark = line.last, hyphenMarks.contains(mark),
              let beforeMark = line.dropLast().last, beforeMark.isLetter || beforeMark.isNumber,
              let first = next.first
        else { return nil }
        let head = String(line.dropLast().reversed().prefix { $0.isLetter || $0.isNumber }.reversed())
        let tail = String(next.prefix { $0.isLetter || $0.isNumber || $0 == "-" })
        // "Etelä-" + "Suomi", "EU-" + "maat", "2-" + "3": a real hyphen.
        if !first.isLowercase || head.allSatisfy({ $0.isUppercase || $0.isNumber }) {
            return (.keepHyphen, nil)
        }
        let hyphenated = head + "-" + tail
        let joined = head + tail
        let remove = !(prefersHyphen(hyphenated, joined) ?? false)
        return (.hyphen(id), HyphenJoin(id: id, hyphenated: hyphenated, joined: joined, removeHyphen: remove))
    }

    /// Hyphen preference from the macOS spell checker for a Vision language code ("fi-FI"):
    /// true when only the hyphenated form is a word ("linja-auto"), false when the joined
    /// form is ("kirjoittaa"), nil when the checker doesn't know the language or either form.
    static func spellCheckerPreference(language: String) -> (String, String) -> Bool? {
        let code = String(language.prefix { $0 != "-" && $0 != "_" })
        let checker = NSSpellCheckerProxy.shared
        guard !code.isEmpty, checker.knows(code) else { return { _, _ in nil } }
        return { hyphenated, joined in
            let hyphenOK = checker.isWord(hyphenated, language: code)
            let joinedOK = checker.isWord(joined, language: code)
            if hyphenOK && !joinedOK { return true }
            if joinedOK { return false }
            return nil
        }
    }
}
