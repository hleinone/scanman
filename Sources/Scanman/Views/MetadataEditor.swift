import SwiftUI
import AppKit

/// Tiedot: the document's details, for the exports' metadata. Saved as they're typed (shortly
/// after typing stops), and when the popover closes or the app quits.
struct MetadataEditor: View {
    @ObservedObject var set: DocumentSet
    /// Starts with the set's details (not filled in later, on appear): the popover takes its
    /// size from the first layout, and with empty fields it was sized for a one-line
    /// description, which was then squeezed.
    @State private var draft: DocumentMetadata

    init(set: DocumentSet) {
        self.set = set
        _draft = State(initialValue: set.metadata)
        _otherLanguage = State(initialValue: !set.metadata.language.isEmpty
                               && !Self.languages.contains(set.metadata.language))
    }
    /// "Muu…" chosen in the language menu: any code can be typed.
    @State private var otherLanguage: Bool
    /// Asking Claude for a description and keywords.
    @State private var suggesting: Task<Void, Never>?
    /// Which ask `suggesting` is: a cancelled one finishing late leaves a newer one alone.
    @State private var suggestingRun = UUID()
    @State private var suggestionError: String?
    /// A suggestion that would replace what was written: shown to accept or dismiss.
    @State private var suggestion: DetailsSuggester.Suggestion?

    /// The languages in the menu, as codes (BCP 47), named in the app's language.
    static let languages = ["fi", "sv", "en", "de", "ru", "fr", "et", "no", "da", "la"]
    private static let other = "\u{0}other"

    var body: some View {
        let defaults = DocumentMetadata().resolved(setName: set.name, textLanguage: set.textLanguage)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Document Details").font(.headline)
                Spacer()
                suggestButton(language: defaults.language)
            }
            suggestionStatus
            Text("Written into the exports' metadata (file properties), not into their text.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Form {
                TextField("Title", text: $draft.title, prompt: Text(defaults.title))
                TextField("Author", text: $draft.author, prompt: Text("First Name Last Name"))
                LabeledContent("Date") { DateDetailField(date: $draft.date) }
                LabeledContent("Language") { languageField(default: defaults.language) }
                // Line limits high enough that all of the text shows when the field isn't being
                // edited (a vertical field cuts off what's past its limit until it's focused).
                TextField("Description", text: $draft.description, prompt: Text("A short description of the document"),
                          axis: .vertical)
                    // Always a box of several lines, growing with the text; its full height
                    // asked for, or the popover sizes it as its first lines only.
                    .lineLimit(3...10)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Keywords", text: Binding(
                    get: { draft.keywords },
                    // One value: a line break becomes a space.
                    set: { draft.keywords = Self.oneLine($0) }), prompt: Text("subject, place, year"), axis: .vertical)
                    .lineLimit(1...4)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Source", text: $draft.source, prompt: Text("E.g. an archive or a collection"))
            }
            .formStyle(.columns)
        }
        .padding(16)
        .frame(width: 440)
        .task(id: draft) {
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            set.setMetadata(draft)
        }
        .onDisappear {
            suggesting?.cancel()
            set.setMetadata(draft)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            set.setMetadata(draft)
        }
    }

    /// The details are saved once typing has stopped this long.
    private static let saveDelay: Duration = .milliseconds(800)

    // MARK: Suggesting with AI

    /// Ehdota tekoälyllä, at the top right; while asking, its progress and Cancel instead.
    /// When it can't be used, a caption says why.
    @ViewBuilder
    private func suggestButton(language defaultLanguage: String) -> some View {
        let reason = Self.suggestUnavailableReason(documentText: set.document?.text, running: suggesting != nil)
        VStack(alignment: .trailing, spacing: 2) {
            if suggesting != nil {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { suggesting?.cancel(); suggesting = nil }
                        .buttonStyle(.link)
                }
            } else {
                Button {
                    suggest(language: draft.language.isEmpty ? defaultLanguage : draft.language)
                } label: {
                    Label("Suggest", systemImage: "sparkles")
                }
                // Drawn in its own colours: the system styles draw a popover's buttons grey
                // (or without a label) whenever its window isn't the active one, which made
                // Ehdota look turned off although it worked.
                .buttonStyle(AIButtonStyle())
                .disabled(reason != nil)
                .help(reason ?? String(localized: "Suggest a description, keywords, and the author, date and language where the document states them, with AI"))
            }
            if let reason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Why Ehdota can't be used now, or nil when it can (a missing API key is told on click).
    static func suggestUnavailableReason(documentText: String?, running: Bool) -> String? {
        if running { return String(localized: "Getting a suggestion…") }
        if (documentText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "Combine the pages into a document first")
        }
        return nil
    }

    /// An error, and a suggestion for fields that already have a value, to accept or dismiss.
    @ViewBuilder
    private var suggestionStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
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

    /// `text` with its line breaks as spaces.
    static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    /// The suggest button works whenever the set has document text and nothing is being
    /// asked already; without an API key it says where to add one.
    static func canSuggest(documentText: String?, running: Bool) -> Bool {
        suggestUnavailableReason(documentText: documentText, running: running) == nil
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
        let run = UUID()
        suggestingRun = run
        suggesting = Task {
            defer { if suggestingRun == run { suggesting = nil } }
            do {
                let result = try await DetailsSuggester.suggest(documentText: text, language: language,
                                                                setLanguage: set.textLanguage, apiKey: key)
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
            SelectAllField(text: value.finnish, placeholder: "1.1.1950", alignment: .left, onChange: { typed in
                // A whole date as it's typed; anything else waits for the end of typing.
                if case .day = DocumentDate(stored: typed) { date = DocumentDate(stored: typed).stored }
            }) { typed in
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
            SelectAllField(text: String(year), alignment: .right, onChange: { typed in
                if let y = Self.year(typed) { set(y) }
            }) { typed in
                if let y = Self.year(typed) {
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

    /// A typed year (1–9999), or nil.
    static func year(_ typed: String) -> Int? {
        Int(typed.trimmingCharacters(in: .whitespaces)).flatMap { (1...9999).contains($0) ? $0 : nil }
    }

    /// The month's name in the app's language ("heinäkuu", "July").
    static func monthName(_ month: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = LanguageNames.uiLocale
        return formatter.standaloneMonthSymbols[month - 1]
    }
}

/// Suggested details that would replace what was written (or, for an author or date stated
/// in the middle of the document, fill it): Käytä or Hylkää.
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
            if let author = suggestion.author { field("Author", author) }
            if let date = suggestion.date { field("Date", DocumentDate(stored: date).finnish) }
            if let language = suggestion.language { field("Language", LanguageNames.name(for: language, capitalized: false)) }
            HStack {
                Button("Use", action: onUse)
                Button("Dismiss", action: onDismiss)
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
    }

    private func field(_ name: LocalizedStringKey, _ value: String) -> some View {
        (Text(name) + Text(verbatim: ": ") + Text(verbatim: value)).font(.callout)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A neutral button with its icon and label in the AI purple (as the app's other AI marks),
/// drawn the same whether its window is active or not; only a disabled one is faded. Not the
/// accent colour, which with the Graphite accent is the same grey as a turned-off button.
struct AIButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.body.weight(.medium))
            .foregroundStyle(Color(nsColor: .systemPurple))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.07))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
            )
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
