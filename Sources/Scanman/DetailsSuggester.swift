import Foundation

/// Ehdota kuvaus ja avainsanat: asks Claude for a short description and keywords of the
/// document text, in the document's language. The document text is sent as plain text (no
/// image tags or page marks), shortened if it's very long. Never logs the key or the text.
enum DetailsSuggester {
    /// What Claude suggests.
    struct Suggestion: Equatable {
        var description: String
        var keywords: [String]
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
        document (scanned and recognized, so it may contain small recognition errors). \
        Write, in the language you are told: a neutral, factual description of 1 to 3 \
        sentences saying what the document is and what it is about, and 3 to 8 keywords \
        (subjects, places, people, organisations, time periods) as short base forms. Don't \
        invent anything that isn't in the text, don't evaluate it, and don't mention that \
        it was scanned or recognized.
        """

    static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "description": ["type": "string", "description": "1 to 3 sentences describing the document."],
            "keywords": ["type": "array", "items": ["type": "string"], "description": "3 to 8 keywords."],
        ],
        "required": ["description", "keywords"],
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
        var request = ClaudeTranscriber.baseRequest(apiKey: apiKey, timeout: 120)
        let body: [String: Any] = [
            "model": ClaudeTranscriber.model,
            "max_tokens": 2000,
            "fallbacks": "default",
            "output_config": ["format": ["type": "json_schema", "schema": responseSchema]],
            "system": systemPrompt,
            "messages": [["role": "user", "content": userText(sourceText(markdown), language: language)]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func suggest(documentText: String, language: String, apiKey: String,
                        transport: Transport = { try await URLSession.shared.data(for: $0) }) async throws -> Suggestion {
        let request = try makeRequest(documentText: documentText, language: language, apiKey: apiKey)
        let (data, response) = try await transport(request)
        return try parse(data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: Response

    /// The suggestion from the API's reply, or the same errors as a transcription.
    static func parse(_ data: Data, statusCode: Int) throws -> Suggestion {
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
        return Suggestion(description: description.trimmingCharacters(in: .whitespacesAndNewlines), keywords: keywords)
    }
}

extension DocumentMetadata {
    /// A suggestion taken in: it fills the description and the keywords where they're empty;
    /// what would replace something the user wrote is returned, to show for accepting.
    func filling(with suggestion: DetailsSuggester.Suggestion) -> (DocumentMetadata, leftover: DetailsSuggester.Suggestion?) {
        var m = self
        var leftover = DetailsSuggester.Suggestion(description: "", keywords: [])
        if m.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            m.description = suggestion.description
        } else if m.description != suggestion.description {
            leftover.description = suggestion.description
        }
        if m.keywordList.isEmpty {
            m.keywords = suggestion.keywords.joined(separator: ", ")
        } else if m.keywordList != suggestion.keywords {
            leftover.keywords = suggestion.keywords
        }
        let nothingLeft = leftover.description.isEmpty && leftover.keywords.isEmpty
        return (m, nothingLeft ? nil : leftover)
    }

    /// The shown suggestion accepted: it replaces what's there.
    func accepting(_ suggestion: DetailsSuggester.Suggestion) -> DocumentMetadata {
        var m = self
        if !suggestion.description.isEmpty { m.description = suggestion.description }
        if !suggestion.keywords.isEmpty { m.keywords = suggestion.keywords.joined(separator: ", ") }
        return m
    }
}
