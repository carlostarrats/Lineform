import Foundation

/// Other's model list (owner, 2026-11-28 evening: Claude shows "Model ⌃⌄", Other showed nothing).
/// On the writer's Connect tap only, beside the check, Lineform asks the server which models it
/// offers (`GET …/models`, the OpenAI-compatible list that Ollama, LM Studio, vLLM and others
/// answer). Nothing of the document is sent. A server that has no list answers nothing useful,
/// and the typed model (or the server's default) is used as before.
public enum AIServerModels {
    /// The most names kept: a picker longer than this is no help.
    static let maximumCount = 200
    static let maximumNameLength = 200

    /// `…/v1/chat/completions` → `…/v1/models`.
    static func modelsURL(forChatCompletions endpoint: URL) -> URL? {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        var path = components?.path ?? ""
        let suffix = "/chat/completions"
        guard path.hasSuffix(suffix) else { return nil }
        path.removeLast(suffix.count)
        components?.path = path + "/models"
        components?.query = nil
        return components?.url
    }

    /// The model IDs the server lists, sorted; empty when it lists none or the request fails.
    public static func list(for connection: AIConnection, transport: AIHTTPTransport = URLSessionAITransport()) async -> [String] {
        guard connection.provider == .other, let url = modelsURL(forChatCompletions: connection.endpoint),
              AIEndpointValidation.isPermitted(url) else { return [] }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let key = connection.apiKey { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        guard let (data, response) = try? await transport.send(request),
              (200..<300).contains(response.statusCode) else { return [] }
        return parse(data)
    }

    /// `{"data":[{"id":"…"}]}`, or Ollama's `{"models":[{"name":"…"}]}`. Names with control
    /// characters or past the length cap are dropped, never shown.
    static func parse(_ data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let entries = (object["data"] as? [[String: Any]]) ?? (object["models"] as? [[String: Any]]) ?? []
        var seen = Set<String>()
        let names = entries.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.count <= maximumNameLength
                && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } }
            .filter { seen.insert($0).inserted }
        return Array(names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(maximumCount))
    }

    /// The connection the check sends: the typed model, else the server's first listed one,
    /// else the server's default.
    public static func connection(_ proposed: AIConnection, typedModel: String, listed: [String]) -> AIConnection {
        guard proposed.provider == .other,
              typedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let first = listed.first else { return proposed }
        return AIConnection(provider: .other, endpoint: proposed.endpoint, model: first, apiKey: proposed.apiKey)
    }
}
