import SwiftUI

/// In the page view, once every page is checked and the set isn't combined: a quiet note with
/// the way on to Viimeistely.
struct AllCheckedBanner: View {
    let onFinish: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
            Text("All pages are checked.").font(.callout)
            Spacer()
            Button("Go to Finishing", action: onFinish)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// The page the document view's scan shows, for the page list's quiet mark.
@MainActor
final class CurrentPage: ObservableObject {
    @Published var id: UUID?
}

/// A page row with the current-page mark, observing only the current page (so scrolling the
/// document redraws just the rows, not the whole set view).
struct CurrentPageMarked<Content: View>: View {
    @ObservedObject var current: CurrentPage
    let pageID: UUID
    /// Only while the document text is open (a page opened in the page view is selected).
    let enabled: Bool
    @ViewBuilder let content: (Bool) -> Content

    var body: some View { content(enabled && current.id == pageID) }
}

/// Keeps the current page's row in view in the page list, without taking the focus.
struct CurrentPageScroller: View {
    @ObservedObject var current: CurrentPage
    let proxy: ScrollViewProxy

    var body: some View {
        Color.clear
            .onChange(of: current.id) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
    }
}
