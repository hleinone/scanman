import SwiftUI

/// Preview of Join Lines: before and after side by side, and every removed hyphen with a
/// checkbox. If the text still has [?] gaps, it first offers to fill them.
struct ReflowSheet: View {
    let text: String
    let language: String
    let onApply: (String) -> Void
    let onFillGapsFirst: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var plan: Reflow.Plan?
    @State private var joinAnyway = false

    private var gaps: Int { Gaps.count(in: text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Join Lines").font(.headline)
            if gaps > 0 && !joinAnyway {
                gapWarning
            } else if let plan {
                preview(plan)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .padding(20)
        .frame(width: 780)
        .task {
            // The spell checker decides which hyphens are part of the word ("linja-auto").
            plan = Reflow.plan(text, prefersHyphen: Reflow.spellCheckerPreference(language: language))
        }
    }

    private var gapWarning: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(gaps == 1
                     ? String(localized: "1 gap isn't filled yet. After joining lines, gap filling is no longer available.")
                     : String(localized: "\(gaps) gaps aren't filled yet. After joining lines, gap filling is no longer available."))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Text("Gap filling shows each gap on the scan by following the lines as they are on the paper. Joined lines no longer follow the paper.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Join Anyway") { joinAnyway = true }
                Button("Fill Gaps First") {
                    dismiss()
                    onFillGapsFirst()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func preview(_ plan: Reflow.Plan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                column(title: String(localized: "Now"), text: text)
                column(title: String(localized: "After joining"), text: plan.result)
            }
            .frame(height: 300)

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
                                    Text(verbatim: "\(hyphen.hyphenated.replacingOccurrences(of: "-", with: "-|", options: [], range: hyphen.hyphenated.range(of: "-"))) → \(hyphen.joined)")
                                        .monospaced()
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
            }

            HStack {
                Text("You can undo this with Undo Join Lines.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Join Lines") {
                    onApply(plan.result)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(plan.result == text)
            }
        }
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

    private func column(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(verbatim: text.isEmpty ? " " : text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(6)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
        }
        .frame(maxWidth: .infinity)
    }
}
