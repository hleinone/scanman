import Foundation

/// The library is a root folder (by default ~/Documents/Scanman). Every subfolder
/// in it is one document set. Main thread only, as its sets.
@MainActor
final class Library: ObservableObject {
    private static let rootKey = "libraryRoot"

    @Published private(set) var root: URL
    @Published private(set) var sets: [DocumentSet] = []
    @Published var lastError: String?

    static var defaultRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Scanman", isDirectory: true)
    }

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.rootKey) {
            root = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            root = Self.defaultRoot
        }
        reload()
    }

    func reload() {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let items = try FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
            )
            let folders = items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            var unreadable: [String] = []
            sets = folders.compactMap { folder in
                do { return try DocumentSet.open(folder: folder) } catch {
                    unreadable.append(folder.lastPathComponent)
                    return nil
                }
            }
            sortSets()
            if !unreadable.isEmpty {
                lastError = String(localized: "Couldn't open these sets: \(unreadable.joined(separator: ", ")). Their files are untouched.")
            }
        } catch {
            lastError = String(localized: "Couldn't open the library folder: \(error.localizedDescription)")
            sets = []
        }
    }

    func setRoot(_ url: URL) {
        root = url
        UserDefaults.standard.set(url.path, forKey: Self.rootKey)
        reload()
    }

    @discardableResult
    func createSet(named name: String, language: String) throws -> DocumentSet {
        var base = Self.folderName(for: name)
        if base.isEmpty { base = String(localized: "Untitled") }
        var folder = root.appendingPathComponent(base, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = root.appendingPathComponent("\(base) \(n)", isDirectory: true)
            n += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let set = try DocumentSet.open(folder: folder)
        try set.setTextLanguage(language)
        // Keep the typed name unless the folder had to get a number to be unique.
        let uniquified = folder.lastPathComponent != base
        try set.rename(to: (name.isEmpty || uniquified) ? folder.lastPathComponent : name)
        sets.append(set)
        sortSets()
        return set
    }

    /// Moves the set's folder to the Trash (recoverable from Finder).
    func trash(_ set: DocumentSet) throws {
        try FileManager.default.trashItem(at: set.folder, resultingItemURL: nil)
        sets.removeAll { $0 == set }
    }

    func sortSets() {
        sets.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A folder-safe version of a set name.
    nonisolated static func folderName(for name: String) -> String {
        name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    }
}
