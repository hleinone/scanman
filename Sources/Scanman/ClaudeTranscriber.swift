import Foundation

/// Optional second pass for hard pages (mostly handwriting): sends the page image and the
/// Vision OCR draft to Anthropic's Claude API and returns Claude's transcription.
/// Only called when the user presses Improve with AI.
enum ClaudeTranscriber {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let model = "claude-opus-5-5"
    static let maxImageSide = 2000
    static let jpegQuality = 0.85

    static let systemPrompt = """
        You transcribe scanned documents, often handwritten, mostly in Finnish. \
        Reproduce the text exactly as written: keep the original language, spelling, line breaks \
        and Finnish letters (ä, ö, å). Do not translate, summarize, correct or add anything. \
        Mark a word you cannot read as [?].

        Write the transcription as Markdown, marking only structure that is really on the page: \
        a # heading only for a real heading or title, ## for a subheading, "- " or "1. " for list items, \
        **bold** only where the writing is clearly bold, *italic* only where it is clearly slanted \
        or set in italics, and <u>text</u> only where it is clearly underlined. \
        Keep each line of the page as its own line; don't join lines and don't escape characters. \
        Write a table on the page as a Markdown pipe table, one row per line, a blank cell where \
        the page has none; give it a header row only if the table has one, else an empty one.

        Each picture, photo, drawing, map, diagram or stamp gets a line of its own where it is \
        on the page: ![short description in the document's language](figure:N), numbered 1, 2, … \
        in reading order. Give each one's bounding box in figures, as fractions of the image's \
        width and height measured from its top-left corner. Doodles and decorations are not \
        figures. With no figures, figures is empty. Don't transcribe text that is part of a \
        picture (a sign in a photo, the printed or handwritten text of a photographed document \
        or form, a stamp's text); a real caption under or next to a picture is text, so keep it.
        """

    /// The reply's shape (structured output): the Markdown text and the figures' boxes.
    static let responseSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "transcription": ["type": "string"],
            "figures": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "number": ["type": "integer"],
                        "description": ["type": "string"],
                        "x": ["type": "number"],
                        "y": ["type": "number"],
                        "width": ["type": "number"],
                        "height": ["type": "number"],
                    ],
                    "required": ["number", "description", "x", "y", "width", "height"],
                    "additionalProperties": false,
                ],
            ],
        ],
        "required": ["transcription", "figures"],
        "additionalProperties": false,
    ]

    /// A transcription: Markdown text with `![…](figure:N)` placeholders, and the figures.
    struct Transcription: Equatable {
        var text: String
        var figures: [Figure] = []

        struct Figure: Equatable {
            /// N in the text's `figure:N`.
            var number: Int
            var description: String
            /// Normalized (0...1), origin top-left.
            var rect: CGRect
        }
    }

    enum TranscriptionError: LocalizedError, Equatable {
        case imageUnreadable
        case invalidKey(String?)
        case rateLimited(String?)
        case busy(String?)
        case api(status: Int, message: String?)
        case refused
        case tooLong
        case badResponse

        var errorDescription: String? {
            switch self {
            case .imageUnreadable:
                return String(localized: "The page image couldn't be prepared for sending.")
            case .invalidKey(let m):
                return Self.join(String(localized: "The API key was rejected. Check it in Scanman > Settings."), m)
            case .rateLimited(let m):
                return Self.join(String(localized: "Claude rate limited the request, try again shortly."), m)
            case .busy(let m):
                return Self.join(String(localized: "Claude is busy, try again in a moment."), m)
            case .api(let status, let m):
                return Self.join(String(localized: "The Claude API returned an error (HTTP \(status))."), m)
            case .refused:
                return String(localized: "Claude declined to read this page.")
            case .tooLong:
                return String(localized: "The page is too long to transcribe in one go.")
            case .badResponse:
                return String(localized: "Claude's reply couldn't be read.")
            }
        }

        private static func join(_ text: String, _ detail: String?) -> String {
            guard let detail, !detail.isEmpty else { return text }
            return "\(text)\n\n\(detail)"
        }
    }

    // MARK: Request

    static func transcribe(imageURL: URL, draft: String, language: String, apiKey: String) async throws -> Transcription {
        guard let jpeg = ImageFiles.downscaledJPEG(imageURL, maxSide: maxImageSide, quality: jpegQuality) else {
            throw TranscriptionError.imageUnreadable
        }
        let request = try makeRequest(imageJPEG: jpeg, draft: draft, language: language, apiKey: apiKey)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return try parseTranscription(data, statusCode: status)
    }

    /// Checks that a key is accepted with the smallest possible request (a few tokens,
    /// a tiny cost). Only called when the user presses Test Key.
    static func testKey(_ apiKey: String) async throws {
        let request = try makeTestRequest(apiKey: apiKey)
        let (data, response) = try await URLSession.shared.data(for: request)
        try throwIfHTTPError(data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func makeTestRequest(apiKey: String) throws -> URLRequest {
        var request = baseRequest(apiKey: apiKey, timeout: 60)
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16,
            "messages": [["role": "user", "content": "ping"]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func baseRequest(apiKey: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        return request
    }

    static func makeRequest(imageJPEG: Data, draft: String, language: String, apiKey: String) throws -> URLRequest {
        var request = baseRequest(apiKey: apiKey, timeout: 180)

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            // On a safety-classifier decline, the API retries on the recommended fallback model.
            "fallbacks": "default",
            "output_config": [
                "effort": "high",
                "format": ["type": "json_schema", "schema": responseSchema],
            ],
            "system": systemPrompt,
            "messages": [[
                "role": "user",
                "content": [
                    [
                        "type": "image",
                        "source": [
                            "type": "base64",
                            "media_type": "image/jpeg",
                            "data": imageJPEG.base64EncodedString(),
                        ],
                    ],
                    ["type": "text", "text": userText(draft: draft, language: language)],
                ],
            ]],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func userText(draft: String, language: String) -> String {
        """
        Language: \(languageName(language)). A first OCR attempt, which may contain errors, is below. \
        Use it only as a hint; the image is the source of truth.
        <ocr_draft>
        \(draft)
        </ocr_draft>
        """
    }

    /// English name for a Vision language code ("fi-FI" → "Finnish", "zh-Hant" → "Chinese
    /// (Traditional)"); "" means detect.
    static func languageName(_ code: String) -> String {
        guard !code.isEmpty else { return "detect it" }
        return LanguageNames.name(for: code, locale: Locale(identifier: "en_US"))
    }

    // MARK: Response

    /// The transcription's text only (see `parseTranscription`).
    static func parseResponse(_ data: Data, statusCode: Int) throws -> String {
        try parseTranscription(data, statusCode: statusCode).text
    }

    /// Turns the HTTP status and body into the transcription, or a TranscriptionError.
    /// The reply is the structured JSON; a plain-text reply (tagged or not) is read as text
    /// without figures. Pure, so it can be unit tested without the network.
    static func parseTranscription(_ data: Data, statusCode: Int) throws -> Transcription {
        try throwIfHTTPError(data, statusCode: statusCode)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw TranscriptionError.badResponse
        }

        // Check why the model stopped before reading any content.
        switch json["stop_reason"] as? String {
        case "refusal": throw TranscriptionError.refused
        case "max_tokens": throw TranscriptionError.tooLong
        default: break
        }

        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        if let structured = structuredTranscription(text) { return structured }
        return Transcription(text: extractTranscription(text))
    }

    /// The structured reply, if `text` is one. Boxes are clamped to the page; empty ones dropped.
    static func structuredTranscription(_ text: String) -> Transcription? {
        guard let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let transcription = json["transcription"] as? String
        else { return nil }
        let figures = (json["figures"] as? [[String: Any]] ?? []).compactMap { item -> Transcription.Figure? in
            func number(_ key: String) -> Double? { (item[key] as? NSNumber)?.doubleValue }
            guard let n = (item["number"] as? NSNumber)?.intValue,
                  let x = number("x"), let y = number("y"), let w = number("width"), let h = number("height")
            else { return nil }
            let rect = CGRect(x: x, y: y, width: w, height: h)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !rect.isNull, rect.width > 0.005, rect.height > 0.005 else { return nil }
            return Transcription.Figure(number: n, description: item["description"] as? String ?? "", rect: rect)
        }
        return Transcription(text: transcription.trimmingCharacters(in: .whitespacesAndNewlines), figures: figures)
    }

    /// Throws a TranscriptionError for a non-2xx status, carrying the API's error message.
    static func throwIfHTTPError(_ data: Data, statusCode: Int) throws {
        guard !(200..<300).contains(statusCode) else { return }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let message = (json?["error"] as? [String: Any])?["message"] as? String
        switch statusCode {
        case 401: throw TranscriptionError.invalidKey(message)
        case 429: throw TranscriptionError.rateLimited(message)
        case 500...599: throw TranscriptionError.busy(message)
        default: throw TranscriptionError.api(status: statusCode, message: message)
        }
    }

    /// The text between <transcription> tags, or the whole text if there are none. Trimmed.
    static func extractTranscription(_ text: String) -> String {
        var inner = Substring(text)
        if let open = text.range(of: "<transcription>") {
            inner = text[open.upperBound...]
            if let close = inner.range(of: "</transcription>") {
                inner = inner[..<close.lowerBound]
            }
        }
        return inner.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
