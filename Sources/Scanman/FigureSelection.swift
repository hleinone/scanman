import CoreGraphics

/// The image selected in the document view: one state that the scan (its area, with handles,
/// on its page) and the preview (a ring around its image) are both drawn from, so they can't
/// disagree. Pure, unit tested.
///
/// The rules:
/// - Selecting an image (on the scan, in the preview, or by the Markdown cursor going into
///   its tag) selects it in both, and the scan shows its page.
/// - Clicking elsewhere in the preview, on empty space on the scan, or Escape on the scan,
///   clears it in both; so does the Markdown cursor leaving the tag.
/// - Switching between Markdown and Esikatselu clears it.
/// - Scrolling the text so that the scan follows it to another page clears it; scrolling
///   within the selected image's page keeps it. Only the user's own scrolling counts: what the
///   app scrolls (bringing the selected image into view) doesn't, and selecting cancels a
///   follow still waiting to happen.
/// - Clicking text (not an image) in the preview or the Markdown clears it; the scan goes to
///   the clicked text's page.
struct FigureSelection: Equatable {
    private(set) var figure: String?
    /// The selected image's page (1-based): the scan shows it while it's selected.
    private(set) var page: Int?

    mutating func select(_ figure: String?, page: Int?) {
        guard let figure, let page else { return clear() }
        self.figure = figure
        self.page = page
    }

    mutating func clear() {
        figure = nil
        page = nil
    }

    /// The scan followed the text to `page`.
    mutating func scanFollowed(toPage page: Int) {
        if let selected = self.page, selected != page { clear() }
    }

    mutating func modeSwitched() { clear() }

    mutating func textClicked() { clear() }

    /// The page the scan shows: the selected image's, else the one it follows.
    func shownPage(following page: Int) -> Int { self.page ?? page }
}

extension ScrollSync {
    /// The clip origin that brings `target` into view by moving the page only (never zooming):
    /// as little as needed, centring an axis the area fits in and showing its start on one it
    /// doesn't. Nil when it already shows whole.
    static func panRevealing(_ target: CGRect, visible: CGRect, margin: CGFloat = 12) -> CGPoint? {
        if visible.contains(target) { return nil }
        func axis(_ minT: CGFloat, _ maxT: CGFloat, _ minV: CGFloat, _ size: CGFloat) -> CGFloat {
            if maxT - minT + 2 * margin > size { return minT - margin }
            if minT - margin < minV { return minT - margin }
            if maxT + margin > minV + size { return maxT + margin - size }
            return minV
        }
        return CGPoint(x: axis(target.minX, target.maxX, visible.minX, visible.width),
                       y: axis(target.minY, target.maxY, visible.minY, visible.height))
    }
}
