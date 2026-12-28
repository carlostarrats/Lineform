# Custom UI register

Native controls change their look by themselves when Apple redesigns macOS or iOS (for example,
Liquid Glass in macOS 26 and iOS 26). Custom pieces do not. Each piece below either replaces a
native control or surface, or draws something by hand to look native. After a redesign, each one
must be matched to the new look by hand. If we skip one, the app becomes a mix of old and new
looks.

Rules:

- **When you build custom UI that imitates or replaces native UI, add a row here in the same
  change.** Ordinary layouts made from native controls (a `Toggle`, a `Menu`, `NSAlert`, a system
  sheet) do not need a row.
- **After each major OS redesign, walk this whole list.** Compare each piece with the native
  control next to it on the new OS, on both light and dark, with Reduce Transparency and Increase
  Contrast on.
- When a piece goes back to the native control, delete its row.

**Mac and iPhone can differ on purpose (owner, 2026-12-03).** The two apps have different UI and
are used differently, so a detail can be right on one and wrong on the other. Usability decides,
not matching. Examples:

- **Glass:** the iPhone's glass reads well and looks great, so it stays. On the Mac, our custom
  floating surfaces were never native glass: the text showed through and they were hard to read.
  So the Mac's selection toolbar, comment card and AI input/options card are solid.
- **Quote bar:** the iPhone keeps its bar (2.5 pt, 10 pt left of the text). The Mac's is thinner
  (1.5 pt) and centred under the list's `-` in Write and `•` in Read.

A bug reported on one app is fixed on that app only. Never carry it to the other one for parity
without asking.

Swept once on 2026-12-01 (Mac `Lineform/`, iPhone `LineformiOS/`, `Packages/LineformCore`).

## Mac

| Piece | Imitates / replaces | Where | Why custom | Re-check after an OS redesign |
| --- | --- | --- | --- | --- |
| Muse modal (card over a blurred field) | A Settings window, sheets | `Lineform/Editor/EditorChromeAndControls.swift` (`MuseModalChrome`, `MuseModalCard`, `MuseModalScrim`, `MuseModalHeader`, `MuseModalBackdropBlur`, `MuseModalScrollArea`) | One look for every in-window modal (`app-integration.md`) | Card corner, shadow, ✕ button, blur, cursor over the scrim, scroller in a short window |
| Settings | The native `Settings { }` window | `Lineform/App/SettingsView.swift`, `Lineform/App/WorkspaceFoldersSettingsRows.swift` | Matches every other modal in the app (`app-integration.md`) | Row spacing and switches vs. System Settings; uses the Muse modal above |
| Connect Your AI | A sheet or Settings pane | `Lineform/AI/ConnectAIView.swift` | Shown exactly like Settings (owner, 2026-11-12) | Same as the Muse modal |
| ⌘K Jump to File | Spotlight-style palette (no public control) | `Lineform/Editor/QuickOpenPalette.swift`, `museModalLayer` in `Lineform/Editor/EditorContainerView.swift` | No native quick-open control; uses the Muse modal (`search.md`) | Field, result row highlight, card |
| Announcement modal | A sheet | `Lineform/Editor/AnnouncementCard.swift` (`AnnouncementModal`) | Bottom card was easy to miss; matches the iPhone (owner review B) | Muse modal look; button styles |
| Default Markdown app card, floating cards | A native popover or notification | `Lineform/Editor/AnnouncementCard.swift` (`DefaultMarkdownAppCard`, `FloatingCardChrome`, `FloatingCardSurface`) | Floats over the page without recolouring the toolbar | Glass on 26; the pre-26 opaque fill, hairline and shadow |
| Find & Replace card | AppKit's find bar (`NSTextFinder`) | `findReplaceBar` in `Lineform/Editor/EditorContainerView.swift` | A top strip recolours the translucent toolbar (`search.md`) | Card look vs. Safari's ⌘F bar; field style |
| Owned sidebar toggle | `NavigationSplitView`'s automatic toggle | `SidebarToggleReplacement`, `EditorSidebarToggleButton` in `Lineform/Editor/EditorChromeAndControls.swift` | The system one freezes its ink at window creation (`tabs-and-windows.md`) | Glyph, size, position, the tracking separator, the animation |
| Write / Read / Preview switch | `NSSegmentedControl` / segmented `Picker` | `EditorModeSegmentedControl`, `EditorModeControlSurface`, `EditorModeCompactMenu` in `Lineform/Editor/EditorChromeAndControls.swift` | The "liquid bridge" motion and theme colours | Segment size, fills, the pre-26 drawn capsule, motion |
| Document tab bar | Native window tabs | `Lineform/Editor/TabBarView.swift` | Flat capsule tabs on the page colour (`tabs-and-windows.md`) | Capsule shape, close ×, dirty dot vs. Safari/Finder tabs |
| Sidebar tab buttons (Outline / Files / Info / History) | A segmented control or toolbar tabs | `SidebarTabButton` in `Lineform/Outline/OutlineSidebarView.swift` | Theme-threaded ink, one icon column (`files-sidebar.md`) | Icon size and selected state vs. Xcode/Finder inspector tabs |
| Open-folder symbol | An SF Symbol (Apple has none for an open folder) | `Lineform/Resources/Assets.xcassets/folder.open.symbolset`, used in `Lineform/Outline/OutlineSidebarView.swift` | No system open-folder glyph (`files-sidebar.md`) | Match the new `folder` glyph's weight and shape |
| Main-menu icons | Apple's own iconed menus | `Lineform/App/MainMenuIconDecorator.swift` | AppKit items never pass through SwiftUI, so all rows are set in one place (`app-integration.md`) | Apple's symbol choices per item; whether menus still show icons |
| Selection toolbar and comment card | A native popover / text-selection menu | `Lineform/Editor/SelectionToolbar.swift`, `Lineform/Editor/LineformTextView+SelectionToolbar.swift` | One-click formatting and the AI comment over a selection | Surface (solid on every macOS: glass was unreadable over text, owner 2026-12-03), button style, drag grip |
| AI input and options card | A native text field / popover | `AIGlassSurface` in `Lineform/AI/AIConversationView.swift` | Floats over the AI panel | Solid on the Mac (owner, 2026-12-03); glass on the iPhone |
| Quote bar | No native control (Markdown) | `drawMarginBars` in `Lineform/Editor/ChangeMarksDrawing.swift`, `QuoteBarLayout` in `Packages/LineformCore` | Marks a quote (owner, 2026-11-28) | Mac: 1.5 pt, centred under the list marker in Write and Read |
| Highlighter selection | AppKit's selection fill | `Lineform/Editor/HighlighterSelectionDrawing.swift`, `Packages/LineformCore/Sources/LineformCore/Editor/HighlighterSelection.swift` | Calm marker look (system fill made clear) | Selection colour, inactive state, caret colour |
| Read-mode Copy and Reconnect pills | Buttons (drawn as geometry, hit-tested) | `drawCopyPill`, `drawReconnectPill` in `Lineform/Preview/MarkdownPreviewViewRepresentable.swift` | Live inside the text view and scroll with it | Pill fill, stroke, hover |
| Preview link button | A toolbar toggle button | `splitScrollLinkButton` in `Lineform/Editor/EditorContainerView.swift` | Floats over the split | Circle, blue wash, struck-through state |
| Reading Experience panel | The native inspector's surface | `Lineform/ReadingExperience/ReadingExperiencePopover.swift` (`ReadingExperienceInspector`); AI drawer shares the slot (`Lineform/AI/AIDrawer.swift`) | Takes the page colour, own close button | Background, close ✕, header vs. a native inspector |
| First-launch intro | A welcome window / `NSButton` | `Lineform/App/FirstLaunchIntroOverlay.swift` (`FirstLaunchIntroWindow`, `FirstLaunchIntroStartButtonView`) | The intro art sets the button's shape; hand-drawn button | Button focus ring, hover, keyboard and VoiceOver still work |
| First-launch welcome and What's New cards | A sheet | `FirstLaunchWelcomeView` in `Lineform/App/FirstLaunchIntroOverlay.swift`, `Lineform/App/WhatsNewCard.swift` | Same card as the iPhone's steps (owner §32) | Card, dim layer, button styles; the welcome card's points scroll in a short window (`MuseModalScrollArea`) |
| "Saved to Lineform" box | The system "Copied" HUD | `LineformShareMac/ShareViewController.swift`; spec `docs/superpowers/specs/2026-12-01-send-to-lineform-design.md` | No public API for Apple's HUD; built from SF Symbol `checkmark`, system material, system font | Size (one fixed 260 × 140 pt: the share session never resizes it, so the longest failure reason must still fit), corner, material and timing vs. the system HUD |

## iPhone

| Piece | Imitates / replaces | Where | Why custom | Re-check after an OS redesign |
| --- | --- | --- | --- | --- |
| Write / Read / Preview switch | A segmented `Picker` | `LineformiOS/Chrome/ModeSwitch.swift` | The Mac's segmented control, value for value (`iphone-app.md`) | Glass capsule, segment size, pressed state |
| ⋯ button and round corner buttons | Toolbar buttons | `MoreButton`, `WordMenuCornerButton` in `LineformiOS/Menu/WordMenuChrome.swift` | Floating chrome with no bar | Glass, size, glyph weight |
| Back to Files button | A navigation back button | `ResumeMenuButton` in `LineformiOS/Menu/WordMenuChrome.swift` | Reopens the menu where you were; fades after 4 s | Same as the ⋯ button |
| Word menu slide-over | A sheet or navigation stack | `LineformiOS/Menu/WordMenu.swift` (`MenuSlideOver`, `CornerFillets`), `LineformiOS/Menu/WordMenuChrome.swift` (`WordMenuPalette`, rows, buttons) | Page card slides aside over the Mac's wash (owner, 2026-11-26) | Card corners, the wash, row style, primary/secondary pills vs. system lists and buttons |
| Files search card | `.searchable` search bar | `LineformiOS/Menu/FilesSection.swift`, `LineformiOS/Menu/SearchController.swift` | Find & Replace lives in one card (option C) | Field height, fill, scope button |
| Writing bar (floating pill on the keyboard) | Notes' floating keyboard toolbar | `FormatBarAccessoryView`, `SelectionRow` in `LineformiOS/Selection/SelectionRow.swift` | Notes-style pill with per-state items (owner, 2026-12-02); no public API for it | Pill height, side margins, gap above the keyboard, glass, item spacing, pressed dim |
| Format sheet (Aa) rows | Notes' Aa Format sheet | `FormatSheetController` (system sheet, title and ✕ are stock), `FormatPanel` in `LineformiOS/Selection/SelectionRow.swift` | The sheet is stock; only its rows are ours (Markdown styles, no public API) | Heading capsule, pill groups, blue selected pill, leading title label |
| Comment field | A compose sheet | `LineformiOS/Selection/CommentField.swift` | Full-width field at the bottom | Header buttons, field, Send glyph |
| Highlighter selection | UIKit's selection highlight | `LineformiOS/Editor/LineformiOSTextView+Highlighter.swift` | Calm marker look; system highlight view hidden | Selection colour, handles, caret colour |
| AI split | A sheet with detents | `AISplit`, `AISheetView` in `LineformiOS/AI/AISheet.swift` | Page as a top card over a black seam (owner, 2026-11-26) | Grabber, card corners, seam colour, drag feel |
| History bar | A bottom toolbar | `LineformiOS/History/HistoryCard.swift` | The mockup's one-line bar | Surface, round ‹ ›, Done pill |
| Read Aloud pill | A system Now Playing / toolbar control | `LineformiOS/Export/ReadAloudPill.swift` | Sits on the ⋯ button's line | Glass, round buttons |
| Read-mode Copy and Reconnect pills | Buttons | `LineformiOS/Read/ReadOverlayButtons.swift` | Same values as the Mac's pills | Fill, stroke, pressed state |
| Preview link button | A toolbar toggle button | `PreviewLinkButton` in `LineformiOS/Read/PreviewSplit.swift` | Mac's link button in the floating chrome | Glass, blue wash |
| Quiet notice | A system banner / toast (no public API) | `QuietNotice` in `LineformiOS/DocumentScreen.swift` | A calm notice that never blocks typing | Capsule, material, text style |
| First run | An onboarding sheet | `LineformiOS/FirstRun/FirstRunOverlay.swift`, `FirstRunLineView.swift` | The Mac's wordmark writing itself | Buttons, status bar style |
| "Saved to Lineform" box (sits inside Apple's own share-extension sheet; owner chose that, 2026-12-01) | The system "Copied" HUD | `LineformShareiOS/ShareViewController.swift`; spec `docs/superpowers/specs/2026-12-01-send-to-lineform-design.md` | No public API for Apple's HUD; built from SF Symbol `checkmark`, system material, system font, Dynamic Type | Size, corner, material and timing vs. the system HUD |

## Both

| Piece | Imitates / replaces | Where | Why custom | Re-check after an OS redesign |
| --- | --- | --- | --- | --- |
| Front matter summary line (Write) | A collapsed disclosure row | Drawn in `drawBackground`: `Lineform/Editor/LineformTextView+EmbeddedImages.swift` (`drawFrontMatterSummary`), `LineformiOS/Editor/LineformiOSTextView+EmbeddedImages.swift` (`EmbeddedFoldLayoutManager`) | Layout-only fold of text the writer edits in place | Body ink at 0.6, truncation, line height |
| Highlighter selection model | System selection colour | `Packages/LineformCore/Sources/LineformCore/Editor/HighlighterSelection.swift` | One definition for both apps' marker strokes and caret | Colour next to the new system selection and accent |
| Task checkboxes in Read | Native checkboxes | The task-checkbox attachment in `Packages/LineformCore/Sources/LineformCore/Markdown/Rendering/MarkdownPreviewRenderer.swift` (SF Symbols `square` / `checkmark.square.fill`) | Drawn inside rendered text | Symbol shapes vs. the new checkbox look |
