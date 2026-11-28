import SwiftUI

/// Join Lines… for the whole set: checks for unfilled gaps and pages still being read, then
/// previews the joined document with every removed hyphen listed for review.
struct DocumentJoinSheet: View {
    @ObservedObject var set: DocumentSet
    /// Open the gap filler on this page, once the sheet has closed.
    let onFillGapsFirst: (UUID) -> Void
    let onJoined: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var proceed = false
    @State private var plan: LineJoining.Plan?

    private var gapPages: [(number: Int, gaps: Int)] { self.set.pagesWithGaps }
    private var reading: Int { self.set.reading.count }
    private var needsCheck: Bool { !proceed && (!gapPages.isEmpty || reading > 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Join Lines").font(.headline)
            if needsCheck {
                precheck
            } else if let plan {
                preview(plan)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    .task { makePlan() }
            }
        }
        .padding(20)
        .frame(width: 820)
    }

    private func makePlan() {
        // The spell checker decides which hyphens are part of the word ("linja-auto").
        plan = LineJoining.plan(set.combinedPageText, prefersHyphen: LineJoining.spellCheckerPreference(language: set.textLanguage))
    }

    // MARK: Before joining

    private var precheck: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Join lines when all pages are scanned and checked: lines are joined over the whole set, so words and paragraphs that continue on the next page are joined too.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if reading > 0 {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(reading == 1
                         ? String(localized: "1 page is still being read. This continues by itself when it's done.")
                         : String(localized: "\(reading) pages are still being read. This continues by itself when they're done."))
                }
            }
            if !gapPages.isEmpty {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Some pages still have [?] gaps:")
                        Text(verbatim: gapPages.map { page in
                            page.gaps == 1
                                ? String(localized: "Page \(page.number): 1 gap")
                                : String(localized: "Page \(page.number): \(page.gaps) gaps")
                        }.joined(separator: ", "))
                        .foregroundStyle(.secondary)
                        Text("Gaps are easiest to fill on the pages, where each one is shown on the scan.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Join Anyway") { proceed = true }
                if let first = gapPages.first, set.pages.indices.contains(first.number - 1) {
                    Button("Fill Gaps First") {
                        onFillGapsFirst(set.pages[first.number - 1].id)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    // MARK: Preview

    private func preview(_ plan: LineJoining.Plan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                Text(verbatim: DocumentEditor.display(plan.result).replacingOccurrences(of: String(DocumentText.markerPrefix), with: ""))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(8)
            }
            .frame(height: 320)
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))

            if !plan.hyphens.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hyphens at line ends")
                        .font(.subheadline.weight(.semibold))
                    Text("Checked: the hyphen is removed. Uncheck words that are really written with a hyphen, like linja-auto.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(plan.hyphens) { hyphen in
                                Toggle(isOn: binding(for: hyphen.id)) {
                                    HStack {
                                        Text(verbatim: "\(hyphen.hyphenated.replacingOccurrences(of: "-", with: "-|", options: [], range: hyphen.hyphenated.range(of: "-"))) → \(hyphen.joined)")
                                            .monospaced()
                                        Text(verbatim: pageLabel(hyphen))
                                            .font(.caption)
                                            .foregroundStyle(hyphen.fromPage != hyphen.toPage ? Color.accentColor : Color.secondary)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 130)
                }
            }

            if set.document?.edited == true {
                Label("This replaces the document text. Edits you made in it will be lost.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }

            HStack {
                Text("Pages keep their line-by-line text; the joined text is saved as the set's document text.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(set.document == nil ? String(localized: "Join Lines") : String(localized: "Replace Document Text")) {
                    set.setJoinedDocument(plan.result)
                    onJoined()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func pageLabel(_ hyphen: LineJoining.HyphenJoin) -> String {
        hyphen.fromPage == hyphen.toPage
            ? String(localized: "page \(hyphen.fromPage)")
            : String(localized: "pages \(hyphen.fromPage)–\(hyphen.toPage)")
    }

    private func binding(for id: Int) -> Binding<Bool> {
        Binding(
            get: { plan?.hyphens.first { $0.id == id }?.removeHyphen ?? true },
            set: { value in
                guard let i = plan?.hyphens.firstIndex(where: { $0.id == id }) else { return }
                plan?.hyphens[i].removeHyphen = value
            }
        )
    }
}
