import Foundation
import SwiftUI
import LineformCore

/// The words of the word menu, in the order the list shows them: three large words, two large grey
/// words (things you set rather than places you go), then the small words. The raw value is
/// identity, never localized.
enum WordMenuItem: String, CaseIterable, Identifiable {
    case files
    case outline
    case basics
    case themes
    case settings
    case exportPrint
    case readAloud
    /// Only for a note with two or more slides (`visible(hasHistory:hasSlides:)`).
    case present
    /// Only for a note with embedded images (`visible(…hasEmbeddedImages:)`): writes them into
    /// `images/` beside the note and links them (the large-images alert's Convert).
    case convertImages
    /// Always listed, so a writer can find it; empty, it says how versions are made (owner,
    /// 2026-11-28: "there's no history in iOS").
    case history
    case connectAI
    case about

    enum Style: Equatable {
        case large
        case largeGrey
        case small
    }

    /// What tapping the word does.
    enum Destination: Equatable {
        /// A section page inside the menu.
        case page(WordMenuPage)
        /// The menu closes and the Styling sheet opens.
        case themesSheet
        /// The menu closes and reading aloud starts (its pill shows on the page).
        case readAloud
        /// The menu closes and the slides cover the screen.
        case present
        /// The menu closes and the note's embedded images are converted to linked ones.
        case convertImages
    }

    var id: Self { self }

    /// `hasSlides` is the cached answer (`SlidesAvailability`), never worked out on the open path.
    static func visible(hasHistory: Bool, hasSlides: Bool = false, hasEmbeddedImages: Bool = false) -> [WordMenuItem] {
        allCases.filter { ($0 != .present || hasSlides) && ($0 != .convertImages || hasEmbeddedImages) }
    }

    var style: Style {
        switch self {
        case .files, .outline, .basics: .large
        case .themes, .settings: .largeGrey
        case .exportPrint, .readAloud, .present, .convertImages, .history, .connectAI, .about: .small
        }
    }

    var destination: Destination {
        switch self {
        case .files: .page(.files)
        case .outline: .page(.outline)
        case .basics: .page(.basics)
        case .themes: .themesSheet
        case .settings: .page(.settings)
        case .exportPrint: .page(.exportPrint)
        case .readAloud: .readAloud
        case .present: .present
        case .convertImages: .convertImages
        case .history: .page(.history)
        case .connectAI: .page(.connectAI)
        case .about: .page(.about)
        }
    }

    /// Display name. The Mac's strings and translations where the English matches.
    var title: String {
        switch self {
        case .files: String(localized: "Files")
        case .outline: String(localized: "Outline")
        case .basics: String(localized: "Markdown Basics")
        case .themes: String(localized: "Themes")
        case .settings: String(localized: "Settings")
        case .exportPrint: String(localized: "Export & Print")
        case .readAloud: String(localized: "Read Aloud")
        case .present: String(localized: "Present")
        case .convertImages: String(localized: "Convert to Linked Images")
        case .history: String(localized: "History")
        case .connectAI: String(localized: "Connect Your AI")
        case .about: String(localized: "About Lineform")
        }
    }

    /// What VoiceOver adds for a word that leaves the menu instead of opening a page.
    var accessibilityHint: String? {
        switch destination {
        case .page: nil
        case .themesSheet: String(localized: "Closes the menu and opens the reading themes.")
        case .readAloud: String(localized: "Closes the menu and reads the document aloud.")
        case .present: String(localized: "Closes the menu and shows the note as slides.")
        case .convertImages: String(localized: "Closes the menu and saves the note’s embedded images as files.")
        }
    }
}

/// A page inside the word menu. The corner button goes back one page at a time (folder → Files →
/// words).
enum WordMenuPage: Hashable {
    case files
    case folder(FilesFolderRoute)
    case outline
    case basics
    case settings
    case exportPrint
    case history
    case connectAI
    case about

    var title: String {
        switch self {
        case .files: WordMenuItem.files.title
        case .folder(let route): route.title
        case .outline: WordMenuItem.outline.title
        case .basics: WordMenuItem.basics.title
        case .settings: WordMenuItem.settings.title
        case .exportPrint: WordMenuItem.exportPrint.title
        case .history: WordMenuItem.history.title
        case .connectAI: WordMenuItem.connectAI.title
        case .about: WordMenuItem.about.title
        }
    }

    /// Files and its folders keep the Files store visible (scanning and watching).
    var showsFiles: Bool {
        switch self {
        case .files, .folder: true
        default: false
        }
    }
}

/// The word menu's navigation: a stack of pages over the word list. Every move is instant.
struct WordMenuNavigation: Equatable {
    private(set) var stack: [WordMenuPage] = []

    /// ← from the first page went back to the words, and that page stays in the card at the strip:
    /// the card shows where the writer was, and a tap on it goes back there (owner, 2026-11-29:
    /// "I never click to go to writing. So why is the writing showing on the right-hand side?").
    private(set) var isParked = false

    var top: WordMenuPage? { stack.last }
    /// No page at all: the card holds the document.
    var isOnWordList: Bool { stack.isEmpty }
    /// The words are out to be chosen from: the document's card, or a parked page's.
    var showsWords: Bool { stack.isEmpty || isParked }

    mutating func push(_ page: WordMenuPage) { stack.append(page) }

    /// Back one page. False on the word list (the corner button closes the menu there).
    @discardableResult
    mutating func back() -> Bool {
        guard !stack.isEmpty else { return false }
        stack.removeLast()
        return true
    }

    /// ← on the first page (or ⋯ on any page): the words come out with that page still in the
    /// card.
    mutating func park() {
        guard !stack.isEmpty else { return }
        isParked = true
    }

    /// The parked page's card was tapped: it is the page again.
    mutating func unpark() { isParked = false }

    /// A word chosen while a page is parked: that word's page, or the parked one if it is the
    /// same word (its scroll kept).
    mutating func openFromWords(_ page: WordMenuPage) {
        if stack != [page] { stack = [page] }
        isParked = false
    }

    /// The menu closes from the words: the parked page leaves the card for the document.
    mutating func leaveParked() {
        guard isParked else { return }
        stack = []
        isParked = false
    }
}

/// Where the writer is in the word menu, kept apart from the menu's view so the menu can be
/// reopened exactly there: the page stack, Files' search (its text, scope, replace row and the
/// running search) and each page's scroll position. The screen makes a fresh one for every ⋯
/// open; after a card or search result opens a document it keeps this one, and the round ← at
/// the bottom left (`ResumeMenuButton`) reopens the menu on it.
@MainActor
@Observable
final class WordMenuSession {
    var navigation = WordMenuNavigation()
    var filesQuery = ""
    var filesScope: FilesSearchScope = .allDocuments
    var isReplaceShown = false
    var replacement = ""
    /// Files' search, made on the first query.
    var search: SearchController?
    /// The tag filter's tokens in Files' search (All documents).
    var filesTags: [String] = []
    /// Every note's tags, counted off the main thread while Files is on screen (made there).
    var tagIndex: MarkdownTagIndex?
    /// "Search this document": the menu closes and the page's find bar opens with the query.
    /// Nil where the page has no text view to search (the list in the menu stays).
    @ObservationIgnored var findInDocument: ((String) -> Void)?
    /// Each page's scroll offset, by its depth in the stack (1 = the first page).
    @ObservationIgnored var scrollOffsets: [Int: CGFloat] = [:]
    /// A card or search result opened a document from this menu: the way back is offered.
    @ObservationIgnored private(set) var openedDocument = false
    /// Whether the word list shows Present, decided once when this menu opens and kept until it
    /// closes: a row that came or went while the menu was up moved every word in the list (owner,
    /// 2026-11-29: "the stuff below… should not move").
    @ObservationIgnored var showsPresent: Bool?

    /// A card, a search result or a match is opening a document (or a place in this one).
    func noteOpenedDocument() {
        openedDocument = true
        WordMenuTiming.begin(.openCard)
    }

    /// The menu is shown again on this session.
    func resumed() { openedDocument = false }

    /// The session is over: Files' search stops scanning and searching.
    func end() {
        search?.stop()
        tagIndex?.stop()
    }

    /// The page the way back returns to, for VoiceOver: "Back to Files" (or the folder's name).
    var resumeAccessibilityLabel: String {
        let title = navigation.top?.title ?? WordMenuItem.files.title
        return String(localized: "Back to \(title)")
    }
}

/// A card or search result opens a document: the menu stays up until the new text is in hand,
/// then closes straight onto it. Closed at the tap, the outgoing page showed for a few frames
/// before the new text replaced it (owner, 2026-11-29: "it's so fast… almost glitchy"). A slow
/// open (a download, a very long file) still closes the menu after `limit`; the page then shows
/// that open's own state.
@MainActor
final class WordMenuOpenHold {
    nonisolated static let limit: Duration = .milliseconds(450)

    private var close: (@MainActor () -> Void)?

    init(close: @escaping @MainActor () -> Void, limit: Duration = WordMenuOpenHold.limit) {
        self.close = close
        Task { @MainActor in
            try? await Task.sleep(for: limit)
            self.release()
        }
    }

    /// The new text is in hand (or the open ended another way): the menu closes, once.
    func release() {
        guard let close else { return }
        self.close = nil
        close()
    }

    /// Opens `url` through `open` and closes the menu once it is in, or after `limit`.
    static func open(_ open: @escaping @MainActor () async -> Void, then close: @escaping @MainActor () -> Void) {
        let hold = WordMenuOpenHold(close: close)
        Task { @MainActor in
            await open()
            hold.release()
        }
    }
}

extension EnvironmentValues {
    /// The menu's session, for the cards that note an open and the pages that keep their scroll.
    @Entry var wordMenuSession: WordMenuSession? = nil
    /// The depth of the page on screen in the menu's stack (0: none).
    @Entry var wordMenuPageDepth: Int = 0
}
