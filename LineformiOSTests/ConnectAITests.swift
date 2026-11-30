import LineformCore
import SwiftUI
import UIKit
import XCTest
@testable import LineformCore
@testable import LineformiOS

/// Connect Your AI on iPhone (Menu ▸ Settings ▸ Connect Your AI…): the consent button names what
/// is sent and to whom, one provider at a time, Disconnect, Other's address and model, and no
/// string that names a Mac. The Keychain is always the in-memory double.
@MainActor
final class ConnectAITests: XCTestCase {
    private var suites: [String] = []
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        super.tearDown()
    }

    /// The button says just "Connect"; what is sent, to whom and the privacy note are the small
    /// text under it (the owner's review, 2026-11-24).
    func testConnectButtonSaysConnectAndTheNoteNamesTheRecipient() async throws {
        try skipUnlessEnglishInterface()
        let (form, _, _) = makeForm()
        XCTAssertEqual(form.connectTitle, "Connect")
        form.select(.claude)
        XCTAssertTrue(form.consentNote.hasPrefix("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to Anthropic. "))
        form.select(.chatGPT)
        XCTAssertTrue(form.consentNote.hasPrefix("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to OpenAI. "))
        form.select(.google)
        XCTAssertTrue(form.consentNote.hasPrefix("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to Google. "))
        form.select(.other)
        XCTAssertTrue(form.consentNote.hasPrefix("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to that address. "))
        form.address = "https://ai.example.com/v1"
        XCTAssertTrue(form.consentNote.hasPrefix("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to ai.example.com. "))
        XCTAssertTrue(form.consentNote.hasSuffix(ConnectAIPresentation.privacyNote))
        // What shows under Connect is short: who gets what, then one line; the full note is the
        // button's VoiceOver hint.
        XCTAssertTrue(form.shortConsentNote.hasPrefix("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to ai.example.com. "))
        XCTAssertTrue(form.shortConsentNote.hasSuffix(String(localized: "Lineform’s developer never sees it.")))
        XCTAssertLessThan(form.shortConsentNote.count, form.consentNote.count)

        // On screen: the "Connect" button, and the note under it.
        form.select(.claude)
        let window = try host(ConnectAISection(store: form.store))
        try await spin { Self.element("Connect", in: window) != nil }
        let button = try XCTUnwrap(Self.element("Connect", in: window))
        XCTAssertTrue(button.accessibilityTraits.contains(.button))
        XCTAssertNotNil(Self.element("Lineform will send the passage you select, or the whole document when you choose Ask AI for it, to Anthropic.", in: window, containing: true))
    }

    /// The Model row lists each provider's models by name, cheapest first, and starts on the
    /// cheapest; picking one is what the next request sends.
    func testModelRowListsTheModelsCheapestFirst() throws {
        XCTAssertEqual(AIProvider.claude.models.map(\.displayName),
                       ["Claude Haiku 5.5", "Claude Sonnet 5.5", "Claude Opus 5.5"])
        XCTAssertEqual(AIProvider.chatGPT.models.map(\.displayName), ["GPT-6 Luna", "GPT-6.1 Terra", "GPT-6.2 Sol"])
        XCTAssertEqual(AIProvider.google.models.map(\.displayName),
                       ["Gemini 3.5 Flash-Lite", "Gemini 3.8 Flash", "Gemini 4 Hydrogen", "Gemini 4 Neon"])
        XCTAssertTrue(AIProvider.other.models.isEmpty)

        let (form, store, _) = makeForm()
        XCTAssertEqual(store.model(for: .claude)?.displayName, "Claude Haiku 5.5")
        form.select(.claude)
        form.key = "k"
        XCTAssertTrue(form.connect())
        store.setModel(try XCTUnwrap(AIProvider.claude.model(withID: "claude-opus-5-5")), for: .claude)
        XCTAssertEqual(store.resolvedConnection()?.model, "claude-opus-5-5")
    }

    func testConnectingDeletesOtherKeys() throws {
        let (form, store, keychain) = makeForm()
        keychain.writeKey("old-openai", for: .chatGPT)
        keychain.writeKey("old-google", for: .google)
        keychain.writeKey("old-local", for: .other)

        form.select(.claude)
        form.key = "  sk-ant-test  "
        XCTAssertTrue(form.connect())
        XCTAssertNil(form.error)
        XCTAssertEqual(store.connectedProvider, .claude)
        XCTAssertTrue(keychain.hasKey(for: .claude))
        XCTAssertFalse(keychain.hasKey(for: .chatGPT), "one provider at a time")
        XCTAssertFalse(keychain.hasKey(for: .google))
        XCTAssertFalse(keychain.hasKey(for: .other))
        XCTAssertEqual(keychain.readCount, 0, "connecting stores the key; it never reads one")
        XCTAssertEqual(form.key, "", "a typed key never lingers in the form")
        XCTAssertEqual(form.paneState, .connected)

        // Switching provider replaces the connection and its key.
        form.select(.google)
        form.key = "g-test"
        XCTAssertTrue(form.connect())
        XCTAssertEqual(store.connectedProvider, .google)
        XCTAssertFalse(keychain.hasKey(for: .claude))
        XCTAssertTrue(keychain.hasKey(for: .google))

        // An empty key is refused and stores nothing.
        form.select(.chatGPT)
        XCTAssertFalse(form.connect())
        XCTAssertEqual(form.error, .missingKey)
        XCTAssertEqual(store.connectedProvider, .google)
    }

    func testDisconnectRemovesKey() throws {
        let (form, store, keychain) = makeForm()
        form.select(.chatGPT)
        form.key = "sk-test"
        XCTAssertTrue(form.connect())
        XCTAssertTrue(keychain.hasKey(for: .chatGPT))

        form.disconnect()
        XCTAssertNil(store.connectedProvider)
        XCTAssertFalse(store.isConnected)
        for provider in AIProvider.allCases {
            XCTAssertFalse(keychain.hasKey(for: provider), "\(provider)")
        }
        XCTAssertEqual(form.paneState, .needsKey(reconnect: false))
        XCTAssertNil(store.resolvedConnection())
    }

    func testOtherRequiresAddressAndModel() throws {
        try skipUnlessEnglishInterface()
        let (form, store, keychain) = makeForm()
        form.select(.claude)
        XCTAssertFalse(form.showsAddressAndModelFields)
        XCTAssertTrue(form.showsModelPicker)

        form.select(.other)
        XCTAssertTrue(form.showsAddressAndModelFields, "Other has an address and a model")
        XCTAssertFalse(form.showsModelPicker, "Other's model is what the writer types")

        // No address: refused, nothing stored.
        XCTAssertFalse(form.connect())
        XCTAssertEqual(form.error, .invalidAddress)
        XCTAssertNil(store.connectedProvider)

        // Plain http to another machine: refused, in iPhone words.
        form.address = "http://192.168.1.5:1234/v1"
        XCTAssertFalse(form.connect())
        XCTAssertEqual(form.error, .insecureAddress)
        XCTAssertEqual(form.error?.message,
                       "Plain http:// is only allowed for a server on this iPhone. Use https:// for other addresses.")
        XCTAssertNil(store.connectedProvider)

        form.address = "https://ai.example.com/v1"
        form.model = "llama3.3"
        XCTAssertTrue(form.connect())
        XCTAssertEqual(store.connectedProvider, .other)
        XCTAssertEqual(store.otherEndpoint?.absoluteString, "https://ai.example.com/v1/chat/completions")
        let connection = try XCTUnwrap(store.resolvedConnection())
        XCTAssertEqual(connection.model, "llama3.3")
        XCTAssertFalse(keychain.hasKey(for: .other), "Other's key is optional")
    }

    func testNoMacWordingInConnectStrings() throws {
        try skipUnlessEnglishInterface()
        let mac = try NSRegularExpression(pattern: "\\bMac(s|’s|'s)?\\b")
        func check(_ text: String, _ context: String) {
            let range = NSRange(text.startIndex..., in: text)
            XCTAssertNil(mac.firstMatch(in: text, range: range), "\(context) names a Mac: \(text)")
            XCTAssertFalse(text.contains("Lineform ▸"), "\(context) points at the Mac's menu bar: \(text)")
        }
        let english = ConnectAIFormModel.allDisplayedStrings
        XCTAssertTrue(english.contains("Use a model you run yourself — Ollama, LM Studio, llama.cpp — or any OpenAI-compatible server."))
        XCTAssertTrue(english.contains("Connect your AI again in Menu ▸ Settings ▸ Connect Your AI…."))
        for text in english { check(text, "en") }

        // Every language, from the package catalog the strings live in.
        let catalog = try Self.packageCatalog()
        var checked = 0
        for text in english {
            guard let entry = catalog[text] as? [String: Any],
                  let localizations = entry["localizations"] as? [String: [String: Any]] else { continue }
            checked += 1
            for (language, localization) in localizations {
                if let value = (localization["stringUnit"] as? [String: Any])?["value"] as? String {
                    check(value, language)
                }
            }
        }
        XCTAssertGreaterThan(checked, 10, "the strings are the package's, with their translations")

        // The runtime values too, per language.
        for language in ["es", "fr", "de", "ja", "zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle.lineformCore.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
            let note = ConnectAIPresentation.billingNote(for: .other, bundle: bundle)
            XCTAssertNotEqual(note, ConnectAIPresentation.billingNote(for: .other), "\(language) is translated")
            check(note, language)
            check(AIActionController.reconnectMessage(bundle: bundle), language)
            check(AIConnectError.insecureAddress.message(bundle: bundle), language)
        }
    }

    /// The page's intro is one short sentence (owner review 4); what is sent, naming both cases
    /// (the passage you select, or the whole document when you choose Ask AI for it), is the
    /// consent note under Connect, which App Review 5.1.2(i) needs. Both in every language.
    func testIntroIsShortAndTheConsentNoteNamesBothCases() throws {
        try skipUnlessEnglishInterface()
        let note = ConnectAISection.note
        XCTAssertEqual(note, "Use your own AI account to rewrite and proofread. Nothing is sent until you choose an action.")
        for language in ["es", "fr", "de", "ja", "zh-Hans"] {
            let bundle = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
            let localized = bundle.localizedString(forKey: note, value: nil, table: nil)
            XCTAssertNotEqual(localized, note, "\(language) has the new note")
            XCTAssertFalse(localized.contains("Mac"), language)
        }
        for provider in AIProvider.allCases {
            let consent = ConnectAIPresentation.consentNote(for: provider, otherHost: nil)
            XCTAssertTrue(consent.contains("the passage you select, or the whole document when you choose Ask AI for it"), consent)
        }
    }

    /// The word menu's Connect Your AI page only connects (owner, 2026-11-28): the providers as
    /// rows and the consent button; once connected, no Ask AI row and no "get a key" link.
    func testConnectPageShowsProvidersAndNoAskAI() async throws {
        let (_, store, _) = makeForm()
        let window = try host(ConnectAISection(store: store, mode: .write, hasText: true))
        try await spin { Self.element(ConnectAIPresentation.connectTitle, in: window) != nil }
        for provider in AIProvider.allCases {
            XCTAssertNotNil(Self.element(provider.displayName, in: window), provider.displayName)
        }
        XCTAssertNil(Self.element(ConnectAIPresentation.createKeyTitle, in: window, containing: true), "no get-a-key link")
        XCTAssertNil(store.connect(.claude, key: "sk-ant-test"))
        try await spin { Self.element(ConnectAIPresentation.disconnectTitle, in: window, containing: true) != nil }
        XCTAssertNil(Self.element(ConnectAISection.askAITitle, in: window, containing: true), "connected: still no Ask AI")
    }

    /// Connect checks the key with one request before storing it: a refused key (read-only,
    /// restricted) is never saved and says why; an accepted one connects.
    func testConnectChecksTheKeyBeforeSavingIt() async throws {
        let (form, store, keychain) = makeForm()
        form.select(.chatGPT)
        form.key = "sk-readonly"
        var checked: [AIProvider] = []
        form.verify = { connection in checked.append(connection.provider); return .unauthorized }
        let refused = await form.connectChecked()
        XCTAssertFalse(refused)
        XCTAssertNil(store.connectedProvider, "a refused key is not connected")
        XCTAssertFalse(keychain.hasKey(for: .chatGPT), "a refused key is not saved")
        XCTAssertEqual(form.checkFailure, .request(.unauthorized))
        XCTAssertTrue(form.checkFailure?.message.contains("read-only") ?? false)

        form.verify = { _ in nil }
        let connected = await form.connectChecked()
        XCTAssertTrue(connected)
        XCTAssertEqual(store.connectedProvider, .chatGPT)
        XCTAssertNil(form.checkFailure)
        XCTAssertEqual(checked, [.chatGPT])
    }

    /// Other: the Connect tap asks the server which models it has, checks with the first when no
    /// model was typed, and keeps the list for the Model picker.
    func testOtherConnectUsesTheServersListedModels() async throws {
        let (form, store, _) = makeForm()
        form.select(.other)
        form.address = "http://127.0.0.1:8765/v1"
        var checkedModel: String?
        form.listModels = { _ in ["llama3.2", "qwen3:8b"] }
        form.verify = { connection in checkedModel = connection.description; return nil }
        let connected = await form.connectChecked()
        XCTAssertTrue(connected)
        XCTAssertTrue(checkedModel?.contains("model: llama3.2") ?? false)
        XCTAssertEqual(store.otherModel, "llama3.2")
        XCTAssertEqual(store.otherModels, ["llama3.2", "qwen3:8b"])
    }

    /// An empty key is refused before any request.
    func testConnectWithoutAKeySendsNothing() async throws {
        let (form, _, _) = makeForm()
        form.select(.claude)
        var sent = false
        form.verify = { _ in sent = true; return nil }
        let connected = await form.connectChecked()
        XCTAssertFalse(connected)
        XCTAssertFalse(sent)
        XCTAssertEqual(form.error, .missingKey)
    }

    // MARK: - Helpers

    private func makeForm() -> (ConnectAIFormModel, AIConnectionStore, InMemoryAIKeychain) {
        let suite = "ConnectAITests-\(UUID().uuidString)"
        suites.append(suite)
        let keychain = InMemoryAIKeychain()
        let store = AIConnectionStore(defaults: UserDefaults(suiteName: suite)!, keychain: keychain)
        return (ConnectAIFormModel(store: store), store, keychain)
    }

    static func packageCatalog() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Packages/LineformCore/Sources/LineformCore/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try XCTUnwrap(root["strings"] as? [String: Any])
    }

    private func host(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        return window
    }

    private func spin(timeout: TimeInterval = 3, until condition: () -> Bool,
                      file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("timed out", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
            window?.layoutIfNeeded()
        }
    }

    /// The accessibility element labelled exactly `label` (or containing it).
    static func element(_ label: String, in root: NSObject, containing: Bool = false, depth: Int = 0) -> NSObject? {
        guard depth < 60 else { return nil }
        if let own = root.accessibilityLabel, containing ? own.contains(label) : own == label, !(root is UIWindow) {
            return root
        }
        var children: [NSObject] = []
        if let view = root as? UIView { children += view.subviews }
        if let elements = root.accessibilityElements as? [NSObject] { children += elements }
        let count = root.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            for index in 0..<count {
                if let element = root.accessibilityElement(at: index) as? NSObject { children.append(element) }
            }
        }
        for child in children where child !== root {
            if let found = element(label, in: child, containing: containing, depth: depth + 1) { return found }
        }
        return nil
    }
}
