import SwiftUI

/// Tiedot: the document's details, for the exports' metadata. Saved when closed.
struct MetadataEditor: View {
    @ObservedObject var set: DocumentSet
    @State private var draft = DocumentMetadata()
    /// "Muu…" chosen in the language menu: any code can be typed.
    @State private var otherLanguage = false

    /// The languages in the menu, as codes (BCP 47), named in the app's language.
    static let languages = ["fi", "sv", "en", "de", "ru", "fr", "et", "no", "da", "la"]
    private static let other = "\u{0}other"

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
                LabeledContent("Date") { DateDetailField(date: $draft.date) }
                LabeledContent("Language") { languageField(default: defaults.language) }
                TextField("Description", text: $draft.description, prompt: Text("A short description of the document"), axis: .vertical)
                    .lineLimit(2...4)
                TextField("Keywords", text: $draft.keywords, prompt: Text("subject, place, year"))
                TextField("Source", text: $draft.source, prompt: Text("E.g. an archive or a collection"))
            }
            .formStyle(.columns)
        }
        .padding(16)
        .frame(width: 440)
        .onAppear {
            draft = set.metadata
            otherLanguage = !draft.language.isEmpty && !Self.languages.contains(draft.language)
        }
        .onDisappear { set.setMetadata(draft) }
    }

    /// The language menu (the set's language by default), and with Muu… a field for any code.
    @ViewBuilder
    private func languageField(default code: String) -> some View {
        let selection = Binding<String>(
            get: { otherLanguage ? Self.other : (draft.language.isEmpty ? code : draft.language) },
            set: { new in
                otherLanguage = new == Self.other
                if !otherLanguage { draft.language = new == code ? "" : new }
            })
        HStack(spacing: 6) {
            Picker("Language", selection: selection) {
                ForEach(Self.languages.contains(code) || code.isEmpty ? Self.languages : [code] + Self.languages, id: \.self) {
                    Text(LanguageNames.name(for: $0, capitalized: false)).tag($0)
                }
                Divider()
                Text("Other…").tag(Self.other)
            }
            .labelsHidden()
            .fixedSize()
            if otherLanguage {
                TextField("Language", text: $draft.language, prompt: Text("e.g. smn"))
                    .labelsHidden()
                    .frame(width: 90)
                    .help("A language code (BCP 47), such as \"smn\" for Inari Sami")
            }
        }
    }
}

/// Päivämäärä: how exact (a day, a month, a year, or none) and the date to that precision.
/// Kept in its stored form (`DocumentDate`).
struct DateDetailField: View {
    @Binding var date: String

    var body: some View {
        let value = DocumentDate(stored: date)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Picker("Precision", selection: Binding(
                    get: { value.precision },
                    set: { date = value.with(precision: $0).stored })) {
                    Text("Day").tag(DocumentDate.Precision.day)
                    Text("Month").tag(DocumentDate.Precision.month)
                    Text("Year").tag(DocumentDate.Precision.year)
                    Text("No Date").tag(DocumentDate.Precision.none)
                }
                .labelsHidden()
                .fixedSize()
                controls(value)
            }
            if case .text(let text) = value {
                Text("“\(text)” isn't a date Scanman can read: it's kept as it is. Choose the precision to pick the date instead.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func controls(_ value: DocumentDate) -> some View {
        switch value {
        case .day:
            DatePicker("Date", selection: Binding(
                get: { value.pickerDate ?? Date() },
                set: { date = DocumentDate.day(from: $0).stored }), displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .environment(\.timeZone, DocumentDate.calendar.timeZone)
        case .month(let year, let month):
            Picker("Month", selection: Binding(
                get: { month }, set: { date = DocumentDate.month(year: year, month: $0).stored })) {
                ForEach(1...12, id: \.self) { Text(Self.monthName($0)).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            yearField(year) { date = DocumentDate.month(year: $0, month: month).stored }
        case .year(let year):
            yearField(year) { date = DocumentDate.year($0).stored }
        case .none, .text:
            EmptyView()
        }
    }

    private func yearField(_ year: Int, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 2) {
            TextField("Year", value: Binding(get: { year }, set: { set(min(max($0, 1), 9999)) }),
                      format: .number.grouping(.never))
                .labelsHidden()
                .frame(width: 56)
                .multilineTextAlignment(.trailing)
            Stepper("Year", value: Binding(get: { year }, set: { set(min(max($0, 1), 9999)) }), in: 1...9999)
                .labelsHidden()
        }
    }

    /// The month's name in the app's language ("heinäkuu", "July").
    static func monthName(_ month: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = LanguageNames.uiLocale
        return formatter.standaloneMonthSymbols[month - 1]
    }
}
