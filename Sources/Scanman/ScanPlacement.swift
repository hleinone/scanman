import CoreGraphics

/// How the scan sits in its view: its zoom and the visible area's place on the page. Kept
/// when the scan goes to another page, so the new page shows at the same zoom and the same
/// horizontal place, at its top going forward and at its bottom going back. Pure, unit tested.
struct ScanPlacement: Equatable {
    /// How the page is sized: a fit mode keeps its meaning on a page of another shape.
    var fit: ZoomableImageView.FitMode
    /// The zoom relative to fitting the page's width (what counts when `fit` is `.none`).
    var zoom: Double
    /// The visible area's left edge, as a fraction of the page's width.
    var left: Double
    /// The visible area's top edge, as a fraction of the page's height.
    var top: Double
    /// The page shown, by its number in the document.
    var page: Int

    /// Where page `page` goes when it replaces the page this placement is from: its
    /// magnification and the visible area's origin (in the page's coordinates, from its top
    /// left). Fit page and fit width fit the new page; otherwise the zoom stays. The left edge
    /// stays (as far as the page goes). Going forward the page shows from its top, going back
    /// to its bottom, and the same page (its image changed) stays where it was.
    func entering(page: Int, pageSize: CGSize, viewSize: CGSize,
                  maxZoom: CGFloat = ZoomableImageView.maxZoom) -> (magnification: CGFloat, origin: CGPoint) {
        guard pageSize.width > 0, pageSize.height > 0, viewSize.width > 0, viewSize.height > 0 else {
            return (1, .zero)
        }
        let widthFit = viewSize.width / pageSize.width
        let pageFit = min(widthFit, viewSize.height / pageSize.height)
        let magnification: CGFloat
        switch fit {
        case .page: magnification = pageFit
        case .width: magnification = widthFit
        case .none: magnification = min(max(CGFloat(zoom) * widthFit, pageFit), pageFit * maxZoom)
        }
        let visible = CGSize(width: viewSize.width / magnification, height: viewSize.height / magnification)
        let maxX = max(pageSize.width - visible.width, 0), maxY = max(pageSize.height - visible.height, 0)
        let x = min(max(CGFloat(left) * pageSize.width, 0), maxX)
        let y: CGFloat
        if page > self.page {
            y = 0
        } else if page < self.page {
            y = maxY
        } else {
            y = min(max(CGFloat(top) * pageSize.height, 0), maxY)
        }
        return (magnification, CGPoint(x: x, y: y))
    }

    /// The placement of a page shown at `magnification` with its visible area at `visible`.
    static func current(fit: ZoomableImageView.FitMode, magnification: CGFloat, visible: CGRect,
                        pageSize: CGSize, viewWidth: CGFloat, page: Int) -> ScanPlacement? {
        guard pageSize.width > 0, pageSize.height > 0, viewWidth > 0, magnification > 0 else { return nil }
        return ScanPlacement(fit: fit, zoom: Double(magnification / (viewWidth / pageSize.width)),
                             left: Double(max(visible.minX, 0) / pageSize.width),
                             top: Double(max(visible.minY, 0) / pageSize.height), page: page)
    }
}

/// The last placement of a scan pane, kept across its pages.
@MainActor
final class ScanPlacementMemory {
    var last: ScanPlacement?
}
