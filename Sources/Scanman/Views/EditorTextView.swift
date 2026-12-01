import AppKit

/// The text editors' text view (TextKit 1): plain Markdown source, plus going to an image
/// tag and inserting or removing one as an undoable edit.
final class EditorTextView: NSTextView {
    private func lines() -> [NSRange] { MarkdownEditor.lineRanges(in: string as NSString) }

    /// Selects the image tag line of figure `id` and scrolls it into view, without taking
    /// the keyboard. Returns false if the text has no such line.
    @discardableResult
    func reveal(figure id: String, indicate: Bool = true) -> Bool {
        let s = string as NSString
        guard let line = lines().first(where: { Markdown.figureID(inLine: s.substring(with: $0)) == id }) else { return false }
        setSelectedRange(line)
        scrollRangeToVisible(line)
        if indicate { showFindIndicator(for: line) }
        return true
    }

    /// The figure whose image tag line the cursor is on.
    var figureAtCursor: String? {
        let s = string as NSString
        guard s.length > 0 else { return nil }
        let location = min(selectedRange().location, s.length)
        let line = s.lineRange(for: NSRange(location: min(location, s.length - 1), length: 0))
        // At the very end, after a final line break, the cursor is on an empty line.
        if location == s.length, s.length > 0, s.hasSuffix("\n") { return nil }
        return Markdown.figureID(inLine: s.substring(with: line).trimmingCharacters(in: .newlines))
    }

    /// Lisää kuva: `tag` on a line of its own where the cursor is (before the cursor's line,
    /// or after it when the cursor is at the end of a line with text), as an undoable edit,
    /// with the cursor then in the tag. False if it couldn't go there.
    @discardableResult
    func insertTagLine(_ tag: String) -> Bool {
        let s = string as NSString
        var location = 0
        for _ in 0..<tagInsertionLine where location < s.length {
            location = NSMaxRange(s.lineRange(for: NSRange(location: location, length: 0)))
        }
        // At the very end of a text without a final line break, the tag starts a new line.
        let afterLastLine = location >= s.length && s.length > 0 && !s.hasSuffix("\n")
        var candidates: [(range: NSRange, text: String)] = [
            (NSRange(location: location, length: 0), afterLastLine ? "\n" + tag : tag + "\n"),
        ]
        // Right before a page marker line (which can't be typed into): at the end of the line
        // before it instead.
        if location > 0 { candidates.append((NSRange(location: location - 1, length: 0), "\n" + tag)) }
        for candidate in candidates where shouldChangeText(in: candidate.range, replacementString: candidate.text) {
            textStorage?.replaceCharacters(in: candidate.range, with: candidate.text)
            didChangeText()
            let start = candidate.range.location + (candidate.text.hasPrefix("\n") ? 1 : 0)
            setSelectedRange(NSRange(location: start, length: 0))
            scrollRangeToVisible(NSRange(location: start, length: (tag as NSString).length))
            return true
        }
        return false
    }

    /// Takes figure `id`'s tag line (with its line break) out, as an undoable edit.
    @discardableResult
    func removeTagLine(figure id: String) -> Bool {
        let s = string as NSString
        var location = 0
        while location < s.length {
            let line = s.lineRange(for: NSRange(location: location, length: 0))
            if Markdown.figureID(inLine: s.substring(with: line).trimmingCharacters(in: .newlines)) == id {
                var range = line
                // The last line has no break after it: take the one before it.
                if !s.substring(with: line).hasSuffix("\n"), range.location > 0 { range = NSRange(location: range.location - 1, length: range.length + 1) }
                guard shouldChangeText(in: range, replacementString: "") else { return false }
                textStorage?.replaceCharacters(in: range, with: "")
                didChangeText()
                return true
            }
            location = NSMaxRange(line)
        }
        return false
    }

    /// The line a new image tag goes before: the cursor's line, or the next one when the
    /// cursor is at the end of a line with text.
    var tagInsertionLine: Int {
        let s = string as NSString
        let cursor = min(selectedRange().location, s.length)
        let line = s.lineRange(for: NSRange(location: cursor, length: 0))
        let before = s.substring(to: line.location).filter { $0 == "\n" }.count
        let hasBreak = s.substring(with: line).hasSuffix("\n")
        let contentEnd = NSMaxRange(line) - (hasBreak ? 1 : 0)
        return cursor == contentEnd && contentEnd > line.location ? before + 1 : before
    }
}
