import Foundation

/// What Scanman's requests to Anthropic's Claude API share: the endpoint and model, the
/// headers, the key test, and reading a reply's status, stop reason and text. Used by the
/// page reading (`ClaudeTranscriber`) and the details suggestion (`DetailsSuggester`). Pure
/// apart from `testKey`, so it can be unit tested without the network.
enum ClaudeAPI {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let model = "claude-opus-5-5"

    /// A POST to the Messages API with the key and the version headers.
    static func baseRequest(apiKey: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        return request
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

    /// English name for a Vision language code ("fi-FI" → "Finnish", "zh-Hant" → "Chinese
    /// (Traditional)"); "" means detect.
    static func languageName(_ code: String) -> String {
        guard !code.isEmpty else { return "detect it" }
        return LanguageNames.name(for: code, locale: Locale(identifier: "en_US"))
    }

    /// Throws a `ClaudeAPIError` for a non-2xx status, carrying the API's error message.
    static func throwIfHTTPError(_ data: Data, statusCode: Int) throws {
        guard !(200..<300).contains(statusCode) else { return }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let message = (json?["error"] as? [String: Any])?["message"] as? String
        switch statusCode {
        case 401: throw ClaudeAPIError.invalidKey(message)
        case 429: throw ClaudeAPIError.rateLimited(message)
        case 500...599: throw ClaudeAPIError.busy(message)
        default: throw ClaudeAPIError.api(status: statusCode, message: message)
        }
    }

    /// The reply's text blocks joined, after checking the HTTP status and why the model
    /// stopped (a refusal, or the reply cut off at `max_tokens`) for a request about `subject`.
    static func replyText(_ data: Data, statusCode: Int, about subject: ClaudeAPIError.Subject) throws -> String {
        try throwIfHTTPError(data, statusCode: statusCode)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeAPIError.badResponse
        }
        // Why the model stopped, before reading any content.
        switch json["stop_reason"] as? String {
        case "refusal": throw ClaudeAPIError.refused(subject)
        case "max_tokens": throw ClaudeAPIError.tooLong(subject)
        default: break
        }
        return (json["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
    }
}

/// Why a request to the Claude API failed, told to the user.
enum ClaudeAPIError: LocalizedError, Equatable {
    case imageUnreadable
    case invalidKey(String?)
    case rateLimited(String?)
    case busy(String?)
    case api(status: Int, message: String?)
    case refused(Subject)
    case tooLong(Subject)
    case badResponse

    /// What was asked about: a page read, or the document's details suggested.
    enum Subject: Equatable {
        case page, document
    }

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
        case .refused(.page):
            return String(localized: "Claude declined to read this page.")
        case .refused(.document):
            return String(localized: "Claude declined to describe this document.")
        case .tooLong(.page):
            return String(localized: "The page is too long to transcribe in one go.")
        case .tooLong(.document):
            return String(localized: "The document is too long for a suggestion.")
        case .badResponse:
            return String(localized: "Claude's reply couldn't be read.")
        }
    }

    private static func join(_ text: String, _ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return text }
        return "\(text)\n\n\(detail)"
    }
}
