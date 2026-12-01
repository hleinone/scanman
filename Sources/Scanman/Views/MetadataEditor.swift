import SwiftUI

/// Tiedot: the document's details, for the exports' metadata. Saved when closed.
struct MetadataEditor: View {
    @ObservedObject var set: DocumentSet
    @State private var draft = DocumentMetadata()
    /// "Muu…" chosen in the language menu: any code can be typed.
    @State private var otherLanguage = false
    /// Asking Claude for a description and keywords.
    @State private var suggesting: Task<Void, Never>?
    @State private var suggestionError: String?
    /// A suggestion that would replace what was written: shown to accept or dismiss.
    @State private var suggestion: DetailsSuggester.Suggestion?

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
                LabeledContent { suggestionRow(language: defaults.language) } label: { Text(verbatim: "") }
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
        .onDisappear {
            suggesting?.cancel()
            set.setMetadata(draft)
        }
    }

    // MARK: Suggesting with AI

    /// The button, its progress and error, and a suggestion waiting to be accepted.
    @ViewBuilder
    private func suggestionRow(language defaultLanguage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    suggest(language: draft.language.isEmpty ? defaultLanguage : draft.language)
                } label: {
                    Label {
                        Text("Suggest with AI").foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                    }
                }
                // A plain bordered button: on the popover's translucent background the default
                // style drew its title grey, as if it were turned off.
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(!Self.canSuggest(documentText: set.document?.text, running: suggesting != nil))
                .help("Suggest a description and keywords with AI")
                if suggesting != nil {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { suggesting?.cancel(); suggesting = nil }
                        .buttonStyle(.link)
                }
            }
            if let suggestionError {
                Text(suggestionError).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let suggestion {
                SuggestionBox(suggestion: suggestion, onUse: {
                    draft = draft.accepting(suggestion)
                    self.suggestion = nil
                }, onDismiss: { self.suggestion = nil })
            }
        }
    }

    /// The suggest button works whenever the set has document text and nothing is being
    /// asked already; without an API key it says where to add one.
    static func canSuggest(documentText: String?, running: Bool) -> Bool {
        !running && !(documentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Asks Claude; fills the empty fields, and shows what would replace written ones.
    private func suggest(language: String) {
        suggestionError = nil
        suggestion = nil
        guard let key = KeychainStore.readAPIKey() else {
            suggestionError = String(localized: "Suggesting uses Anthropic's Claude API. Add your API key under Scanman > Settings > AI assist.")
            return
        }
        let text = set.document?.text ?? ""
        suggesting = Task {
            defer { suggesting = nil }
            do {
                let result = try await DetailsSuggester.suggest(documentText: text, language: language, apiKey: key)
                guard !Task.isCancelled else { return }
                let (filled, leftover) = draft.filling(with: result)
                draft = filled
                suggestion = leftover
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                suggestionError = error.localizedDescription
            }
        }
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
    /// What was typed couldn't be read: shown under the field until the next entry.
    @State private var invalid: String?
    @State private var calendarShown = false

    var body: some View {
        let value = DocumentDate(stored: date)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Picker("Precision", selection: Binding(
                    get: { value.precision },
                    set: { invalid = nil; date = value.with(precision: $0).stored })) {
                    Text("Day").tag(DocumentDate.Precision.day)
                    Text("Month").tag(DocumentDate.Precision.month)
                    Text("Year").tag(DocumentDate.Precision.year)
                    Text("No Date").tag(DocumentDate.Precision.none)
                }
                .labelsHidden()
                .fixedSize()
                controls(value)
            }
            if let invalid {
                Text(invalid).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if case .text(let text) = value {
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
            // The whole date as text (selected all when entered), read when it's committed.
            SelectAllField(text: value.finnish, placeholder: "1.1.1950", alignment: .left) { typed in
                let parsed = DocumentDate(stored: typed)
                if case .day = parsed {
                    invalid = nil
                    date = parsed.stored
                } else {
                    invalid = String(localized: "“\(typed)” isn't a date: write it as day.month.year, for example 1.1.1950.")
                    date = value.stored
                }
            }
            .frame(width: 100)
            Button { calendarShown = true } label: {
                Image(systemName: "calendar")
            }
            .buttonStyle(.borderless)
            .help("Pick the date from a calendar")
            .popover(isPresented: $calendarShown, arrowEdge: .bottom) {
                DatePicker("Date", selection: Binding(
                    get: { value.pickerDate ?? Date() },
                    set: { invalid = nil; date = DocumentDate.day(from: $0).stored }), displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.graphical)
                    .environment(\.timeZone, DocumentDate.calendar.timeZone)
                    .padding(8)
            }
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

    /// The year as text (selected all when entered), and arrows to step it.
    private func yearField(_ year: Int, set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 2) {
            SelectAllField(text: String(year), alignment: .right) { typed in
                if let y = Int(typed.trimmingCharacters(in: .whitespaces)), (1...9999).contains(y) {
                    invalid = nil
                    set(y)
                } else {
                    invalid = String(localized: "“\(typed)” isn't a year.")
                    set(year)
                }
            }
            .frame(width: 60)
            Stepper("Year", value: Binding(get: { year }, set: { invalid = nil; set(min(max($0, 1), 9999)) }), in: 1...9999)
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

/// A suggested description and keywords that would replace what was written: Käytä or Hylkää.
struct SuggestionBox: View {
    let suggestion: DetailsSuggester.Suggestion
    let onUse: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !suggestion.description.isEmpty {
                Text(suggestion.description).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !suggestion.keywords.isEmpty {
                Text(suggestion.keywords.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Use", action: onUse)
                Button("Dismiss", action: onDismiss)
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }
}
