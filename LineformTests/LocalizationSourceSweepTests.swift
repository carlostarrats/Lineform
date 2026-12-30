import XCTest
@testable import Lineform

/// The gate the other five did not cover.
///
/// `LocalizationCatalogTests` asserts that the CATALOG is internally consistent — every key
/// translated, specifiers matching, plurals shaped per language. All five pass with a display
/// string that never reached the catalog at all, which is how ~40 strings shipped English with
/// every gate green. This test scans the SOURCE instead and asks the opposite question: is any
/// user-facing literal still un-localized?
///
/// Two rules, because SwiftUI has two overloads:
///
/// * At a `LocalizedStringKey` position (`Text("…")`, `Button("…")`, `.help("…")`, …) a bare
///   literal genuinely localizes, so it only has to BE a catalog key.
/// * Anywhere else — a `String` constant, an `NSAlert.messageText`, an `NSTextField` label —
///   the literal is a plain `String`. `Button(someString)` then selects the VERBATIM overload,
///   so catalog membership buys nothing: `"Rename"`, `"Cancel"` and `"Delete"` were all catalog
///   keys and all still drew English. Those must be `String(localized:)` **at their definition
///   site**.
///
/// Modelled on `MainMenuIconDecoratorTests.testEveryLocalizedMenuTitleLiteralIsInAllEnglishTitleKeys`:
/// read the sources from the repo via `#filePath`, and fail loudly rather than vacuously if the
/// scan ever stops matching.
final class LocalizationSourceSweepTests: XCTestCase {

    // MARK: - Allowlist
    //
    // Every entry needs a one-line reason. An over-broad allowlist recreates exactly the hole
    // this test exists to close, so prefer localizing the string to exempting it.

    /// Files where no literal is ever drawn.
    private static let exemptFiles: [String: String] = [
        "NotesToMarkdown.swift":
            "Convert to Markdown's heading keywords (\"things to know\", \"to do\"…) are matched against the writer's own English text, never shown; its two UI strings use String(localized:).",
        "SystemMenuItemTitles.swift":
            "Generated table OF Apple's translations, keyed by English; regenerate with packaging/extract-system-menu-titles.py. Lineform never draws these.",
        "MainMenuIconDecorator.swift":
            "Icon lookup tables — normalized English titles and their per-language aliases. The decorator only ever sets NSMenuItem.image; it writes no titles.",
        "LineformAppIntents.swift":
            "Every literal is a LocalizedStringResource / IntentDescription / @Parameter title / AppShortcut phrase. Those types localize a bare literal by construction and extract into Localizable.xcstrings and AppShortcuts.xcstrings, where LocalizationCatalogTests covers them.",
        "AIPromptLexicon.swift":
            "The curated prompt-word vocabulary: its forms in six languages are matched against the typed instruction (never drawn), its directions are sent to the AI model (never drawn), and its questions and chip labels are catalog KEYS resolved at run time through `String(localized: String.LocalizationValue(key), bundle:)` (package catalog, six languages, `extractionState: manual`). The `Directions:` header and keep-constraint are model instructions. AIPromptLexiconTests and AIPromptLexiconLanguageTests pin it.",
        "WidgetRecents.swift":
            "The widget's Control Center intent (`NewLineformNoteControlIntent`): LocalizedStringResource / IntentDescription literals that localize by construction from the iPhone catalog, which holds both keys in all six languages.",
        "LineformNoteIntents.swift":
            "The Mac's note entity and Add / Get / Find / Open Note intents: every literal is a TypeDisplayRepresentation / LocalizedStringResource / IntentDescription / @Parameter / Summary, which localize by construction; every key is in the Mac catalog in six languages.",
        "PhoneAppIntents.swift":
            "The iPhone's copy of LineformAppIntents.swift: the same LocalizedStringResource / IntentDescription / @Parameter / AppShortcut literals, which localize by construction from the iPhone catalog and the Mac's AppShortcuts.xcstrings (by reference). PhoneAppIntentsTests.testTheIntentStringsAreLocalized checks every language.",
    ]

    /// `File.swift|declaration` — whole declarations that are deliberately English.
    private static let exemptDeclarations: [String: String] = [
        "AIActionPrompt.swift|differentResultInstruction":
            "Try Again's line in the system prompt sent to the AI model, never drawn. Pinned by AIActionPromptTests, like modelInstruction.",
        "AIActionPrompt.swift|noteInstruction":
            "The selection toolbar's note line in the system prompt sent to the AI model, never drawn. Pinned by AIActionPromptTests, like modelInstruction.",
        "AIActionPrompt.swift|modelInstruction":
            "Per-action instructions sent to the AI model, never drawn. Pinned verbatim by the plan and AIActionPromptTests; the writer's language travels in the document text itself.",
        "AppCommands.swift|allEnglishTitleKeys":
            "The decorator's English lookup keys. They must stay byte-identical to the English source strings, so localizing them would break title matching in every language.",
        "ReadingExperiencePopover.swift|visibleControlLabels":
            "An English-pinned inventory of the drawer's controls, asserted by ReadingProfileStoreTests. The labels actually drawn are separate String(localized:) constants.",
    ]

    /// `File.swift|key` — `String(localized:)` keys deliberately absent from their root's catalog.
    private static let exemptLocalizationKeys: [String: String] = [
        "WindowCloseController.swift|Lineform could not remove discarded draft at %@: %@":
            "An NSLog format string, never drawn. It resolves to the English key, which is what the log should say.",
    ]

    /// Calls whose string argument is a programmer-facing diagnostic, never UI.
    private static let exemptCallees: [String: String] = [
        "fatalError": "Programmer-facing trap message.",
        "assert": "Programmer-facing assertion message.",
        "assertionFailure": "Programmer-facing assertion message.",
        "precondition": "Programmer-facing precondition message.",
        "preconditionFailure": "Programmer-facing precondition message.",
    ]

    /// `File.swift|literal` — individual literals that are not display copy.
    private static let exemptLiterals: [String: String] = [
        // Identifiers and paths.
        "SharedNoteWriter.swift|Shared Notes": "Folder name inside the app group; never shown to the writer.",
        "MacSharedNotePickup.swift|Lineform/Shared Notes": "Folder path in Application Support where picked-up shared notes are kept; a path, not chrome.",
        "SharedNoteWriter.swift|Documents": "The iCloud container's Documents folder name (a path component).",
        "SelectionController.swift|Aa": "The selection bar's Format glyph, like its B / I / S glyphs; its name, Format, is localized separately.",
        "AnnouncementFetcher.swift|Accept": "HTTP request header field name.",
        "PlatformFontSupport.swift|New York": "Font family name matched to pick the system design; never shown.",
        "PlatformFontSupport.swift|Serif": "Font family name matched to pick the system design; never shown.",
        "PlatformFontSupport.swift|Mono": "Font family name matched to pick the system design; never shown.",
        "PlatformFontSupport.swift|Rounded": "Font family name matched to pick the system design; never shown.",
        "AppUpdateCheck.swift|Accept": "HTTP request header field name.",
        "OutlineSidebarView.swift|Lineform": "The app name — never translated (plan Global Constraints).",
        "FirstLaunchIntroOverlay.swift|Lineform": "The welcome card's wordmark, spoken by VoiceOver: the app name — never translated.",
        "FilesStore.swift|Lineform": "The iPhone Files section's iCloud root: the app name, as on the Mac — never translated.",
        "WhatsNewCard.swift|Lineform": "The What's New wordmark, spoken by VoiceOver: the app name — never translated.",
        "WhatsNewSheet.swift|Lineform": "The What's New wordmark, spoken by VoiceOver: the app name — never translated.",
        "WhatsNewSheet.swift|Review": "Matched against UIKit class names to detect the system review sheet, never displayed.",
        "WhatsNewCard.swift|macOS %@.%@.%@": "The system line in a feedback email to support, never displayed in the app.",
        "LineformLinks.swift|Lineform feedback": "The subject of a feedback email to support, kept in English so support can sort it.",
        "OutlineSidebarView.swift|Documents": "The `Documents` path component of the iCloud container URL.",
        "DocumentFolderResolver.swift|Documents": "The `Documents` path component of the iCloud container URL.",
        "RoutingPassageHistoryStore.swift|Documents": "The `Documents` path component of the iCloud container URL.",
        "SharedPassageHistoryStore.swift|Documents": "The `Documents` path component of the iCloud container URL.",
        "SharedPassageHistoryStore.swift|History": "The container's hidden `History` folder (a path component).",
        "SharedPassageHistoryStore.swift|Cleared": "The `Cleared` path component of the shared History folder.",
        "BundledFontRegistrar.swift|Fonts": "Bundle subdirectory name.",
        "PhoneExportWriter.swift|Exports": "The iPhone's temporary export folder name, never displayed.",
        "DiagramLog.swift|Library/Application Support": "File-system path component.",
        "PassageHistoryStore.swift|Library/Application Support": "File-system path component.",
        "SpeechVoiceResolver.swift|Hans":
            "ISO 15924 script subtag compared against BCP-47 voice tags, never displayed.",
        "SpeechVoiceResolver.swift|Hant":
            "ISO 15924 script subtag compared against BCP-47 voice tags, never displayed.",

        // Brand names. Never translated (plan Global Constraints).
        "AIProvider.swift|Claude": "Brand name.",
        "AIProvider.swift|Google": "Brand name.",
        "AIProvider.swift|Anthropic": "Brand name.",
        // The Model picker's product names (`AIProvider.models`). Never translated.
        "AIProvider.swift|Claude Haiku 5.5": "Model product name.",
        "AIProvider.swift|Claude Sonnet 5.5": "Model product name.",
        "AIProvider.swift|Claude Opus 5.5": "Model product name.",
        "AIProvider.swift|GPT-6 Luna": "Model product name.",
        "AIProvider.swift|GPT-6.1 Terra": "Model product name.",
        "AIProvider.swift|GPT-6.2 Sol": "Model product name.",
        "AIProvider.swift|Gemini 3.5 Flash-Lite": "Model product name.",
        "AIProvider.swift|Gemini 3.8 Flash": "Model product name.",
        "AIProvider.swift|Gemini 4 Hydrogen": "Model product name.",
        "AIProvider.swift|Gemini 4 Neon": "Model product name.",
        "AIProvider.swift|AIConnection(provider: %@, endpoint: %@, ":
            "Debug description, never displayed; deliberately redacts the key.",
        "AIProvider.swift|model: %@, apiKey: %@)":
            "Debug description, never displayed; deliberately redacts the key.",
        "OpenAICompatibleClient.swift|Authorization": "HTTP header name.",
        "OpenAICompatibleClient.swift|Bearer %@": "HTTP header value.",
        "AIServerModels.swift|Accept": "HTTP header name.",
        "LastSeenStore.swift|Library/Application Support/Lineform/LastSeen.json": "File path, never displayed.",
        "SaveFingerprintStore.swift|Library/Application Support/Lineform/Fingerprints.json": "File path, never displayed.",
        "MacSpotlightIndex.swift|Spotlight could not be updated: %@": "Log message for Console, never displayed.",
        "PresentationWindowController.swift|Presenting slides": "ProcessInfo activity reason for the system, never displayed.",
        "ScanFlow.swift|Read scanned pages": "Background-task assertion name for the system, never displayed.",
        "ScanFlow.swift|Birds of the Estuary": "Simulator stand-in scanned page: sample document text, never chrome.",
        "ScanFlow.swift|Terns": "Simulator stand-in scanned page: sample document text, never chrome.",
        "ScanFlow.swift|Common terns arrive in late April and nest on the": "Simulator stand-in scanned page: sample document text, never chrome.",
        "ScanFlow.swift|Where to look": "Simulator stand-in scanned page: sample document text, never chrome.",
        "ScanFlow.swift|Waders": "Simulator stand-in scanned page: sample document text, never chrome.",
        "ScanFlow.swift|Redshank and curlew feed on the mud as the tide": "Simulator stand-in scanned page: sample document text, never chrome.",
        "AIServerModels.swift|Authorization": "HTTP header name.",
        "AIServerModels.swift|Bearer %@": "HTTP header value.",
        "AIConnectionCheck.swift|Reply with the single word OK.": "Fixed prompt sent to the AI by Connect's check, never displayed.",

        // Typeface names. Never translated (plan Global Constraints); only the descriptive
        // "Monospaced" label is, and it is String(localized:) in the same array.
        "FontOption.swift|SF Pro": "Typeface name.",
        "FontOption.swift|New York": "Typeface name.",
        "FontOption.swift|Atkinson Hyperlegible Next": "Typeface name.",
        "PlatformFontSupport.swift|Atkinson Hyperlegible Next": "Typeface family name used to identify the bundled font, never drawn as UI text.",
        "FontOption.swift|Comic Sans MS": "Typeface name.",

        // Document content, which the CLAUDE.md invariant forbids translating.
        "MarkdownBlockGrouping.swift|Note": "GitHub callout label — document content, stays in the document's language.",
        "MarkdownBlockGrouping.swift|Tip": "GitHub callout label — document content.",
        "MarkdownBlockGrouping.swift|Important": "GitHub callout label — document content.",
        "MarkdownBlockGrouping.swift|Warning": "GitHub callout label — document content.",
        "MarkdownBlockGrouping.swift|Caution": "GitHub callout label — document content.",
        "CodeHighlighting.swift|None": "Language keyword highlighted inside a code block — document content.",
        "CodeHighlighting.swift|True": "Language keyword highlighted inside a code block — document content.",
        "CodeHighlighting.swift|False": "Language keyword highlighted inside a code block — document content.",
        "MarkdownReference.swift|flowchart LR":
            "Mermaid diagram syntax shown as an example — document content, never localized. The "
            + "keycap legends `Tab` and `Return` used to sit here too; both are label rows now and "
            + "route through the catalog, so this is the reference's only remaining exemption.",

        // Persisted identity. ReadingProfile is Codable and its `name` is written into the
        // stored active profile, so display goes through the localized ReadingPreset.title.
        "ReadingPreset.swift|Paper": "ReadingProfile.name — persisted Codable identity; ReadingPreset.title is the display name.",
        "ReadingPreset.swift|Quiet": "ReadingProfile.name — persisted Codable identity.",
        "ReadingPreset.swift|Code": "ReadingProfile.name — persisted Codable identity.",
        "ReadingPreset.swift|Calm": "ReadingProfile.name — persisted Codable identity.",
        "ReadingPreset.swift|Focus": "ReadingProfile.name — persisted Codable identity.",
        "ReadingPreset.swift|Dyslexia": "ReadingProfile.name — persisted Codable identity; ReadingPreset.title is the display name.",
        "ReadingPreset.swift|Low vision": "ReadingProfile.name — persisted Codable identity; ReadingPreset.title is the display name.",
        "ReadingPreset.swift|Listening": "ReadingProfile.name — persisted Codable identity; ReadingPreset.title is the display name.",
        "ReadingProfile.swift|Original": "ReadingProfile.name — persisted Codable identity.",

        // Types with no UI consumer today. Recorded by the 2026-08-05 final review: nothing
        // reads them, so translating them would be dead copy — but a future picker that wires
        // one up must localize it first.
        "ReadingProfile.swift|No Focus": "FocusMode.displayName has no UI consumer (final review 2026-08-05).",
        "ReadingProfile.swift|Current Line": "FocusMode.displayName has no UI consumer.",
        "ReadingProfile.swift|Current Sentence": "FocusMode.displayName has no UI consumer.",
        "ReadingProfile.swift|Current Paragraph": "FocusMode.displayName has no UI consumer.",
        "Theme.swift|Original": "Theme.name has no UI consumer; drawn theme names come from ReadingPreset.title.",
        "Theme.swift|Paper": "Theme.name has no UI consumer.",
        "Theme.swift|Calm": "Theme.name has no UI consumer.",
        "Theme.swift|Quiet": "Theme.name has no UI consumer.",
        "Theme.swift|Night": "Theme.name has no UI consumer.",
        "ExportTypographyPreset.swift|Normal": "ExportTypographyPreset.displayName has no UI consumer.",
        "ExportTypographyPreset.swift|Styled": "ExportTypographyPreset.displayName has no UI consumer.",
        // `testTheNoUIConsumerClaimsAreStillTrue` is what keeps the ten entries above honest:
        // "nothing reads this" is the claim, and the literal-existence check cannot make it.

        // Diagnostics written to the on-disk diagram log, never shown.
        "MathRendering.swift|Math render produced no image": "Diagram-log diagnostic.",
        "MermaidRendering.swift|unsupported mermaid type": "Diagram-log diagnostic.",
        "MermaidRendering.swift|Pie render produced no image": "Diagram-log diagnostic.",
        "MermaidRendering.swift|Mermaid orientation pass could not allocate": "Diagram-log diagnostic.",
        "MermaidRendering.swift|Mermaid render produced no image": "Diagram-log diagnostic.",

        // DEBUG-only stderr diagnostics for the forced StoreKit review-prompt QA seam. These are
        // never rendered in app UI and the entire call sites are compiled out of Release.
        "AppReviewPromptStore.swift|eligibility forced for local QA": "DEBUG-only stderr QA diagnostic.",
        "AppReviewPromptStore.swift|Lineform review prompt QA: %@\n": "DEBUG-only stderr QA diagnostic.",
        "EditorContainerView.swift|requesting StoreKit system sheet": "DEBUG-only stderr QA diagnostic.",

        // iPhone app diagnostics, never drawn.
        "OpenDocument.swift|Save document":
            "Background-task debug name passed to beginBackgroundTask(withName:); only system diagnostics show it.",
        "OpenDocument.swift|Autosave could not write %@: %@": "os_log diagnostic (Logger.error), never drawn.",
        "AgeSignalCheck.swift|Age range check started": "os_log diagnostic (Logger.notice), never drawn.",
        "AgeSignalCheck.swift|Age range check finished: %@": "os_log diagnostic (Logger.notice), never drawn.",
        "AgeSignalCheck.swift|Age range required here: %@": "os_log diagnostic (Logger.notice), never drawn.",
        "AgeSignalCheck.swift|Age range check failed: %@": "os_log diagnostic (Logger.error), never drawn.",
        "OpenDocument.swift|Autosave could not rename %@: %@": "os_log diagnostic (Logger.error), never drawn.",
        "OpenDocument.swift|iCloud did not download a file to open": "os_log diagnostic (Logger.error), never drawn.",
        "OpenDocument.swift|Save As could not stage a copy: %@": "os_log diagnostic (Logger.error), never drawn.",
        "FilesStore.swift|The Workspace bookmark no longer resolves": "os_log diagnostic (Logger.error), never drawn.",
        "FilesStore.swift|The stale Workspace bookmark could not be refreshed": "os_log diagnostic (Logger.error), never drawn.",
        "FilesStore.swift|Could not make a bookmark for the chosen Workspace": "os_log diagnostic (Logger.error), never drawn.",
        "FilesStore.swift|Rename failed: %@": "os_log diagnostic (Logger.error), never drawn.",
        "WorkspaceLocationLabel.swift|Google Drive": "A provider's own product name (as Finder and Files show it), never translated.",
        "WorkspaceLocationLabel.swift|Dropbox": "A provider's own product name (as Finder and Files show it), never translated.",
        "WorkspaceLocationLabel.swift|Box": "A provider's own product name (as Finder and Files show it), never translated.",
        "WorkspaceLocationLabel.swift|Library": "A path component matched in ~/Library/CloudStorage, never drawn.",
        "WorkspaceLocationLabel.swift|Volumes": "A path component matched in /Volumes, never drawn.",
        "FilesStore.swift|Trash failed: %@": "os_log diagnostic (Logger.error), never drawn.",
        "FilesStore.swift|Move failed: %@": "os_log diagnostic (Logger.error), never drawn.",
        "FilesStore.swift|New Folder failed: %@": "os_log diagnostic (Logger.error), never drawn.",
        "WordMenu.swift|Open word menu": "OSSignposter interval name (Instruments only), never drawn.",
        "WordMenu.swift|Word menu open: %@ ms": "os_log timing diagnostic (Logger.log), never drawn.",
        "OpenDocument.swift|Trash":
            "A folder name matched in a file path (isTrashLocation), never drawn.",
    ]

    /// Positions where SwiftUI (or App Intents) reads a bare literal as a `LocalizedStringKey`.
    /// A literal here localizes on its own and only has to be in the catalog.
    private static let localizedStringKeyCallees: Set<String> = [
        "Text", "Button", "Label", "Toggle", "Picker", "TextField", "SecureField", "Link",
        "Menu", "Stepper", "Section", "alert", "confirmationDialog", "help", "searchable",
        "accessibilityLabel", "accessibilityHint", "accessibilityValue", "navigationTitle",
        "tabItem",
    ]

    /// Names from the two lists above that no bare literal in `Lineform/` currently sits directly
    /// inside. They are kept because the rule is about the framework position, not about today's
    /// call sites — but they are recorded, not assumed, by
    /// `testEveryCalleeAllowlistEntryIsLiveOrRecordedAsUnused`.
    ///
    /// "No call site" here means no call site the LEXER attributes to this callee: `Toggle`,
    /// `Menu`, `accessibilityHint` and `accessibilityValue` are all used in the app, but always
    /// with a `String(localized:)` argument, so the innermost enclosing call is `String`. Which is
    /// the good outcome — the entry is a safety net for a bare literal that has not been written.
    private static let calleesWithNoCallSiteToday: Set<String> = [
        "SecureField", "Link", "Stepper", "Toggle", "Menu", "confirmationDialog", "navigationTitle",
        "tabItem", "accessibilityHint", "accessibilityValue",
        "precondition", "preconditionFailure",
    ]

    // MARK: - The gate

    func testNoUserFacingLiteralEscapesTheCatalog() throws {
        let sources = try Self.swiftSources()
        XCTAssertGreaterThan(sources.count, 60, "the source sweep found almost no files — it has gone blind")

        let catalogKeysByRoot = try Self.catalogKeysByRoot()
        for root in Self.sourceRoots {
            XCTAssertGreaterThan(catalogKeysByRoot[root]?.count ?? 0, Self.minimumCatalogKeys[root] ?? 100,
                                 "\(root)'s catalog read back almost empty — the scan would pass vacuously")
        }

        var scannedDisplayLiterals = 0
        var checkedLocalizationKeys = 0
        var failures: [String] = []

        for source in sources {
            if Self.exemptFiles[source.name] != nil { continue }
            // Each root resolves strings from its OWN bundle (the app's from `Bundle.main`, the
            // package's from `.module`), so a key only in the other catalog shows English silently.
            let catalogKeys = catalogKeysByRoot[source.root] ?? []
            for literal in Self.literals(in: source.text) {
                // `String(localized: "key", …)`: the key must be in this root's catalog. An
                // interpolated key extracts under `%@`/`%lld`, which this scan cannot rebuild.
                if literal.isLocalizationKey, !literal.isInterpolated {
                    checkedLocalizationKeys += 1
                    if !catalogKeys.contains(literal.text),
                       Self.exemptLocalizationKeys["\(source.name)|\(literal.text)"] == nil {
                        failures.append("\(source.name):\(literal.line): String(localized: \"\(literal.text)\") is not "
                                        + "a key in \(Self.catalogPaths[source.root] ?? source.root)")
                    }
                }
                guard Self.isDisplayCopy(literal.text) else { continue }
                if literal.isLocalized { scannedDisplayLiterals += 1; continue }
                if literal.isEnumRawValue { continue }
                if let callee = literal.callee, Self.exemptCallees[callee] != nil { continue }
                if let declaration = literal.declaration,
                   Self.exemptDeclarations["\(source.name)|\(declaration)"] != nil { continue }
                if Self.exemptLiterals["\(source.name)|\(literal.text)"] != nil { continue }

                scannedDisplayLiterals += 1
                let site = "\(source.name):\(literal.line)"
                if let callee = literal.callee, Self.localizedStringKeyCallees.contains(callee) {
                    // A LocalizedStringKey literal localizes on its own — but only if the
                    // catalog carries it. Interpolated ones extract under a `%@`/`%lld` key
                    // this scan cannot reconstruct exactly; the completeness gate covers those.
                    if literal.isInterpolated { continue }
                    if !catalogKeys.contains(literal.text) {
                        failures.append("\(site): \(callee)(\"\(literal.text)\") is not a key in "
                                        + (Self.catalogPaths[source.root] ?? source.root))
                    }
                } else {
                    failures.append(
                        "\(site): \"\(literal.text)\" is user-facing but plain — wrap it in "
                            + "String(localized:) at its definition site, or add it to "
                            + "exemptLiterals with a reason (enclosing call: \(literal.callee ?? "none"))"
                    )
                }
            }
        }

        XCTAssertGreaterThan(checkedLocalizationKeys, 300,
                             "almost no String(localized:) keys were found — the key check has gone blind")
        XCTAssertGreaterThan(scannedDisplayLiterals, 150,
                             "the display-copy filter matched almost nothing — the scan has gone blind")
        XCTAssertEqual(failures, [], "un-localized user-facing literals:\n" + failures.joined(separator: "\n"))
    }

    /// The allowlist is only honest if it stays live. An entry that no longer matches anything
    /// is a rule nobody is reading any more.
    func testEveryAllowlistEntryStillMatchesSomething() throws {
        let sources = try Self.swiftSources()
        let names = Set(sources.map(\.name))
        for file in Self.exemptFiles.keys {
            XCTAssertTrue(names.contains(file), "exemptFiles: \(file) no longer exists")
        }

        var seenLiterals: Set<String> = []
        var seenDeclarations: Set<String> = []
        var seenLocalizationKeys: Set<String> = []
        for source in sources {
            for literal in Self.literals(in: source.text) where literal.isLocalizationKey {
                seenLocalizationKeys.insert("\(source.name)|\(literal.text)")
            }
            for literal in Self.literals(in: source.text) where !literal.isLocalized {
                seenLiterals.insert("\(source.name)|\(literal.text)")
                if let declaration = literal.declaration {
                    seenDeclarations.insert("\(source.name)|\(declaration)")
                }
            }
        }
        for entry in Self.exemptLiterals.keys {
            XCTAssertTrue(seenLiterals.contains(entry), "exemptLiterals: \(entry) matches nothing — delete it")
        }
        for entry in Self.exemptLocalizationKeys.keys {
            XCTAssertTrue(seenLocalizationKeys.contains(entry), "exemptLocalizationKeys: \(entry) matches nothing — delete it")
        }
        for entry in Self.exemptDeclarations.keys {
            XCTAssertTrue(seenDeclarations.contains(entry), "exemptDeclarations: \(entry) matches nothing — delete it")
        }
    }

    /// The other two allowlists — `exemptCallees` and `localizedStringKeyCallees` — were outside
    /// the liveness gate above, which is how a whole class of entry stayed unchecked. They cannot
    /// use the same rule verbatim: they name a POSITION in a framework API, so several are
    /// deliberately listed before the app has a call site for them (`Toggle`, `navigationTitle`,
    /// `precondition`). So the assertion is on the split itself — every name is either live here
    /// or recorded as not-yet-used, and it is a one-line move between the two. Nothing is silent.
    func testEveryCalleeAllowlistEntryIsLiveOrRecordedAsUnused() throws {
        var seenCallees: Set<String> = []
        for source in try Self.swiftSources() {
            for literal in Self.literals(in: source.text) {
                if let callee = literal.callee { seenCallees.insert(callee) }
            }
        }

        let declared = Set(Self.exemptCallees.keys).union(Self.localizedStringKeyCallees)
        XCTAssertEqual(
            declared.subtracting(seenCallees), Self.calleesWithNoCallSiteToday,
            "a callee allowlist entry changed liveness. A name that gained a call site must be "
                + "removed from calleesWithNoCallSiteToday; a name that lost its last one must be "
                + "added (or deleted, if the rule is dead)")
    }

    /// Ten allowlist entries above rest on a claim `testEveryAllowlistEntryStillMatchesSomething`
    /// cannot make: that nothing READS these symbols into a display position. Someone writing
    /// `Text(Theme.name)` — the exact regression fixed in `ReadingExperiencePopover`, where
    /// `Text(preset.profile.name)` drew an untranslated theme name — would leave the sweep green,
    /// because the literal never moves.
    ///
    /// Receiver-qualified textual probes, so this stays cheap. Not airtight: binding the value to
    /// a local first (`let t = theme; Text(t.name)`) slips past. It catches the direct form, which
    /// is the form that actually gets written.
    func testTheNoUIConsumerClaimsAreStillTrue() throws {
        let probes: [(declaredIn: String, pattern: String, symbol: String, positiveControl: String)] = [
            ("ReadingProfile.swift", #"\bfocusMode\s*\.\s*displayName\b|\bFocusMode\.\w+\.displayName\b"#,
             "FocusMode.displayName", "Text(profile.focusMode.displayName)"),
            ("ExportTypographyPreset.swift", #"\b\w*[tT]ypographyPreset\s*\.\s*displayName\b|\bpreset\s*\.\s*displayName\b"#,
             "ExportTypographyPreset.displayName", "Text(typographyPreset.displayName)"),
            ("Theme.swift", #"\btheme\s*\.\s*name\b|\bTheme\.\w+\.name\b"#,
             "Theme.name", "Text(theme.name)"),
        ]
        let sources = try Self.swiftSources()
        for probe in probes {
            let regex = try NSRegularExpression(pattern: probe.pattern)
            func matches(_ text: String) -> Bool {
                regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
            }
            // A typo'd pattern would match nothing and pass vacuously.
            XCTAssertTrue(matches(probe.positiveControl),
                          "\(probe.symbol): the probe does not match its own positive control")
            for source in sources where source.name != probe.declaredIn {
                XCTAssertFalse(
                    matches(source.text),
                    "\(source.name) now reads \(probe.symbol). Its allowlist entry says it has no UI "
                        + "consumer — either that is no longer true and the string must be localized, "
                        + "or the entry's reason needs rewriting."
                )
            }
        }
    }

    /// The allowlists key files by name alone ("File.swift|key"). With several roots scanned, a name
    /// in both would make an entry ambiguous, so no name may appear in both.
    func testNoSwiftFileNameAppearsInBothSourceRoots() throws {
        var namesByRoot: [Set<String>] = []
        for path in Self.sourceRoots {
            let root = Self.repoRoot().appendingPathComponent(path)
            let walker = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            var names: Set<String> = []
            for case let url as URL in walker where url.pathExtension == "swift" {
                names.insert(url.lastPathComponent)
            }
            XCTAssertFalse(names.isEmpty, "\(path) holds no Swift files; the root is wrong")
            namesByRoot.append(names)
        }
        for (i, a) in namesByRoot.enumerated() {
            for b in namesByRoot[(i + 1)...] {
                XCTAssertEqual(a.intersection(b).sorted(), [],
                               "these file names are in more than one source root")
            }
        }
    }

    // MARK: - Scanning

    private struct Source {
        let name: String
        let text: String
        /// The entry of `sourceRoots` the file was found under.
        let root: String
    }

    private struct Literal {
        let text: String
        let line: Int
        let callee: String?
        let declaration: String?
        let isLocalized: Bool
        let isInterpolated: Bool
        let isEnumRawValue: Bool
        /// The literal straight after `localized:` in `String(localized:` or
        /// `AttributedString(localized:` — the catalog key.
        let isLocalizationKey: Bool
    }

    private static func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    /// The Mac app's sources, the shared `LineformCore` package's (which code moved out of
    /// `Lineform/`), and the iPhone app's, which resolves strings from its own catalog.
    private static let sourceRoots = ["Lineform", "Packages/LineformCore/Sources/LineformCore", "LineformiOS"]

    /// How many keys each root's catalog must read back before the scan can be trusted. The
    /// iPhone catalog is young and small; the floor still catches a catalog that reads back empty.
    private static let minimumCatalogKeys: [String: Int] = ["LineformiOS": 5]

    private static func swiftSources() throws -> [Source] {
        let manager = FileManager.default
        var out: [Source] = []
        for path in sourceRoots {
            let root = repoRoot().appendingPathComponent(path)
            guard let walker = manager.enumerator(at: root, includingPropertiesForKeys: nil) else {
                XCTFail("could not enumerate \(root.path)")
                return []
            }
            for case let url as URL in walker where url.pathExtension == "swift" {
                out.append(Source(name: url.lastPathComponent, text: try String(contentsOf: url, encoding: .utf8),
                                  root: path))
            }
        }
        return out.sorted { $0.name < $1.name }
    }

    /// Each source root's own catalog. App code resolves strings from the app catalog and package
    /// code from the package catalog (moved strings live there), so neither may borrow the
    /// other's keys. A key both use is kept in both, and then passes for both.
    private static let catalogPaths: [String: String] = [
        "Lineform": "Lineform/Localizable.xcstrings",
        "Packages/LineformCore/Sources/LineformCore":
            "Packages/LineformCore/Sources/LineformCore/Resources/Localizable.xcstrings",
        "LineformiOS": "LineformiOS/Localizable.xcstrings",
    ]

    private static func catalogKeysByRoot() throws -> [String: Set<String>] {
        var out: [String: Set<String>] = [:]
        for root in sourceRoots {
            let path = try XCTUnwrap(catalogPaths[root], "\(root) has no catalog in catalogPaths")
            let url = repoRoot().appendingPathComponent(path)
            let json = try JSONSerialization.jsonObject(with: try Data(contentsOf: url)) as? [String: Any]
            let strings = json?["strings"] as? [String: Any] ?? [:]
            out[root] = Set(strings.keys)
        }
        return out
    }

    /// A deliberately small Swift lexer: it has to skip comments and multi-line literals, and
    /// it has to know which call a literal sits inside. Regex alone cannot do either — a `//`
    /// inside a URL string and a `Text(cond ? "a" : "b")` both defeat it.
    private static func literals(in source: String) -> [Literal] {
        let chars = Array(source)
        var out: [Literal] = []

        struct Frame { let isCall: Bool; let callee: String?; let isLocalized: Bool }
        struct OpenString {
            let start: Int; var body: String; let depth: Int; var interpolated: Bool; var isLocalizationKey = false
        }

        var frames: [Frame] = []
        var strings: [OpenString] = []
        var declaration: String?
        var lastWords: [String] = []      // trailing identifiers, for `case x = "…"` detection
        var sawEquals = false
        var index = 0

        func identifier(endingAt end: Int) -> String? {
            var i = end - 1
            while i >= 0, chars[i] == " " || chars[i] == "\t" || chars[i] == "\n" { i -= 1 }
            let last = i
            while i >= 0, chars[i].isLetter || chars[i].isNumber || chars[i] == "_" { i -= 1 }
            guard i < last else { return nil }
            let name = String(chars[(i + 1)...last])
            return name.first?.isNumber == true ? nil : name
        }

        func matches(_ text: String, at i: Int) -> Bool {
            let end = i + text.count
            guard end <= chars.count else { return false }
            return String(chars[i..<end]) == text
        }

        while index < chars.count {
            let inString = !strings.isEmpty && frames.count == strings[strings.count - 1].depth
            if inString {
                let c = chars[index]
                if c == "\\" {
                    if index + 1 < chars.count, chars[index + 1] == "(" {
                        strings[strings.count - 1].body += "%@"
                        strings[strings.count - 1].interpolated = true
                        frames.append(Frame(isCall: true, callee: nil, isLocalized: false))
                        index += 2
                        continue
                    }
                    if index + 1 < chars.count {
                        let escape = chars[index + 1]
                        switch escape {
                        case "n": strings[strings.count - 1].body += "\n"
                        case "t": strings[strings.count - 1].body += "\t"
                        case "u":
                            // \u{XXXX}
                            var j = index + 3
                            var hex = ""
                            while j < chars.count, chars[j] != "}" { hex.append(chars[j]); j += 1 }
                            if let scalar = UInt32(hex, radix: 16), let unicode = Unicode.Scalar(scalar) {
                                strings[strings.count - 1].body.append(Character(unicode))
                            }
                            index = j + 1
                            continue
                        default: strings[strings.count - 1].body.append(escape)
                        }
                        index += 2
                        continue
                    }
                }
                if c == "\"" {
                    let open = strings.removeLast()
                    let enclosing = frames.last(where: \.isCall)
                    out.append(Literal(
                        text: open.body,
                        line: source.prefix(open.start).filter { $0 == "\n" }.count + 1,
                        callee: enclosing?.callee,
                        declaration: declaration,
                        isLocalized: frames.contains(where: \.isLocalized),
                        isInterpolated: open.interpolated,
                        isEnumRawValue: lastWords.suffix(2).first == "case" && sawEquals,
                        isLocalizationKey: open.isLocalizationKey
                    ))
                    index += 1
                    continue
                }
                if c == "\n" { strings.removeLast(); index += 1; continue }
                strings[strings.count - 1].body.append(c)
                index += 1
                continue
            }

            let c = chars[index]
            if c == "/", index + 1 < chars.count, chars[index + 1] == "/" {
                while index < chars.count, chars[index] != "\n" { index += 1 }
                continue
            }
            if c == "/", index + 1 < chars.count, chars[index + 1] == "*" {
                var depth = 1
                index += 2
                while index < chars.count, depth > 0 {
                    if matches("/*", at: index) { depth += 1; index += 2 }
                    else if matches("*/", at: index) { depth -= 1; index += 2 }
                    else { index += 1 }
                }
                continue
            }
            if matches("\"\"\"", at: index) {
                index += 3
                while index < chars.count, !matches("\"\"\"", at: index) { index += 1 }
                index = min(index + 3, chars.count)
                continue
            }
            if c == "\"" {
                // The key: directly inside a `String(localized:` frame, right after `localized:`.
                var j = index - 1
                while j >= 0, chars[j] == " " || chars[j] == "\t" || chars[j] == "\n" { j -= 1 }
                let label = "localized:"
                let isKey = frames.last.map { $0.isCall && $0.isLocalized && ($0.callee == "String" || $0.callee == "AttributedString") } == true
                    && j + 1 >= label.count && String(chars[(j + 1 - label.count)...j]) == label
                strings.append(OpenString(start: index, body: "", depth: frames.count, interpolated: false,
                                          isLocalizationKey: isKey))
                index += 1
                continue
            }
            if c == "(" || c == "[" || c == "{" {
                let callee = c == "(" ? identifier(endingAt: index) : nil
                var isLocalized = false
                if c == "(", let callee {
                    if callee == "NSLocalizedString" || callee == "LocalizedStringResource" {
                        isLocalized = true
                    } else if callee == "String" || callee == "AttributedString" {
                        let tail = String(chars[(index + 1)..<min(index + 40, chars.count)])
                        isLocalized = tail.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("localized:")
                    }
                }
                frames.append(Frame(isCall: c == "(", callee: callee, isLocalized: isLocalized))
                index += 1
                continue
            }
            if c == ")" || c == "]" || c == "}" {
                if !frames.isEmpty { frames.removeLast() }
                index += 1
                continue
            }
            if c.isLetter || c == "_" {
                var word = ""
                while index < chars.count, chars[index].isLetter || chars[index].isNumber || chars[index] == "_" {
                    word.append(chars[index]); index += 1
                }
                if word == "let" || word == "var" {
                    if let name = { () -> String? in
                        var j = index
                        while j < chars.count, chars[j] == " " { j += 1 }
                        var n = ""
                        while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" {
                            n.append(chars[j]); j += 1
                        }
                        return n.isEmpty ? nil : n
                    }() {
                        declaration = name
                    }
                }
                lastWords.append(word)
                if lastWords.count > 4 { lastWords.removeFirst() }
                sawEquals = false
                continue
            }
            if c == "=" { sawEquals = true }
            index += 1
        }
        return out
    }

    // MARK: - "Is this display copy?"

    /// Conservative on purpose: it must not need updating for every new identifier string, and
    /// it must not silently drop a real sentence. Anything it rejects is either not a word at
    /// all or is shaped like an identifier.
    ///
    /// **This is a strong default-deny check, not an airtight one.** Known blind spots, so the
    /// next reader knows the shape of what it cannot see rather than trusting a green run:
    ///
    /// * any character outside `alnum` + `` ,.'?!:;&()-/ `` + curly quotes/ellipsis — an em
    ///   dash, a straight `"` or `'`, a stray `%`. A hypothetical: a literal like `"Draft — do
    ///   not ship"` would pass through undetected because the em dash hides it from this filter,
    ///   and the sweep going green would NOT be evidence it was cleared.
    /// * hyphen/slash single tokens (`Auto-Save`), which the identifier-shape rule drops;
    /// * intercapped single words (`AutoFill`), dropped by the PascalCase rule;
    /// * lowercase-initial copy of fewer than three words (`selected`, `iCloud`);
    /// * `"""` multi-line literals, which the lexer skips outright;
    /// * enum `rawValue`s, skipped structurally — correct while the paired `title` is what gets
    ///   drawn, wrong the moment someone draws a `rawValue` directly.
    ///
    /// Widening it is a trade against false positives on the ~500 identifier-shaped literals it
    /// currently filters out; do that deliberately, not reflexively.
    static func isDisplayCopy(_ literal: String) -> Bool {
        var core = literal
        for placeholder in ["%lld", "%ld", "%@", "%d", "%f"] {
            core = core.replacingOccurrences(of: placeholder, with: " ")
        }
        core = core.replacingOccurrences(of: #"%\d+\$"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard core.count >= 2 else { return false }
        guard core.contains(where: { $0.isLowercase && $0.isASCII }) else { return false }

        let allowed = CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: " ,.'?!:;&()-/\n\u{2019}\u{201C}\u{201D}\u{2026}"))
        guard core.unicodeScalars.allSatisfy(allowed.contains) else { return false }

        // `some.dotted.token`, `Some-Hyphenated-File.ttf`, `a/path/component`.
        if core.range(of: #"^[A-Za-z0-9]+([./\-][A-Za-z0-9]+)+$"#, options: .regularExpression) != nil {
            return false
        }
        if !core.contains(" ") {
            guard core.first?.isUppercase == true else { return false }
            // `camelCase` / `PascalCaseIdentifier` — real display words are not spelled that way.
            let isBareWord = core.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil
            if isBareWord, core.dropFirst().contains(where: { $0.isUppercase }) { return false }
        } else if core.first?.isUppercase != true,
                  !core.contains(where: { $0.isUppercase }),
                  core.split(separator: " ").count < 3 {
            return false
        }
        return true
    }
}
