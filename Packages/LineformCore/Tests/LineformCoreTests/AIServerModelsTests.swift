import XCTest
@testable import LineformCore
import LineformCoreTestSupport

@MainActor
final class AIServerModelsTests: XCTestCase {
    private let chat = URL(string: "http://127.0.0.1:8765/v1/chat/completions")!

    func testListAsksTheServersModelsPathWithTheKey() async {
        let transport = FakeAITransport(body: #"{"data":[{"id":"qwen3:8b"},{"id":"llama3.2"},{"id":"qwen3:8b"}]}"#)
        let connection = AIConnection(provider: .other, endpoint: chat, model: "default", apiKey: "k")
        let names = await AIServerModels.list(for: connection, transport: transport)
        XCTAssertEqual(names, ["llama3.2", "qwen3:8b"])
        XCTAssertEqual(transport.requests.first?.url?.absoluteString, "http://127.0.0.1:8765/v1/models")
        XCTAssertEqual(transport.requests.first?.httpMethod, "GET")
        XCTAssertEqual(transport.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer k")
        XCTAssertNil(transport.requests.first?.httpBody, "no document text, no body")
    }

    func testOllamaShapeAndHostileNamesAndFailures() async {
        XCTAssertEqual(AIServerModels.parse(Data(#"{"models":[{"name":"mistral"},{"name":"bad\u0007name"},{"name":"  "}]}"#.utf8)), ["mistral"])
        XCTAssertEqual(AIServerModels.parse(Data("not json".utf8)), [])
        let refused = FakeAITransport(status: 404, body: "{}")
        let connection = AIConnection(provider: .other, endpoint: chat, model: "default", apiKey: nil)
        let names = await AIServerModels.list(for: connection, transport: refused)
        XCTAssertEqual(names, [])
    }

    func testTypedModelWinsElseFirstListed() {
        let proposed = AIConnection(provider: .other, endpoint: chat, model: "default", apiKey: nil)
        XCTAssertEqual(AIServerModels.connection(proposed, typedModel: "", listed: ["a", "b"]).model, "a")
        XCTAssertEqual(AIServerModels.connection(proposed, typedModel: "mine", listed: ["a"]).model, "default",
                       "a typed model is already in the proposed connection")
        XCTAssertEqual(AIServerModels.connection(proposed, typedModel: "", listed: []).model, "default")
    }

    func testStoreKeepsTheListAndOnlyPicksFromIt() {
        let suite = "AIServerModelsTests.store"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = AIConnectionStore(defaults: defaults, keychain: InMemoryAIKeychain())
        XCTAssertNil(store.connectOther(address: "http://127.0.0.1:8765/v1", key: nil, model: nil, listedModels: ["a", "b"]))
        XCTAssertEqual(store.otherModel, "a")
        store.setOtherModel("b")
        XCTAssertEqual(store.resolvedConnection()?.model, "b")
        store.setOtherModel("not listed")
        XCTAssertEqual(store.otherModel, "b")
        XCTAssertEqual(AIConnectionStore(defaults: defaults, keychain: InMemoryAIKeychain()).otherModels, ["a", "b"])
        store.disconnect()
        XCTAssertEqual(store.otherModels, [])
    }
}
