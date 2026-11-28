import AppKit

/// Thin wrapper over NSSpellChecker for checking single words.
final class NSSpellCheckerProxy {
    static let shared = NSSpellCheckerProxy()

    func knows(_ language: String) -> Bool {
        NSSpellChecker.shared.availableLanguages.contains { $0 == language || $0.hasPrefix(language + "_") }
    }

    func isWord(_ word: String, language: String) -> Bool {
        let range = NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: language,
                                                        wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        return range.location == NSNotFound
    }
}
