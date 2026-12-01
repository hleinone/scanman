import Foundation
import CoreGraphics

/// The document's own details, set in Viimeistely (Tiedot) and kept with the set: written
/// into the exports' metadata, never into their visible text. Pure, unit tested.
struct DocumentMetadata: Codable, Equatable {
    /// Otsikko; empty means the set's name.
    var title = ""
    var author = ""
    /// As exact as it's known, in its stored form (`DocumentDate`): "1987-03-14", "2022-07",
    /// "2001", or empty.
    var date = ""
    /// Kieli, such as "fi"; empty means the set's text language.
    var language = ""
    var description = ""
    /// Avainsanat, separated by commas.
    var keywords = ""
    /// Lähde: where the paper original is from (found where, which archive).
    var source = ""

    /// The keywords one by one.
    var keywordList: [String] {
        keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// With the defaults filled in: the set's name as the title, its text language (as a
    /// language code such as "fi") as the language; everything trimmed.
    func resolved(setName: String, textLanguage: String) -> DocumentMetadata {
        var m = self
        for path in [\DocumentMetadata.title, \.author, \.date, \.language, \.description, \.keywords, \.source] {
            m[keyPath: path] = m[keyPath: path].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if m.title.isEmpty { m.title = setName }
        if m.language.isEmpty { m.language = Self.languageCode(textLanguage) }
        return m
    }

    /// The date as picked (`DocumentDate`).
    var documentDate: DocumentDate { DocumentDate(stored: date) }

    /// The languages the details' menu offers (and language detection may suggest), as codes
    /// (BCP 47).
    static let menuLanguages = ["fi", "sv", "en", "de", "ru", "fr", "et", "no", "da", "la"]

    /// "fi-FI" → "fi".
    static func languageCode(_ textLanguage: String) -> String {
        String(textLanguage.prefix { $0 != "-" && $0 != "_" })
    }

    // MARK: Markdown

    /// YAML front matter for the Markdown file: only the fields that have a value, every
    /// value a double-quoted string, keywords as a list. Empty when there's nothing.
    var yamlFrontMatter: String {
        var lines: [String] = []
        func field(_ key: String, _ value: String) {
            if !value.isEmpty { lines.append("\(key): \(Self.yamlQuoted(value))") }
        }
        field("title", title)
        field("author", author)
        field("date", documentDate.stored)
        field("lang", language)
        field("description", description)
        let keywords = keywordList
        if !keywords.isEmpty {
            lines.append("keywords:")
            lines += keywords.map { "  - \(Self.yamlQuoted($0))" }
        }
        field("source", source)
        return lines.isEmpty ? "" : (["---"] + lines + ["---"]).joined(separator: "\n") + "\n\n"
    }

    /// A YAML double-quoted scalar: backslashes, quotes, line breaks, tabs and other control
    /// characters escaped.
    static func yamlQuoted(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    out += String(format: "\\x%02X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    // MARK: PDF

    /// The PDF's document information: Title, Author, Subject (the description, then the
    /// date and the source, as PDF has no fields of their own for them), Keywords, Creator.
    var pdfInfo: [CFString: Any] {
        var info: [CFString: Any] = [kCGPDFContextTitle: title, kCGPDFContextCreator: "Scanman"]
        if !author.isEmpty { info[kCGPDFContextAuthor] = author }
        let subject = [description,
                       documentDate == .none ? "" : String(localized: "Date: \(documentDate.displayed)"),
                       source.isEmpty ? "" : String(localized: "Source: \(source)")]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        if !subject.isEmpty { info[kCGPDFContextSubject] = subject }
        if !keywordList.isEmpty { info[kCGPDFContextKeywords] = keywordList }
        return info
    }

    // MARK: Web page

    /// The web page's <head> tags for the details (the title element comes separately).
    var htmlMetaTags: [String] {
        var tags: [String] = []
        func meta(_ name: String, _ value: String) {
            if !value.isEmpty { tags.append("<meta name=\"\(name)\" content=\"\(RichExport.escape(value))\">") }
        }
        meta("author", author)
        meta("description", description)
        meta("keywords", keywordList.joined(separator: ", "))
        meta("date", documentDate.stored)
        meta("dcterms.source", source)
        return tags
    }
}
