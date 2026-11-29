import AppKit

/// Thin wrapper over NSSpellChecker for checking single words.
final class NSSpellCheckerProxy {
    static let shared = NSSpellCheckerProxy()

    /// The spell checker's language for a text language code ("fi-FI" → "fi"), or nil when
    /// the spell checker doesn't have it (or the code is "", for detect).
    func language(forTextLanguage code: String) -> String? {
        let base = String(code.prefix { $0 != "-" && $0 != "_" })
        return !base.isEmpty && knows(base) ? base : nil
    }

    func knows(_ language: String) -> Bool {
        NSSpellChecker.shared.availableLanguages.contains { $0 == language || $0.hasPrefix(language + "_") }
    }

    func isWord(_ word: String, language: String) -> Bool {
        let range = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: language,
                                                        wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        return range.location == NSNotFound
    }
}

/// Finding words the spell checker doesn't know, outside some ranges (page marker lines).
/// Pure apart from `next`, so it can be tested with a stub.
enum UnknownWords {
    /// All unknown words in a text of `length` UTF-16 units. `next(location)` returns the next
    /// misspelled word at or after `location` (location NSNotFound when there's none).
    static func ranges(length: Int, excluding excluded: [NSRange], next: (Int) -> NSRange) -> [NSRange] {
        var found: [NSRange] = []
        var location = 0
        while location < length {
            let range = next(location)
            guard range.location != NSNotFound, range.length > 0, range.location >= location else { break }
            if !excluded.contains(where: { NSIntersectionRange($0, range).length > 0 }) {
                found.append(range)
            }
            location = NSMaxRange(range)
        }
        return found
    }

    /// The first of `ranges` starting at or after `location`, wrapping round to the first.
    static func next(after location: Int, in ranges: [NSRange]) -> NSRange? {
        ranges.first { $0.location >= location } ?? ranges.first
    }
}

/// The app's spell checker language while a set is shown: always the set's text language when
/// the spell checker has it, with automatic detection off (with it on, macOS accepts words of
/// any language it detects, whatever language is set). Every text editor in the app shares
/// this checker. The user's own setting comes back when no set is shown.
@MainActor
final class SetSpellLanguage {
    static let shared = SetSpellLanguage()

    private var owners: [(id: UUID, language: String?)] = []
    private var saved: (automatic: Bool, language: String)?

    /// `owner` shows a set with `textLanguage` (a Vision code; "" means detect).
    func use(_ textLanguage: String, owner: UUID) {
        let language = NSSpellCheckerProxy.shared.language(forTextLanguage: textLanguage)
        owners.removeAll { $0.id == owner }
        owners.append((owner, language))
        apply()
    }

    func release(owner: UUID) {
        owners.removeAll { $0.id == owner }
        apply()
    }

    private func apply() {
        let checker = NSSpellChecker.shared
        if let language = owners.last?.language {
            if saved == nil { saved = (checker.automaticallyIdentifiesLanguages, checker.language()) }
            checker.automaticallyIdentifiesLanguages = false
            checker.setLanguage(language)
        } else if let saved {
            // No set, or a set whose language has no dictionary: the user's own setting.
            checker.automaticallyIdentifiesLanguages = saved.automatic
            checker.setLanguage(saved.language)
            self.saved = nil
        }
    }
}
