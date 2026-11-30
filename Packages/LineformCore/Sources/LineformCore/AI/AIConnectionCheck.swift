import Foundation

/// Connect's check (owner, 2026-11-28: "Connected must mean it really works"): on the writer's
/// Connect tap only, ONE tiny request with the key they typed, before anything is stored. A key
/// that answers is saved; any other answer is said plainly and nothing is saved. Nothing of the
/// document is sent: the request is a fixed one-word prompt.
public enum AIConnectionCheck {
    /// What Connect says when the check fails.
    public enum Failure: Error, Equatable {
        case form(AIConnectError)
        case request(AIClientError)

        public var message: String {
            switch self {
            case .form(let error): return error.message
            case .request(.unauthorized):
                return String(localized: "The key wasn't accepted. A read-only or restricted key can't send requests: use a key that can.", bundle: .module)
            case .request(.modelNotFound):
                return String(localized: "The key works, but the model isn't available to it. Pick another model.", bundle: .module)
            case .request(let error): return error.message
            }
        }
    }

    static let prompt = AIPrompt(system: "Reply with the single word OK.", user: "OK")

    /// Sends the check; nil when the AI answered.
    public static func verify(_ connection: AIConnection, transport: AIHTTPTransport = URLSessionAITransport()) async -> AIClientError? {
        do {
            _ = try await AIClientFactory.client(for: connection, transport: transport).complete(prompt)
            return nil
        } catch let error as AIClientError {
            // A reply too short or odd to use still proves the key reached the model.
            return error == .unusableResponse ? nil : error
        } catch {
            return .unusableResponse
        }
    }
}

extension AIConnectionStore {
    /// The connection a Connect tap WOULD make, without storing anything or reading the Keychain.
    public func proposedConnection(_ provider: AIProvider, key: String, address: String, model: String) -> Result<AIConnection, AIConnectError> {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if provider == .other {
            switch AIEndpointValidation.chatCompletionsURL(from: address) {
            case .failure(let error): return .failure(error)
            case .success(let endpoint):
                let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
                return .success(AIConnection(provider: .other, endpoint: endpoint,
                                             model: trimmedModel.isEmpty ? "default" : trimmedModel,
                                             apiKey: trimmedKey.isEmpty ? nil : trimmedKey))
            }
        }
        guard !trimmedKey.isEmpty else { return .failure(.missingKey) }
        guard let endpoint = provider.endpoint, let chosen = self.model(for: provider) else { return .failure(.invalidAddress) }
        return .success(AIConnection(provider: provider, endpoint: endpoint, model: chosen.id, apiKey: trimmedKey))
    }
}
