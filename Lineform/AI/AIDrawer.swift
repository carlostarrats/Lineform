import AppKit
import LineformCore
import SwiftUI

/// What the window's right-side inspector shows (2026-11-24): the Reading Experience panel or the
/// AI drawer. They share ONE `.inspector` slot, one at a time, so the inspector rules hold as they
/// are (the tab bar stays inside `editorShell`, the toolbar band and its Sonoma workaround follow
/// `isShowingReadingInspector`, which now means "the inspector is open").
enum EditorInspectorContent: Equatable {
    case readingExperience
    case ai

    /// The inspector after the writer presses this content's toolbar button: it opens on it,
    /// switches to it, or — when it is already showing — closes.
    static func toggled(_ requested: EditorInspectorContent, isOpen: Bool,
                        showing: EditorInspectorContent) -> (isOpen: Bool, content: EditorInspectorContent) {
        if isOpen, showing == requested { return (false, showing) }
        return (true, requested)
    }
}

/// The window's AI conversations, one per open document (tab ID + document ID): a tab switch
/// keeps each document's conversation, and closing a tab — or replacing its document — drops
/// it. Memory only; nothing is ever written.
@MainActor
final class AIConversationStore: ObservableObject {
    struct Key: Hashable {
        let tab: UUID
        let document: UUID
    }

    private var conversations: [Key: AIConversation] = [:]

    func conversation(for key: Key) -> AIConversation {
        if let existing = conversations[key] { return existing }
        let made = AIConversation()
        conversations[key] = made
        return made
    }

    /// Drops every conversation whose document is no longer open in this window.
    func keepOnly(_ live: Set<Key>) {
        for key in conversations.keys where !live.contains(key) {
            conversations[key]?.detach()
            conversations[key]?.reset()
            conversations[key] = nil
        }
    }

    var count: Int { conversations.count }
}

/// The AI drawer: the conversation, in the Reading Experience inspector's column (ideal 320 pt).
struct AIDrawerView: View {
    @ObservedObject var conversation: AIConversation
    let theme: Theme
    let pageBackground: Color
    /// The shown document's marks and editor, for the change navigator (nil: none shown).
    var changeMarks: DocumentChangeMarks? = nil
    weak var editor: LineformTextView?
    let onClose: () -> Void
    @State private var aiChangeIndex: Int?

    var body: some View {
        AIConversationView(conversation: conversation, style: Self.style(theme: theme, surface: pageBackground),
                           onClose: onClose, bottomAccessory: changeNavigator)
            .environment(\.colorScheme, theme.usesDarkChrome ? .dark : .light)
    }

    static func style(theme: Theme, surface: Color) -> AIConversationStyle {
        AIConversationStyle(
            surface: surface,
            page: Color(nsColor: theme.backgroundColor),
            ink: Color(nsColor: theme.textColor),
            secondaryInk: MuseModalChrome.secondaryTextColor(usesDarkChrome: theme.usesDarkChrome),
            isDark: theme.usesDarkChrome
        )
    }
}

/// While the AI chat is closed, a request in flight or a suggestion waiting for a decision would
/// otherwise have no controls at all (owner, 2026-11-28: "no cancel" once the chat was closed).
/// This small bar at the foot of the editor offers them: Stop while working; Accept, Reject and
/// Show Chat while a suggestion is up. Every button goes through the conversation, so the chat
/// shows the same decision when it opens again.
struct AIPendingChangeBar: View {
    @ObservedObject var conversation: AIConversation
    @ObservedObject var aiController: AIActionController
    let usesDarkChrome: Bool
    let showChat: () -> Void

    private enum Phase { case working, reviewing }

    private var phase: Phase? {
        switch aiController.state {
        case .running: return .working
        case .reviewing: return conversation.pendingSuggestion == nil ? nil : .reviewing
        default: return nil
        }
    }

    var body: some View {
        if let phase {
            HStack(spacing: 10) {
                Image(systemName: AIAskSymbol.name)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                switch phase {
                case .working:
                    Text(AIConversationPresentation.workingLabel)
                    Button(AIConversationPresentation.stopTitle) { conversation.stop() }
                        .keyboardShortcut(.cancelAction)
                case .reviewing:
                    Text(AIConversationPresentation.pendingChangeLabel)
                    Button(AIConversationPresentation.rejectTitle) { conversation.reject() }
                    Button(AIConversationPresentation.acceptTitle) { conversation.accept() }
                        .buttonStyle(.borderedProminent)
                }
                Button(AIConversationPresentation.showChatTitle, action: showChat)
                    .buttonStyle(.link)
            }
            .font(.system(size: 12))
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(usesDarkChrome ? Color(white: 0.2) : Color(white: 0.98)))
            .overlay(Capsule().strokeBorder(usesDarkChrome ? Color.white.opacity(0.12) : Color.black.opacity(0.08)))
            .shadow(color: .black.opacity(usesDarkChrome ? 0.4 : 0.12), radius: 8, y: 3)
            .environment(\.colorScheme, usesDarkChrome ? .dark : .light)
            .padding(.bottom, 16)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(AIConversationPresentation.pendingChangeLabel)
        }
    }
}


// MARK: - AI change navigator (iPhone's `AIChangeNavigator`, owner 2026-11-28)

extension AIDrawerView {
    /// The accepted AI changes in the editor, in order (`AIChangeList`). Reading the marks in the
    /// body tracks them (`DocumentChangeMarks` is observable).
    private var aiChanges: [NSRange] {
        guard let changeMarks, let editor, let storage = editor.textStorage else { return [] }
        let ai = changeMarks.marks(forTextLength: storage.length).ai
        guard !ai.isEmpty else { return [] }
        return AIChangeList.changes(ai, in: storage.string as NSString)
    }

    /// "1 AI change" / "Change 2 of 3" with ↑ ↓, once the page holds accepted AI text.
    var changeNavigator: AnyView? {
        let count = aiChanges.count
        guard count > 0 else { return nil }
        let label = aiChangeIndex.map { AIChangeNavigatorText.position(min($0, count - 1) + 1, of: count) }
            ?? AIChangeNavigatorText.count(count)
        let ink = Color(nsColor: theme.textColor)
        return AnyView(
            HStack(spacing: 4) {
                Capsule()
                    .fill(Color(nsColor: ChangeMarkPalette.aiUnderline(for: theme)))
                    .frame(width: 2.5, height: 14)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(ink.opacity(0.62))
                    .padding(.leading, 6)
                Spacer(minLength: 8)
                navigatorButton("chevron.up", AIChangeNavigatorText.previousTitle, ink: ink) { showAIChange(step: -1) }
                navigatorButton("chevron.down", AIChangeNavigatorText.nextTitle, ink: ink) { showAIChange(step: 1) }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .accessibilityElement(children: .contain)
        )
    }

    private func navigatorButton(_ symbol: String, _ title: String, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    /// ↑ (-1) or ↓ (+1): the page brings that change into view near the top, flashes it (the
    /// system's find indicator) and says "Change i of N".
    private func showAIChange(step: Int) {
        let changes = aiChanges
        guard let editor, let index = AIChangeList.step(from: aiChangeIndex, by: step, count: changes.count) else { return }
        aiChangeIndex = index
        let range = changes[index]
        editor.scrollCharacterRangeToTop(range)
        DispatchQueue.main.async { [weak editor] in editor?.showFindIndicator(for: range) }
        editor.announceAI(AIChangeNavigatorText.position(index + 1, of: changes.count))
    }
}

enum AIChangeNavigatorText {
    static func position(_ index: Int, of count: Int) -> String {
        String(localized: "Change \(index) of \(count)")
    }
    static func count(_ count: Int) -> String {
        count == 1 ? String(localized: "1 AI change") : String(localized: "\(count) AI changes")
    }
    static var previousTitle: String { String(localized: "Previous Change") }
    static var nextTitle: String { String(localized: "Next Change") }
}
