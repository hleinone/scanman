import AppKit

/// Small pictures of image areas, cropped from the page previews, for the text editors.
enum FigureThumbnails {
    struct Source: Hashable {
        var id: String
        var imageURL: URL
        var imageVersion: Int
        var quad: Quad
    }

    static func sources(for page: Page, imageURL: URL) -> [Source] {
        page.figureList.map { Source(id: $0.id, imageURL: imageURL, imageVersion: page.imageVersion, quad: $0.quad) }
    }

    /// Thumbnails by figure id, at most `maxSide` points. Off the main thread.
    static func make(_ sources: [Source], maxSide: CGFloat = 128) async -> [String: NSImage] {
        await Task.detached(priority: .utility) {
            var result: [String: NSImage] = [:]
            for source in sources {
                guard let preview = ThumbnailCache.shared.image(for: source.imageURL, version: source.imageVersion, maxPixel: 1400),
                      let image = preview.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                // The same perspective-corrected crop as the export, from the preview.
                guard let cropped = QuadImage.crop(image, quad: source.quad), cropped.width > 0, cropped.height > 0 else { continue }
                let scale = min(maxSide / CGFloat(cropped.width), maxSide / CGFloat(cropped.height), 1)
                result[source.id] = NSImage(cgImage: cropped, size: CGSize(width: CGFloat(cropped.width) * scale,
                                                                          height: CGFloat(cropped.height) * scale))
            }
            return result
        }.value
    }
}

/// The text editors' text view (TextKit 1): plain Markdown source, plus going to an image
/// tag and inserting or removing one as an undoable edit.
final class EditorTextView: NSTextView {
    private func lines() -> [NSRange] { DocumentEditor.lineRanges(in: string as NSString) }

    /// Selects the image tag line of figure `id` and scrolls it into view, without taking
    /// the keyboard. Returns false if the text has no such line.
    @discardableResult
    func reveal(figure id: String) -> Bool {
        let s = string as NSString
        guard let line = lines().first(where: { Markdown.figureID(inLine: s.substring(with: $0)) == id }) else { return false }
        setSelectedRange(line)
        scrollRangeToVisible(line)
        showFindIndicator(for: line)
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

    /// Puts an image tag on a line of its own at the cursor (undoable, like typing) and leaves
    /// the cursor in it.
    func insertImageTag(id: String, description: String) {
        let s = string as NSString
        let cursor = min(selectedRange().location, s.length)
        let line = s.lineRange(for: NSRange(location: cursor, length: 0))
        let tag = Markdown.placeholder(id: id, description: description)
        let hasBreak = s.substring(with: line).hasSuffix("\n")
        let contentEnd = NSMaxRange(line) - (hasBreak ? 1 : 0)
        // At the end of a line with text: after it. Otherwise before the cursor's line.
        let after = cursor == contentEnd && contentEnd > line.location
        let insertion: Int, text: String
        if after {
            insertion = hasBreak ? NSMaxRange(line) : s.length
            text = hasBreak ? tag + "\n" : "\n" + tag
        } else if line.location >= s.length {
            insertion = s.length
            text = tag
        } else {
            insertion = line.location
            text = tag + "\n"
        }
        let range = NSRange(location: insertion, length: 0)
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        undoManager?.setActionName(String(localized: "Add Image"))
        let tagStart = insertion + (text.hasPrefix("\n") ? 1 : 0)
        setSelectedRange(NSRange(location: tagStart + (tag as NSString).length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    /// Removes figure `id`'s tag line (undoable). Returns false if there's none.
    @discardableResult
    func removeImageTag(id: String) -> Bool {
        let s = string as NSString
        guard let content = lines().first(where: { Markdown.figureID(inLine: s.substring(with: $0)) == id }) else { return false }
        var range = s.lineRange(for: content)
        // The last line has no break after it: take the one before it instead.
        if NSMaxRange(range) == s.length, !s.substring(with: range).hasSuffix("\n"), range.location > 0 {
            range = NSRange(location: range.location - 1, length: range.length + 1)
        }
        guard shouldChangeText(in: range, replacementString: "") else { return false }
        textStorage?.replaceCharacters(in: range, with: "")
        didChangeText()
        return true
    }
}
