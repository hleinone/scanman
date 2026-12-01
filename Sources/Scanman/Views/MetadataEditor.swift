import SwiftUI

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
