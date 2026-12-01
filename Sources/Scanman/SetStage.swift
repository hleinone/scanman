import Foundation

/// The two stages of working on a set: Sivut (scan, check and read the pages, improve them with
/// AI) and Viimeistely (the combined document text: structure, spelling, export). Pure, unit
/// tested.
enum SetStage: String {
    case pages, finishing

    /// The stage a set opens in: the last one used, if it can be; else Viimeistely once
    /// combined, Sivut before.
    static func initial(saved: SetStage?, combined: Bool) -> SetStage {
        if let saved, saved == .pages || combined { return saved }
        return combined ? .finishing : .pages
    }

    /// Switching to `target`: Viimeistely for a set not combined yet combines it first (after
    /// asking).
    static func needsCombining(toEnter target: SetStage, combined: Bool) -> Bool {
        target == .finishing && !combined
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
    /// The stage last used for this set, remembered on this Mac by the set's folder (moved
    /// along when the set is renamed).
    var savedStage: SetStage? {
        get { UserDefaults.standard.string(forKey: Self.stageKey(folder)).flatMap(SetStage.init(rawValue:)) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.rawValue, forKey: Self.stageKey(folder))
            } else {
                UserDefaults.standard.removeObject(forKey: Self.stageKey(folder))
            }
        }
    }

    nonisolated static func stageKey(_ folder: URL) -> String { "setStage:" + folder.path }

    /// Every page is checked: the set is ready to be combined into a document.
    var allPagesChecked: Bool {
        !pages.isEmpty && pages.allSatisfy { $0.isChecked(reading: reading.contains($0.id), imageMissing: isImageMissing($0.id)) }
    }
}
