import Foundation

/// The steps of making a set into a document, in order: shown in the set's header, the current
/// one highlighted. Pure, unit tested.
enum WorkflowStep: CaseIterable {
    case scan, check, combine, finish, export

    var title: String {
        switch self {
        case .scan: String(localized: "Scan")
        case .check: String(localized: "Check")
        case .combine: String(localized: "Combine")
        case .finish: String(localized: "Finish")
        case .export: String(localized: "Export")
        }
    }

    /// The step the set is at: no pages → Skannaa; pages not all checked → Tarkista; all
    /// checked but not combined → Yhdistä; combined → Viimeistele. Vie is never the current
    /// step: it's done when the user chooses to.
    static func current(pageCount: Int, allPagesChecked: Bool, combined: Bool) -> WorkflowStep {
        if combined { return .finish }
        if pageCount == 0 { return .scan }
        return allPagesChecked ? .combine : .check
    }

    /// Whether the step can be gone to now: Vie only once combined.
    static func isAvailable(_ step: WorkflowStep, pageCount: Int, combined: Bool) -> Bool {
        switch step {
        case .scan: true
        case .check, .combine: pageCount > 0
        case .finish, .export: combined
        }
    }
}

extension Page {
    /// Tarkistettu: read, its check fine (or its warnings dismissed), its image there.
    func isChecked(reading: Bool, imageMissing: Bool) -> Bool {
        guard !reading, !imageMissing, let check else { return false }
        return check.worst == .ok
    }
}

extension DocumentSet {
    /// What the page list selects when a set is opened: the document text once combined (its
    /// main view), else the first page.
    var initialSelection: UUID? { isCombined ? Self.documentRowID : pages.first?.id }

    /// Every page is checked: the set is ready to be combined into a document.
    var allPagesChecked: Bool {
        !pages.isEmpty && pages.allSatisfy { $0.isChecked(reading: reading.contains($0.id), imageMissing: isImageMissing($0.id)) }
    }

    /// The first page that isn't checked yet.
    var firstUncheckedPage: UUID? {
        pages.first { !$0.isChecked(reading: reading.contains($0.id), imageMissing: isImageMissing($0.id)) }?.id
    }

    var workflowStep: WorkflowStep {
        WorkflowStep.current(pageCount: pages.count, allPagesChecked: allPagesChecked, combined: isCombined)
    }
}

extension ExportFormat {
    /// Every export needs the set combined: the PDF of the scans too, as its text comes from
    /// the document text.
    func isAvailable(combined: Bool, hasPages: Bool) -> Bool {
        hasPages && combined
    }
}
