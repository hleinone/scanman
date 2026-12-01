import Foundation
import NaturalLanguage

/// Ehdota tekoälyllä: asks Claude for a short description and keywords of the document text,
/// in the document's language, and for its author and date only where the document states
/// them itself (with a quote as evidence, checked against the text). The language is
/// detected here, not asked. The source is never suggested: it isn't in the document. The
/// document text is sent as plain text (no image tags or page marks), shortened if it's very
/// long. Never logs the key or the text.
enum DetailsSuggester {
    /// What's suggested; nil (or empty) where there's nothing to suggest.
    struct Suggestion: Equatable {
        var description = ""
        var keywords: [String] = []
        var author: String?
        /// In its stored form (`DocumentDate`).
        var date: String?
        /// A language code from the details' menu.
        var language: String?

        var isEmpty: Bool {
            description.isEmpty && keywords.isEmpty && author == nil && date == nil && language == nil
        }
    }

    /// A suggestion and which of its author and date may fill an empty field by themselves:
    /// those whose evidence is near the start or the end of the document (a byline, a
    /// letterhead, a signature). Evidence elsewhere is only shown, to accept or dismiss.
    struct Result: Equatable {
        var suggestion: Suggestion
        var autoFill: Set<Field> = []

        enum Field { case author, date }
    }

    /// How the request is sent: the network, or a stand-in in tests.
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)

    /// At most this many characters of the text are sent (about 15,000 tokens): enough to
    /// describe a document from, at a small cost.
    static let maxCharacters = 60_000
    /// A longer text: its beginning (where titles and the introduction are) and its end.
    static let headCharacters = 45_000
    static let tailCharacters = 12_000

    static let systemPrompt = """
        You describe historical documents for an archive. You get the full text of one \
        document (scanned and recognized, so it may contain small recognition errors).

        Write, in the language you are told: a neutral, factual description of 1 to 3 \
        sentences saying what the document is and what it is about, and 3 to 8 keywords \
        (subjects, places, people, organisations, time periods) as short base forms. Don't \
        invent anything that isn't in the text, don't evaluate it, and don't mention that it \
        was scanned or recognized.

        Give the document's author and date only if the document itself states its own author \
        or its own writing or publication date: for example a byline, a signature, a \
        letterhead, a dateline such as "Hämeenlinna 14.3.1987", or a title page. Names and dates \
        that only appear as subjects in the text (people it discusses, events it describes) \
        don't count. When unsure, return null. For each, quote the line or phrase that states \
        it exactly as it is written in the text as the evidence, give the value exactly as \
        written within that quote, and say where it comes from as the basis; with no author \
        or date, give null for the value and the evidence and "none" as the basis.
        """

    private static let claimSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "value": ["anyOf": [["type": "string"], ["type": "null"]],
                      "description": "Exactly as written in the evidence, or null."],
            "evidence": ["anyOf": [["type": "string"], ["type": "null"]],
                         "description": "A verbatim quote from the text that states it, or null."],
            "basis": ["type": "string", "enum": Basis.allCases.map(\.rawValue)],
        ],
        "required": ["value", "evidence", "basis"],
        "additionalProperties": false,
    ]

    /// Where a stated author or date comes from.
    enum Basis: String, CaseIterable {
        case byline, signature, letterhead, dateline, titlePage = "title_page", none
    }

    static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "description": ["type": "string", "description": "1 to 3 sentences describing the document."],
            "keywords": ["type": "array", "items": ["type": "string"], "description": "3 to 8 keywords."],
            "author": claimSchema,
            "date": claimSchema,
        ],
        "required": ["description", "keywords", "author", "date"],
        "additionalProperties": false,
    ]

    // MARK: Text

    /// The document's Markdown as the plain text to send, shortened to `maxCharacters` when
    /// longer: its first `headCharacters` and last `tailCharacters`, each cut at a paragraph
    /// (or line, or word) boundary, with a note in between of how much was left out.
    static func sourceText(_ markdown: String) -> String {
        let text = PlainText.of(markdown: markdown)
        guard text.count > maxCharacters else { return text }
        let head = cut(String(text.prefix(headCharacters)), keepingStart: true)
        let tail = cut(String(text.suffix(tailCharacters)), keepingStart: false)
        let omitted = text.count - head.count - tail.count
        return head + "\n\n[… \(omitted) characters left out …]\n\n" + tail
    }

    /// `s` shortened to the last (or first) paragraph, line or word boundary in it.
    private static func cut(_ s: String, keepingStart: Bool) -> String {
        for separator in ["\n\n", "\n", " "] {
            let range = keepingStart ? s.range(of: separator, options: .backwards) : s.range(of: separator)
            if let range {
                return keepingStart ? String(s[..<range.lowerBound]) : String(s[range.upperBound...])
            }
        }
        return s
    }

    // MARK: Request

    static func userText(_ text: String, language: String) -> String {
        """
        Write the description and the keywords in \(ClaudeTranscriber.languageName(language)).
        <document>
        \(text)
        </document>
        """
    }

    static func makeRequest(documentText markdown: String, language: String, apiKey: String) throws -> URLRequest {
        try makeRequest(sentText: sourceText(markdown), language: language, apiKey: apiKey)
    }

    static func makeRequest(sentText: String, language: String, apiKey: String) throws -> URLRequest {
        var request = ClaudeTranscriber.baseRequest(apiKey: apiKey, timeout: 120)
        let body: [String: Any] = [
            "model": ClaudeTranscriber.model,
            "max_tokens": 2000,
            "fallbacks": "default",
            "output_config": ["format": ["type": "json_schema", "schema": responseSchema]],
            "system": systemPrompt,
            "messages": [["role": "user", "content": userText(sentText, language: language)]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Asks for the suggestion, checks the author's and date's evidence against the text
    /// sent, and adds the detected language when it differs from `setLanguage`.
    static func suggest(documentText: String, language: String, setLanguage: String, apiKey: String,
                        transport: Transport = { try await URLSession.shared.data(for: $0) }) async throws -> Result {
        let sent = sourceText(documentText)
        let request = try makeRequest(sentText: sent, language: language, apiKey: apiKey)
        let (data, response) = try await transport(request)
        let reply = try parse(data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
        var result = verify(reply, against: sent)
        if let detected = detectLanguage(sent), detected != DocumentMetadata.languageCode(setLanguage) {
            result.suggestion.language = detected
        }
        return result
    }

    // MARK: Response

    /// The model's reply, before its claims are checked.
    struct Reply: Equatable {
        var description: String
        var keywords: [String]
        var author: Claim?
        var date: Claim?
    }

    struct Claim: Equatable {
        var value: String
        var evidence: String
        var basis: Basis
    }

    /// The reply from the API, or the same errors as a transcription.
    static func parse(_ data: Data, statusCode: Int) throws -> Reply {
        try ClaudeTranscriber.throwIfHTTPError(data, statusCode: statusCode)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeTranscriber.TranscriptionError.badResponse
        }
        switch json["stop_reason"] as? String {
        case "refusal": throw ClaudeTranscriber.TranscriptionError.refused
        case "max_tokens": throw ClaudeTranscriber.TranscriptionError.tooLong
        default: break
        }
        let text = (json["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard let reply = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
              let description = object["description"] as? String
        else { throw ClaudeTranscriber.TranscriptionError.badResponse }
        let keywords = (object["keywords"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        func claim(_ key: String) -> Claim? {
            guard let c = object[key] as? [String: Any],
                  let value = (c["value"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
                  let evidence = (c["evidence"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !evidence.isEmpty,
                  let basis = (c["basis"] as? String).flatMap(Basis.init(rawValue:)), basis != .none
            else { return nil }
            return Claim(value: value, evidence: evidence, basis: basis)
        }
        return Reply(description: description.trimmingCharacters(in: .whitespacesAndNewlines), keywords: keywords,
                     author: claim("author"), date: claim("date"))
    }

    // MARK: Checking the author and date

    /// The suggestion with only the author and date that hold up: the evidence is in the
    /// text sent (whitespace aside), the value is in the evidence, and a date reads as a day,
    /// a month or a year. Ones whose evidence is near the start or the end of the text may
    /// fill an empty field; others are only shown.
    static func verify(_ reply: Reply, against sent: String) -> Result {
        var result = Result(suggestion: Suggestion(description: reply.description, keywords: reply.keywords))
        let text = normalized(sent)
        func check(_ claim: Claim?) -> (value: String, nearEdge: Bool)? {
            guard let claim else { return nil }
            let evidence = normalized(claim.evidence), value = normalized(claim.value)
            guard !evidence.isEmpty, evidence.contains(value),
                  let range = text.range(of: evidence) else { return nil }
            return (value, isNearEdge(range, of: text))
        }
        if let author = check(reply.author) {
            result.suggestion.author = author.value
            if author.nearEdge { result.autoFill.insert(.author) }
        }
        if let date = check(reply.date) {
            let parsed = DocumentDate(stored: date.value)
            if parsed.precision != .none {
                result.suggestion.date = parsed.stored
                if date.nearEdge { result.autoFill.insert(.date) }
            }
        }
        return result
    }

    /// Runs of whitespace as one space, ends trimmed.
    static func normalized(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Within the first or last 15 % of the text, or its first or last 1,500 characters,
    /// whichever is more: where a byline, a letterhead, a dateline or a signature is.
    static func isNearEdge(_ range: Range<String.Index>, of text: String) -> Bool {
        let edge = max(text.count * 15 / 100, 1500)
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        let end = text.distance(from: range.upperBound, to: text.endIndex)
        return start < edge || end < edge
    }

    // MARK: Language

    /// The codes the details' language menu has, from what the recognizer names them.
    private static let recognized: [NLLanguage: String] = [
        .finnish: "fi", .swedish: "sv", .english: "en", .german: "de", .russian: "ru", .french: "fr",
        NLLanguage(rawValue: "et"): "et", .norwegian: "no", .danish: "da", NLLanguage(rawValue: "la"): "la",
    ]

    /// The text's language, when it's clear (at least 90 % likely) and one of the menu's.
    static func detectLanguage(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(20_000)))
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first,
              probability >= 0.9 else { return nil }
        return recognized[language]
    }
}

extension DocumentMetadata {
    /// A suggestion taken in: it fills the description and keywords where they're empty, and
    /// the author, date and language where they're empty and it may (the author and date only
    /// when their evidence is near the document's start or end). What would replace something
    /// already there, or may not fill by itself, is returned to show for accepting. The title
    /// and the source are never touched.
    func filling(with result: DetailsSuggester.Result) -> (DocumentMetadata, leftover: DetailsSuggester.Suggestion?) {
        let s = result.suggestion
        var m = self
        var leftover = DetailsSuggester.Suggestion()
        func isEmpty(_ v: String) -> Bool { v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if isEmpty(m.description) { m.description = s.description }
        else if m.description != s.description { leftover.description = s.description }
        if m.keywordList.isEmpty { m.keywords = s.keywords.joined(separator: ", ") }
        else if m.keywordList != s.keywords { leftover.keywords = s.keywords }
        if let author = s.author {
            if isEmpty(m.author) && result.autoFill.contains(.author) { m.author = author }
            else if m.author != author { leftover.author = author }
        }
        if let date = s.date {
            if isEmpty(m.date) && result.autoFill.contains(.date) { m.date = date }
            else if m.date != date { leftover.date = date }
        }
        if let language = s.language {
            if isEmpty(m.language) { m.language = language }
            else if m.language != language { leftover.language = language }
        }
        return (m, leftover.isEmpty ? nil : leftover)
    }

    /// The shown suggestion accepted: it replaces what's there.
    func accepting(_ suggestion: DetailsSuggester.Suggestion) -> DocumentMetadata {
        var m = self
        if !suggestion.description.isEmpty { m.description = suggestion.description }
        if !suggestion.keywords.isEmpty { m.keywords = suggestion.keywords.joined(separator: ", ") }
        if let author = suggestion.author { m.author = author }
        if let date = suggestion.date { m.date = date }
        if let language = suggestion.language { m.language = language }
        return m
    }
}
