import SwiftUI

/// Yhdistä asiakirjaksi, below the last page: the next step after the pages. Prominent once
/// every page is checked; always usable.
struct CombineStepButton: View {
    let ready: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if ready {
                    Button(action: action) { label }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button(action: action) { label }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .help("Join the pages' lines into paragraphs over the whole set, as the document text. After that the text is edited in the document, and the pages' own texts become read-only.")
            Text(ready ? String(localized: "All pages are checked: next, combine them into a document.")
                       : String(localized: "Next step, once the pages are checked."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var label: some View {
        Label("Combine into Document", systemImage: "doc.on.doc")
            .frame(maxWidth: .infinity)
    }
}

/// Skannaa › Tarkista › Yhdistä › Viimeistele › Vie in the set's header, the current step
/// highlighted. Clicking a step goes there; Vie opens the export menu, once combined.
struct WorkflowSteps<ExportItems: View>: View {
    let current: WorkflowStep
    let pageCount: Int
    let combined: Bool
    let onSelect: (WorkflowStep) -> Void
    @ViewBuilder let exportItems: () -> ExportItems

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(WorkflowStep.allCases.enumerated()), id: \.element) { index, step in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                let available = WorkflowStep.isAvailable(step, pageCount: pageCount, combined: combined)
                if step == .export && !available {
                    // Greyed until combined (a disabled menu would still look usable).
                    stepLabel(step, available: false)
                        .help(String(localized: "Combine into a document first"))
                } else if step == .export {
                    Menu { exportItems() } label: { stepLabel(step, available: available) }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .disabled(!available)
                } else {
                    Button { onSelect(step) } label: { stepLabel(step, available: available) }
                        .buttonStyle(.plain)
                        .disabled(!available)
                }
            }
        }
        .padding(.horizontal, 4)
        .help("Where the set is: scan the pages, check them, combine them into a document, finish the document, and export it.")
    }

    private func stepLabel(_ step: WorkflowStep, available: Bool) -> some View {
        let isCurrent = step == current
        return Text(step.title)
            .font(.caption.weight(isCurrent ? .semibold : .regular))
            .foregroundStyle(isCurrent ? AnyShapeStyle(Color.white) : available ? AnyShapeStyle(.secondary) : AnyShapeStyle(.quaternary))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(isCurrent ? Color.accentColor : Color.clear, in: Capsule())
            .contentShape(Capsule())
    }
}

/// In the page view, once every page is checked and the set isn't combined: a quiet note with
/// the next step.
struct AllCheckedBanner: View {
    let onCombine: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
            Text("All pages are checked.").font(.callout)
            Spacer()
            Button("Combine into Document", action: onCombine)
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
