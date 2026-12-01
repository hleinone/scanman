import SwiftUI
import AppKit

/// A page's scan with its image areas, for the page view and the document view alike. The
/// selected image's area can be changed, fitted or removed, each as an undoable step; an image
/// tag the cursor is in that has no area yet gets one by dragging on the scan (Escape, or a
/// click without a drag, gives that up).
struct FigureScan: View {
    @ObservedObject var set: DocumentSet
    let page: Page
    /// The text editor's tools (Lisää kuva, Escape, going to a tag).
    let tools: EditorTools
    /// Figure ids that have an area, as the editor shows them: a tag the cursor is in whose id
    /// isn't among them is drawn.
    let figuresWithArea: Set<String>
    /// The selected image: its area is selected and editable.
    let selectedFigure: String?
    /// The image tag the text cursor is in.
    let cursorFigure: String?
    /// Saves typed text before an area changes, so the change of its tag doesn't fight
    /// unsaved edits.
    let saveText: () -> Void
    /// The area of tag `id` was drawn: the caller adds it.
    let onDrawn: (_ id: String, _ rect: CGRect) -> Void
    /// An image was selected on the scan (nil: none), when the editor doesn't take it.
    let onSelect: (String?) -> Void
    /// Drawing an area was given up.
    let onDrawingCancelled: () -> Void
    /// Where to scroll to, following the text.
    var follow: ZoomableImageView.Follow? = nil
    /// The scan's zoom and place, kept from page to page (`ScanPlacement`), and this page's
    /// number in the document.
    var placement: ScanPlacementMemory? = nil
    var pageNumber = 0
    @Environment(\.undoManager) private var undoManager

    /// A tag with the cursor in it whose figure has no area: the next drag on the scan draws it.
    private var drawing: String? {
        guard let id = cursorFigure, !figuresWithArea.contains(id) else { return nil }
        return id
    }

    var body: some View {
        let pageID = page.id
        PagePreview(url: set.url(for: page), version: page.imageVersion, marks: PageMarks(check: page.check),
                    figures: page.figureList,
                    onChange: { id, quad in
                        edit(String(localized: "Change Image Area")) { set.updateFigure(id, quad: quad, page: pageID) }
                    },
                    onSnap: { id in
                        edit(String(localized: "Fit Corners")) {
                            if !set.fitFigureCorners(id, page: pageID) { NSSound.beep() }
                        }
                    },
                    onRemove: { id in
                        edit(String(localized: "Remove Image Area")) { set.removeFigure(id, page: pageID) }
                    },
                    selectedFigure: selectedFigure,
                    drawing: drawing,
                    onDrawn: { id, rect in
                        tools.areaDrawn(id)
                        onDrawn(id, rect)
                    },
                    onSelect: { id in tools.areaSelectedOnScan(id, select: onSelect) },
                    onDrawCancelled: cancelDrawing,
                    follow: follow, placement: placement, pageNumber: pageNumber)
            // A new page (or a new image) starts where the last one was (`ScanPlacement`), or
            // at the last chosen fit.
            .id("\(pageID)#\(page.imageVersion)")
            .padding(16)
            // Escape in the text gives up drawing the area too.
            .onChange(of: drawing, initial: true) { _, drawing in
                tools.onEscape = {
                    guard let drawing else { return false }
                    cancelDrawing(drawing)
                    return true
                }
            }
    }

    private func edit(_ actionName: String, _ change: () -> Void) {
        saveText()
        set.editFigures(page: page.id, actionName: actionName, undoManager: undoManager, change)
    }

    private func cancelDrawing(_ id: String) {
        tools.drawingCancelled(id)
        onDrawingCancelled()
    }
}
