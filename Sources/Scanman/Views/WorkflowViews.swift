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

/// Tiedot: the document's details, for the exports' metadata. Saved when closed.
struct MetadataEditor: View {
    @ObservedObject var set: DocumentSet
    @State private var draft = DocumentMetadata()

    var body: some View {
        let defaults = DocumentMetadata().resolved(setName: set.name, textLanguage: set.textLanguage)
        VStack(alignment: .leading, spacing: 10) {
            Text("Document Details").font(.headline)
            Text("Written into the exports' metadata (file properties), not into their text.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Title", text: $draft.title, prompt: Text(defaults.title))
                TextField("Author", text: $draft.author, prompt: Text("First Name Last Name"))
                TextField("Date", text: $draft.date, prompt: Text("1.1.1950 or 1950"))
                TextField("Language", text: $draft.language, prompt: Text(defaults.language))
                TextField("Description", text: $draft.description, prompt: Text("A short description of the document"), axis: .vertical)
                    .lineLimit(2...4)
                TextField("Keywords", text: $draft.keywords, prompt: Text("subject, place, year"))
                TextField("Source", text: $draft.source, prompt: Text("E.g. an archive or a collection"))
            }
            .formStyle(.columns)
        }
        .padding(16)
        .frame(width: 420)
        .onAppear { draft = set.metadata }
        .onDisappear { set.setMetadata(draft) }
    }
}
