import LineformCore
import UIKit

/// Pictures in Write (spec `docs/superpowers/specs/2026-11-30-embedded-images-design.md`):
///
/// - **The fold.** Every base64 `data:image` destination (a `[label]: data:…` definition, or the
///   `(…)` of an inline `![alt](data:…)`) is folded into one chip, "image1 · PNG · 84 KB". DISPLAY
///   ONLY: the text storage, the file, undo, Copy and Find keep every character. The layout
///   manager's delegate (`EmbeddedImageFoldLayout`) hides the payload's glyphs (the first one a
///   control glyph as wide as the chip, the rest null), so the line is one line tall, and
///   `EmbeddedImageChipsView` draws the chip over that box, behind the text, for the visible lines.
///   `EmbeddedImageFoldIndex` is kept current from the storage's `willProcessEditing`, line-locally:
///   a 10 MB payload is parsed once, never per keystroke. Glyphs are invalidated only where a fold
///   appeared, went or moved outside the edit.
/// - **The caret.** The fold is one unit: a selection change that lands inside it snaps out
///   (`snapSelectionOutOfEmbeddedFolds`: forward past it, back before it, a range grows over it
///   whole). Backspace just after it, or Delete just before it, removes the fold's `removalRange`
///   (the definition line, or the whole `![…](…)`) as ONE undo step through `applyRuleEdit`.
///   Typing never lands inside.
/// - **The pill.** "Linked ▾" / "Embedded ▾" at the end of an own-line picture's line
///   (`ImageEmbedding.picture(at:in:)`), while the caret is on that line and the editor has focus.
///   One-item menu: Embed in Note (≈ size) / Save as File and Link. The same choice leads the
///   long-press edit menu and is an accessibility custom action on the editor. Embed encodes off
///   main, then lands only if the line is unchanged; Save writes into `images/` through the paste
///   path's coordinated, never-overwriting writer (`writeImage`), with its notice when the folder
///   is not writable. Each is one undo step. The original picture file is never deleted.
extension LineformTextView {
    // MARK: - Setup

    func configureEmbeddedImageFolds() {
        let layout = EmbeddedImageFoldLayout()
        state.embeddedFoldLayout = layout
        layoutManager.delegate = layout
        updateEmbeddedFoldMetrics()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textStorageWillProcessEditingForEmbeddedFolds(_:)),
            name: NSTextStorage.willProcessEditingNotification,
            object: textStorage
        )
    }

    /// The fold index (every chip in the document), for tests and the pill.
    var embeddedImageFolds: EmbeddedImageFoldIndex {
        state.embeddedFoldLayout?.index ?? EmbeddedImageFoldIndex()
    }

    /// The chip's fonts follow the profile's body size; set on every profile change (the base
    /// attributes rewrite then lays the chips out again).
    func updateEmbeddedFoldMetrics() {
        guard let layout = state.embeddedFoldLayout else { return }
        let body = (MarkdownTextStyle.baseAttributes(for: profile)[.font] as? UIFont) ?? UIFont.preferredFont(forTextStyle: .body)
        layout.bodyFont = body
        layout.chipFont = EmbeddedImageChipStyle.chipFont(forBody: body)
        layout.fallbackName = String(localized: "Image")
        layout.emptyLineHeight = MarkdownWriteLayout.emptyLineHeight(profile: profile)
        layout.bodyLineHeight = MarkdownWriteLayout.bodyLineHeight(profile: profile)
        let theme = Theme.theme(for: profile)
        layout.frontMatterInk = theme.readableInk(theme.textColor.withAlphaComponent(0.6), minimumRatio: 4.5)
        setNeedsEmbeddedChipsRedraw()
        setNeedsEmbeddedPillUpdate()
    }

    /// Before the layout manager sees an edit: the index follows it (line-locally), and a fold that
    /// appeared, went or changed OUTSIDE the edited range widens the edit, so its glyphs are made
    /// again (folded or not).
    @objc private func textStorageWillProcessEditingForEmbeddedFolds(_ notification: Notification) {
        let storage = textStorage
        guard storage.editedMask.contains(.editedCharacters), let layout = state.embeddedFoldLayout else { return }
        state.embeddedTextGeneration &+= 1
        let edited = storage.editedRange
        let delta = storage.changeInLength
        guard edited.location != NSNotFound else { return }
        let text = storage.string as NSString
        if let changed = layout.frontMatter.textDidChange(editedRange: edited, changeInLength: delta, text: text),
           changed.length > 0, !(changed.location >= edited.location && NSMaxRange(changed) <= NSMaxRange(edited)) {
            storage.edited(.editedAttributes, range: changed, changeInLength: 0)
        }
        let old = layout.index.folds
        layout.index.apply(editedRange: edited, changeInLength: delta, text: text)
        let new = layout.index.folds
        if old != new || !new.isEmpty {
            setNeedsEmbeddedChipsRedraw()
        }
        if let span = Self.changedFoldSpan(old: old, new: new, edited: edited, changeInLength: delta, textLength: text.length),
           !(span.location >= edited.location && NSMaxRange(span) <= NSMaxRange(edited)) {
            storage.edited(.editedAttributes, range: span, changeInLength: 0)
        }
        setNeedsEmbeddedPillUpdate()
    }

    /// The union (new coordinates) of the folds that differ between `old` (shifted past the edit)
    /// and `new`; nil when none does.
    static func changedFoldSpan(
        old: [EmbeddedImageFold], new: [EmbeddedImageFold], edited: NSRange, changeInLength delta: Int, textLength: Int
    ) -> NSRange? {
        let oldEditEnd = NSMaxRange(edited) - delta
        var shifted: [NSRange] = []
        for fold in old {
            let range = fold.foldRange
            if NSMaxRange(range) <= edited.location {
                shifted.append(range)
            } else if range.location >= oldEditEnd {
                shifted.append(NSRange(location: range.location + delta, length: range.length))
            } else {
                // Overlapped the edit: its remains are somewhere around the edited range.
                let start = min(range.location, edited.location)
                let end = max(NSMaxRange(range) + delta, NSMaxRange(edited))
                shifted.append(NSRange(location: start, length: max(0, end - start)))
            }
        }
        let newRanges = new.map(\.foldRange)
        let differing = shifted.filter { !newRanges.contains($0) } + newRanges.filter { !shifted.contains($0) }
        guard var union = differing.first else { return nil }
        for range in differing.dropFirst() { union = NSUnionRange(union, range) }
        let clamped = NSIntersectionRange(union, NSRange(location: 0, length: textLength))
        return clamped.length > 0 ? clamped : nil
    }

    // MARK: - Front matter (one gray line in Write)

    /// The front matter's fold (`WriteFrontMatterFold`), for tests.
    var frontMatterFold: WriteFrontMatterFold { state.embeddedFoldLayout?.frontMatter ?? WriteFrontMatterFold() }

    /// A new document: its front matter starts folded (call before its text reaches the view).
    func reloadFrontMatterFold(for text: String) {
        _ = state.embeddedFoldLayout?.frontMatter.reload(text: text as NSString)
    }

    /// The caret entered or left the front matter: open or fold it. The app's own caret inside a
    /// folded block (a note opening, a position restore) moves past it instead, so the note opens
    /// folded.
    func updateFrontMatterFoldForSelection(snappingOut: Bool = false) {
        guard let layout = state.embeddedFoldLayout, let block = layout.frontMatter.block else { return }
        let selection = selectedRange
        // The app's caret (a document opening, a position restore) never opens the block: it moves
        // past it. The writer's caret does, and so does a found match the app selects there.
        let appCaret = snappingOut || state.isSettingSelectionProgrammatically && selection.length == 0
        if appCaret, !layout.frontMatter.isOpen, layout.frontMatter.contains(selection: selection) {
            selectProgrammatically(NSRange(location: NSMaxRange(block), length: 0))
            return
        }
        let inside = layout.frontMatter.contains(selection: selection)
        let opening = inside && !layout.frontMatter.isOpen
        guard let changed = layout.frontMatter.setOpen(inside) else { return }
        defer {
            // The writer's caret lands where they will write: the end of the last key line.
            if opening, selection.length == 0, let caret = layout.frontMatter.caretOnOpening(in: textStorage.string as NSString),
               caret != selection.location {
                selectedRange = NSRange(location: caret, length: 0)
            }
        }
        let range = NSIntersectionRange(changed, NSRange(location: 0, length: textStorage.length))
        guard range.length > 0 else { return }
        layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
        layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        setNeedsDisplay()
        // Everything drawn over the text by position moves with the lines below the block.
        setNeedsEmbeddedChipsRedraw()
        setNeedsSpellingUnderlineRedraw()
        setNeedsHistoryWashRedraw()
        setNeedsAIMarkWashRedraw()
        setNeedsHighlighterSelectionRedraw()
        setNeedsChangeMarksRedraw()
        settleContentSizeToLayout()
    }

    // MARK: - The caret

    /// From the delegate's `textViewDidChangeSelection`: a selection inside a fold leaves it.
    func snapSelectionOutOfEmbeddedFolds() {
        defer { state.lastEmbeddedFoldSelection = selectedRange }
        guard !state.isSnappingEmbeddedFoldSelection, markedTextRange == nil else { return }
        let index = embeddedImageFolds
        guard !index.folds.isEmpty else { return }
        let selection = selectedRange
        let previous = state.lastEmbeddedFoldSelection ?? selection
        var start = selection.location
        var end = NSMaxRange(selection)
        func inside(_ fold: EmbeddedImageFold, _ location: Int) -> Bool {
            location > fold.foldRange.location && location < NSMaxRange(fold.foldRange)
        }
        if selection.length == 0 {
            guard let fold = index.fold(containing: start), inside(fold, start) else { return }
            // Moving right (an arrow, a tap after it): past the chip; moving left: before it.
            let forward = previous.location <= fold.foldRange.location
            start = forward ? NSMaxRange(fold.foldRange) : fold.foldRange.location
            end = start
        } else {
            if let fold = index.fold(containing: start), inside(fold, start) { start = fold.foldRange.location }
            if let fold = index.fold(containing: end), inside(fold, end) { end = NSMaxRange(fold.foldRange) }
        }
        let snapped = NSRange(location: start, length: end - start)
        guard snapped != selection else { return }
        state.isSnappingEmbeddedFoldSelection = true
        selectedRange = snapped
        state.isSnappingEmbeddedFoldSelection = false
    }

    /// Decides an edit of `range` against the folds. True when it was handled here (the caller
    /// must not apply it): a deletion that reaches into a fold without covering it whole removes
    /// the fold's `removalRange` as one undo step; any other edit inside a fold is refused.
    @discardableResult
    func handlesEmbeddedFoldEdit(in range: NSRange, replacementText text: String) -> Bool {
        guard markedTextRange == nil else { return false }
        let index = embeddedImageFolds
        guard !index.folds.isEmpty else { return false }
        if range.length == 0 {
            if let fold = index.fold(containing: range.location), range.location > fold.foldRange.location {
                return true
            }
            return false
        }
        for fold in index.folds(intersecting: range) {
            let folded = fold.foldRange
            if range.location <= folded.location, NSMaxRange(range) >= NSMaxRange(folded) { continue }
            if text.isEmpty {
                applyRuleEdit(replacing: fold.removalRange, with: "")
            }
            return true
        }
        return false
    }

    /// Backspace (`deleteBackward`): the character before the caret, or the selection, through
    /// `handlesEmbeddedFoldEdit`. True when it removed a fold.
    func deletesEmbeddedImageFoldBackward() -> Bool {
        guard isEditable, markedTextRange == nil, !embeddedImageFolds.folds.isEmpty else { return false }
        let selection = selectedRange
        let range: NSRange
        if selection.length > 0 {
            range = selection
        } else {
            guard selection.location > 0 else { return false }
            range = (textStorage.string as NSString).rangeOfComposedCharacterSequence(at: selection.location - 1)
        }
        return handlesEmbeddedFoldEdit(in: range, replacementText: "")
    }

    // MARK: - The chips

    func setNeedsEmbeddedChipsRedraw() {
        state.needsEmbeddedChipsRedraw = true
        setNeedsLayout()
    }

    /// From `layoutSubviews`: the chips of the visible lines, when asked or after a scroll.
    func redrawEmbeddedChipsIfNeeded() {
        let origin = bounds.origin
        guard state.needsEmbeddedChipsRedraw || origin != state.embeddedChipsDrawnOrigin else { return }
        state.needsEmbeddedChipsRedraw = false
        state.embeddedChipsDrawnOrigin = origin
        let index = embeddedImageFolds
        guard !index.folds.isEmpty, let layout = state.embeddedFoldLayout else {
            state.embeddedChipsView?.isHidden = true
            return
        }
        let inset = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let visibleRect = bounds.insetBy(dx: 0, dy: -80).offsetBy(dx: -inset.x, dy: -inset.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var chips: [EmbeddedImageChipsView.Chip] = []
        for fold in index.folds(intersecting: NSRange(location: characters.location, length: characters.length + 1)) {
            guard fold.foldRange.location < textStorage.length else { continue }
            let glyph = layoutManager.glyphIndexForCharacter(at: fold.foldRange.location)
            guard glyph < layoutManager.numberOfGlyphs else { continue }
            let box = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = line.minY + layoutManager.location(forGlyphAt: glyph).y
            let height = EmbeddedImageChipStyle.chipHeight(chipFont: layout.chipFont)
            let midY = baseline - layout.bodyFont.xHeight / 2
            let width = min(box.width - EmbeddedImageChipStyle.leadingRoom, EmbeddedImageChipStyle.chipWidth(text: fold.chipText(fallbackName: layout.fallbackName), chipFont: layout.chipFont))
            let rect = CGRect(x: inset.x + box.minX + EmbeddedImageChipStyle.leadingRoom, y: inset.y + midY - height / 2, width: width, height: height)
            chips.append(.init(rect: rect, text: fold.chipText(fallbackName: layout.fallbackName)))
        }
        let view = embeddedChipsView()
        guard !chips.isEmpty else {
            view.isHidden = true
            return
        }
        let theme = Theme.theme(for: profile)
        view.isHidden = false
        view.frame = bounds
        view.update(chips: chips, origin: bounds.origin, style: EmbeddedImageChipStyle(theme: theme), font: layout.chipFont)
    }

    private func embeddedChipsView() -> EmbeddedImageChipsView {
        if let view = state.embeddedChipsView { return view }
        let made = EmbeddedImageChipsView(frame: .zero)
        state.embeddedChipsView = made
        insertSubview(made, at: 0)
        return made
    }

    // MARK: - The picture under the caret

    /// The own-line picture on the caret's line, read once per text generation and line (a
    /// reference-style picture looks its definition up in the whole text).
    func embeddedPictureAtCaret() -> ImageEmbedding.Picture? {
        embeddedPicture(at: selectedRange.location)
    }

    func embeddedPicture(at location: Int) -> ImageEmbedding.Picture? {
        let text = textStorage.string as NSString
        guard location >= 0, location <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: min(location, text.length), length: 0))
        let key = EmbeddedPictureCacheKey(generation: state.embeddedTextGeneration, lineStart: line.location)
        if let cached = state.embeddedPictureCache, cached.key == key { return cached.picture }
        let picture = ImageEmbedding.picture(at: location, in: text)
        state.embeddedPictureCache = (key, picture)
        return picture
    }

    /// The file a linked picture points at, when it is local and exists (nothing is fetched).
    func linkedPictureURL(_ path: String) -> URL? {
        guard case .localFile(let url) = ImageResolver.resolve(path: path, documentDirectory: imageInsertionHost?.imageDocumentDirectory),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// The one choice for `picture`, or nil when there is none (a linked file that is missing).
    /// `title` is the full words (VoiceOver, tests). Menus show `menuTitle` with the size as
    /// `menuSubtitle`: "Embed in Note (≈ 179 KB)" as one title wrapped mid-phrase in the pill's
    /// narrow iPhone menu (owner, 2026-11-30: it must not wrap).
    func embeddedImageChoice(for picture: ImageEmbedding.Picture)
        -> (title: String, menuTitle: String, menuSubtitle: String?, perform: @MainActor () -> Void)? {
        switch picture.state {
        case .linked(let path):
            guard let url = linkedPictureURL(path) else { return nil }
            let plain = String(localized: "Embed in Note")
            guard let size = embedSize(for: url) else {
                return (plain, plain, nil, { [weak self] in self?.embedPictureInNote(picture) })
            }
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
            return (String(localized: "Embed in Note (≈ \(formatted))"), plain, "≈ \(formatted)",
                    { [weak self] in self?.embedPictureInNote(picture) })
        case .embedded:
            let title = String(localized: "Save as File and Link")
            return (title, title, nil, { [weak self] in self?.savePictureAsFileAndLink(picture) })
        }
    }

    private static func menuAction(_ choice: (title: String, menuTitle: String, menuSubtitle: String?, perform: @MainActor () -> Void),
                                   image: UIImage?) -> UIAction {
        let perform = choice.perform
        let action = UIAction(title: choice.menuTitle, image: image) { _ in MainActor.assumeIsolated { perform() } }
        action.subtitle = choice.menuSubtitle
        action.accessibilityLabel = choice.title
        return action
    }

    // MARK: - The pill

    func setNeedsEmbeddedPillUpdate() {
        state.needsEmbeddedPillUpdate = true
        setNeedsLayout()
    }

    /// From `layoutSubviews`: shows, places or hides the pill.
    func updateEmbeddedPillIfNeeded() {
        guard state.needsEmbeddedPillUpdate else { return }
        state.needsEmbeddedPillUpdate = false
        guard isEditable, isFirstResponder, !isAIReviewActive, !isShowingHistoryMode,
              let picture = embeddedPictureAtCaret(),
              NSMaxRange(selectedRange) <= NSMaxRange(picture.lineRange), selectedRange.location >= picture.lineRange.location,
              embeddedImageChoice(for: picture) != nil
        else {
            state.embeddedPill?.isHidden = true
            return
        }
        if case .linked(let path) = picture.state, let url = linkedPictureURL(path) { startEmbedSizeEstimate(for: url) }
        let pill = embeddedPill()
        let theme = Theme.theme(for: profile)
        let isEmbedded: Bool
        if case .embedded = picture.state { isEmbedded = true } else { isEmbedded = false }
        pill.configure(isEmbedded: isEmbedded, style: EmbeddedImageChipStyle(theme: theme))
        pill.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            MainActor.assumeIsolated {
                guard let self, let current = self.embeddedPictureAtCaret(),
                      let choice = self.embeddedImageChoice(for: current) else { return completion([]) }
                completion([Self.menuAction(choice, image: nil)])
            }
        }])
        let size = pill.intrinsicContentSize
        let inset = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let columnWidth = textContainer.size.width
        let lineEnd = max(picture.lineRange.location, NSMaxRange(picture.lineRange) - 1)
        let glyph = layoutManager.glyphIndexForCharacter(at: min(lineEnd, max(0, textStorage.length - 1)))
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let baseline = line.minY + layoutManager.location(forGlyphAt: glyph).y
        let bodyFont = state.embeddedFoldLayout?.bodyFont ?? UIFont.preferredFont(forTextStyle: .body)
        var x = used.maxX + EmbeddedImagePillButton.leadingGap
        var y = baseline - bodyFont.xHeight / 2 - size.height / 2
        if x + size.width > columnWidth {
            // No room at the line's end: just under it, right-aligned in the column (an overlay).
            x = columnWidth - size.width
            y = used.maxY + 2
        }
        pill.frame = CGRect(x: inset.x + x, y: inset.y + y, width: size.width, height: size.height)
        pill.isHidden = false
        bringSubviewToFront(pill)
    }

    private func embeddedPill() -> EmbeddedImagePillButton {
        if let pill = state.embeddedPill { return pill }
        let made = EmbeddedImagePillButton(frame: .zero)
        state.embeddedPill = made
        addSubview(made)
        return made
    }

    /// The editor's VoiceOver action for the picture at the caret.
    func embeddedImageAccessibilityActions() -> [UIAccessibilityCustomAction] {
        guard isEditable, !isAIReviewActive, !isShowingHistoryMode,
              let picture = embeddedPictureAtCaret(), let choice = embeddedImageChoice(for: picture) else { return [] }
        let perform = choice.perform
        return [UIAccessibilityCustomAction(name: choice.title) { _ in
            MainActor.assumeIsolated { perform() }
            return true
        }]
    }

    /// The long-press menu's item for the picture on `range`'s line.
    func embeddedImageMenuElement(for range: NSRange) -> UIMenuElement? {
        guard isEditable, !isAIReviewActive, !isShowingHistoryMode,
              let picture = embeddedPicture(at: range.location), let choice = embeddedImageChoice(for: picture) else { return nil }
        return Self.menuAction(choice, image: UIImage(systemName: picture.isEmbedded ? "doc.badge.plus" : "photo"))
    }

    // MARK: - Embed in Note

    private func embedSizeKey(for url: URL) -> String? {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return nil }
        return "\(url.path)|\(date.timeIntervalSinceReferenceDate)"
    }

    /// What the note grows by (the data URI's length), once the background estimate is in.
    func embedSize(for url: URL) -> Int? {
        guard let key = embedSizeKey(for: url) else { return nil }
        return state.embedSizeCache[key]
    }

    /// Starts the background encode that sizes "Embed in Note (≈ …)", once per file version.
    func startEmbedSizeEstimate(for url: URL) {
        guard let key = embedSizeKey(for: url), state.embedSizeCache[key] == nil,
              !state.embedSizeInFlight.contains(key) else { return }
        state.embedSizeInFlight.insert(key)
        Task { [weak self] in
            let size = await Task.detached(priority: .utility) {
                ImageEmbedEncoder.encodeForEmbedding(fileAt: url)?.dataURI.utf8.count
            }.value
            guard let self else { return }
            self.state.embedSizeInFlight.remove(key)
            if let size { self.state.embedSizeCache[key] = size }
        }
    }

    /// Encodes the linked picture off main, then rewrites the line as `![alt](data:…)` in one
    /// undo step, only if the line still holds the picture it started from.
    func embedPictureInNote(_ picture: ImageEmbedding.Picture) {
        guard case .linked(let path) = picture.state, let url = linkedPictureURL(path), isEditable else { return }
        let previous = state.embeddedImageTask
        state.embeddedImageTask = Task { [weak self] in
            await previous?.value
            let encoded = await Task.detached(priority: .userInitiated) {
                ImageEmbedEncoder.encodeForEmbedding(fileAt: url)
            }.value
            guard let self, let encoded else { return }
            if let key = self.embedSizeKey(for: url) { self.state.embedSizeCache[key] = encoded.dataURI.utf8.count }
            let dataURI = encoded.dataURI
            _ = self.applyPictureEdits(for: picture) { fresh, text in
                ImageEmbedding.embedEdits(for: fresh, dataURI: dataURI, in: text)
            }
        }
    }

    // MARK: - Save as File and Link

    /// Writes the embedded bytes into `images/` beside the document (the paste path's writer and
    /// rules), then links the picture to that file in one undo step.
    func savePictureAsFileAndLink(_ picture: ImageEmbedding.Picture) {
        guard case .embedded(let data) = picture.state, isEditable, !refusesEditForAI(),
              let host = imageInsertionHost else { return }
        let identity = host.imageInsertionDocumentIdentity
        let name = [picture.alt, picture.referenceLabel ?? ""]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? Self.pastedImageBaseName
        let previous = state.embeddedImageTask
        state.embeddedImageTask = Task { [weak self] in
            await previous?.value
            guard let folder = await host.folderForInsertedImage() else { return }
            let imagesFolder = folder.appendingPathComponent("images", isDirectory: true)
            let createdFolder = FileManager.default.fileExists(atPath: imagesFolder.path) ? nil : imagesFolder
            let bytes = await Task.detached(priority: .userInitiated) { ImageEmbedEncoder.fileBytes(for: data) }.value
            guard let bytes, let self else { return }
            guard let written = await Self.writeImage(
                bytes, imagesFolderNextTo: folder, preferredName: name, ext: data.format.fileExtension
            ) else {
                if host.imageInsertionDocumentIdentity == identity { host.imageCouldNotBeSaved() }
                return
            }
            let link = ImageLinkRewrite.markdownDestination(for: written.link)
            let files = LinkedImageFiles(files: [written.url], createdFolder: createdFolder)
            guard host.imageInsertionDocumentIdentity == identity,
                  self.applyPictureEdits(for: picture, writing: files, edits: { fresh, text in ImageEmbedding.linkEdits(for: fresh, path: link, in: text) })
            else {
                // Nothing changed in the note: no orphan file is left behind.
                files.discard()
                return
            }
            await host.imageLinkInserted()
        }
    }

    /// Applies `edits` (sorted last-first) as ONE undo step, when the picture's line is exactly
    /// as it was read. The caret ends at the end of the picture's line.
    @discardableResult
    func applyPictureEdits(
        for picture: ImageEmbedding.Picture,
        writing files: LinkedImageFiles? = nil,
        edits makeEdits: (ImageEmbedding.Picture, NSString) -> [ImageEmbedding.Edit]
    ) -> Bool {
        guard isEditable, markedTextRange == nil, !refusesEditForAI() else { return false }
        let text = textStorage.string as NSString
        guard ImageEmbedding.isCurrent(picture, in: text),
              let fresh = ImageEmbedding.picture(at: picture.lineRange.location, in: text), fresh == picture else { return false }
        let edits = makeEdits(fresh, text)
        guard !edits.isEmpty else { return false }
        let manager = undoManager
        manager?.beginUndoGrouping()
        var applied = false
        var lineStart = picture.lineRange.location
        for edit in edits {
            if applyRuleEdit(replacing: edit.range, with: edit.replacement, revealsSelection: false) {
                applied = true
                if NSMaxRange(edit.range) <= lineStart {
                    lineStart += (edit.replacement as NSString).length - edit.range.length
                }
            }
        }
        // The written file goes with the text edit: one Undo takes both away.
        if applied, let files, let manager { files.registerUndo(with: manager) }
        manager?.endUndoGrouping()
        guard applied else { return false }
        let now = textStorage.string as NSString
        var end = lineStart
        while end < now.length, now.character(at: end) != 0x0A, now.character(at: end) != 0x0D { end += 1 }
        selectedRange = NSRange(location: end, length: 0)
        setNeedsEmbeddedPillUpdate()
        return true
    }
}

extension ImageEmbedding.Picture {
    var isEmbedded: Bool {
        if case .embedded = state { return true }
        return false
    }
}

struct EmbeddedPictureCacheKey: Equatable {
    let generation: Int
    let lineStart: Int
}

// MARK: - Layout manager delegate

/// The fold's glyph work. A plain object (not the text view) so TextKit can call it from any
/// context; the editor reads and writes it on the main thread only.
final class EmbeddedImageFoldLayout: NSObject, NSLayoutManagerDelegate, @unchecked Sendable {
    var index = EmbeddedImageFoldIndex() {
        didSet { lastFoldRange = nil }
    }
    /// The last fold range a layout callback hit: TextKit asks about a payload's glyphs in order,
    /// millions of times for a big picture, so most asks land in the same fold.
    private var lastFoldRange: NSRange?

    func cachedFoldRange(containing location: Int) -> NSRange? {
        if let last = lastFoldRange, NSLocationInRange(location, last) { return last }
        let range = index.foldRange(containing: location)
        if range != nil { lastFoldRange = range }
        return range
    }
    var bodyFont = UIFont.systemFont(ofSize: 17)
    /// Styled Write's empty lines (`MarkdownWriteLayout.emptyLineHeight`), set here at layout
    /// time rather than as a paragraph style in the text: a style per empty line split 1 MB of
    /// Japanese into thousands of pieces and made the system's font fallback 100× slower
    /// (Read → Write 13 ms → 1.3 s, measured 2026-12-26). nil leaves empty lines alone.
    var emptyLineHeight: CGFloat?
    var chipFont = UIFont.systemFont(ofSize: 13, weight: .medium)
    var fallbackName = String(localized: "Image")
    /// The front matter's one-line fold (`WriteFrontMatterFold`), its line's height and its ink.
    var frontMatter = WriteFrontMatterFold()
    var bodyLineHeight: CGFloat = 22
    var frontMatterInk = UIColor.secondaryLabel
    /// Where each fold's chip row was laid out (keyed by the fold's start), so the payload's
    /// later line fragments can sit on that same row. Written while laying out the chip's
    /// fragment, which always comes first in its paragraph.
    private var chipRows: [Int: (row: CGRect, chipEnd: CGFloat)] = [:]

    /// A payload's null glyphs all on ONE line fragment cost the typesetter quadratic time (a
    /// 6 MB picture took 14 s to open and 0.5 s a keystroke). A payload longer than this is made
    /// of zero-width whitespace control glyphs cut into fragments of this many glyphs by hidden line
    /// breaks, all laid on the chip's row; `EmbeddedFoldLayoutManager` never draws them.
    static let payloadChunk = 2048

    /// Whether the fold's character at `character` (not its start) is a hidden line break.
    static func isPayloadBreak(_ character: Int, in fold: NSRange) -> Bool {
        guard fold.length > payloadChunk, character > fold.location else { return false }
        return (character - fold.location) % payloadChunk == 0 || character == NSMaxRange(fold) - 1
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: UIFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        let count = glyphRange.length
        guard count > 0 else { return 0 }
        let first = charIndexes[0]
        let last = charIndexes[count - 1]
        let frontMatterBatch = frontMatter.folded.map { first < NSMaxRange($0) } ?? false
        let hits = index.folds.isEmpty ? [] : index.folds(intersecting: NSRange(location: first, length: last - first + 1))
        guard frontMatterBatch || !hits.isEmpty else { return 0 }
        // One glyph per character, as TextKit requires (handing back fewer glyphs makes the layout
        // manager call again for every remaining character: quadratic on a big picture). The
        // chip's glyph is a control glyph; a small payload's other glyphs are null, a big one's
        // (see `payloadChunk`) zero-width whitespace control glyphs and hidden line breaks. The folds are
        // walked once, in order. The folded front matter first: null glyphs for all but its line
        // endings; a batch reaching past it goes on through the picture rules.
        var newProperties = Array(UnsafeBufferPointer(start: props, count: count))
        var changed = false
        if frontMatterBatch, let storage = layoutManager.textStorage {
            changed = newProperties.withUnsafeMutableBufferPointer { buffer in
                frontMatter.nullGlyphProperties(buffer.baseAddress!, characterIndexes: charIndexes, count: count, text: storage.string as NSString)
            }
        }
        var hit = 0
        for i in 0..<count {
            let character = charIndexes[i]
            while hit < hits.count, NSMaxRange(hits[hit].foldRange) <= character { hit += 1 }
            guard hit < hits.count, NSLocationInRange(character, hits[hit].foldRange) else { continue }
            let fold = hits[hit].foldRange
            changed = true
            newProperties[i] = character == fold.location || fold.length > Self.payloadChunk ? .controlCharacter : .null
        }
        guard changed else { return 0 }
        layoutManager.setGlyphs(glyphs, properties: newProperties, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        return count
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt charIndex: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        if let fold = cachedFoldRange(containing: charIndex) {
            if fold.location == charIndex { return .whitespace }
            // A big payload's other glyphs are whitespace with a ZERO-width box (below), not
            // `.zeroAdvancement`, which still advances ~0.5 pt a glyph: the text after an inline
            // picture landed ~0.5 pt × the last chunk right of the chip (same on the Mac).
            return Self.isPayloadBreak(charIndex, in: fold) ? .lineBreak : .whitespace
        }
        return action
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        boundingBoxForControlGlyphAt glyphIndex: Int,
        for textContainer: NSTextContainer,
        proposedLineFragment proposedRect: CGRect,
        glyphPosition: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        // Range first: this runs for every hidden glyph, and only the chip's needs the fold.
        guard cachedFoldRange(containing: charIndex)?.location == charIndex,
              let fold = index.fold(containing: charIndex) else {
            // A big payload's hidden whitespace glyphs (and anything else): no width at all.
            return CGRect(origin: glyphPosition, size: .zero)
        }
        let width = EmbeddedImageChipStyle.leadingRoom
            + EmbeddedImageChipStyle.chipWidth(text: fold.chipText(fallbackName: fallbackName), chipFont: chipFont)
            + EmbeddedImageChipStyle.trailingRoom
        // Never wider than a whole line: a chip that does not fit after `[label]: ` wraps to the
        // next line on its own.
        let fitted = proposedRect.width > 0 ? min(width, proposedRect.width) : width
        if fold.foldRange.length > Self.payloadChunk {
            chipRows[charIndex] = (proposedRect, proposedRect.minX + glyphPosition.x + fitted)
        }
        return CGRect(x: glyphPosition.x, y: glyphPosition.y, width: fitted, height: bodyFont.lineHeight)
    }

    /// A big payload's later fragments (see `payloadChunk`) go on the chip's row with nothing
    /// used, and the fragment after the payload continues right after the chip, so the line
    /// stays one line tall and the caret after the fold sits beside the chip.
    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<CGRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<CGRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        if frontMatter.collapse(layoutManager, glyphRange: glyphRange, bodyLineHeight: bodyLineHeight,
                                rect: lineFragmentRect, used: lineFragmentUsedRect, baseline: baselineOffset) {
            return true
        }
        if let height = emptyLineHeight, WriteEmptyLineLayout.shrink(layoutManager, glyphRange: glyphRange, to: height,
                                                                rect: lineFragmentRect, used: lineFragmentUsedRect, baseline: baselineOffset) {
            return true
        }
        guard glyphRange.length > 0, !chipRows.isEmpty else { return false }
        let character = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        // The chip's own fragment: remember its final row.
        let lastCharacter = layoutManager.characterIndexForGlyph(at: NSMaxRange(glyphRange) - 1)
        for start in chipRows.keys where start >= character && start <= lastCharacter {
            chipRows[start]?.row = lineFragmentRect.pointee
        }
        // The fold this fragment continues: one containing its first character (not at its
        // start), or one ending right before it.
        let fold: NSRange
        if let containing = index.fold(containing: character)?.foldRange, containing.location < character {
            fold = containing
        } else if character > 0, let before = index.fold(containing: character - 1)?.foldRange, NSMaxRange(before) == character {
            fold = before
        } else {
            return false
        }
        guard fold.length > Self.payloadChunk, let chip = chipRows[fold.location] else { return false }
        // A fragment that reaches past the fold (TextKit keeps what follows the last hidden break
        // in the same fragment) is the continuation: its hidden glyphs have no advance, so its
        // text and the caret start right after the chip.
        if lastCharacter < NSMaxRange(fold) {
            lineFragmentRect.pointee = chip.row
            lineFragmentUsedRect.pointee = CGRect(x: chip.chipEnd, y: chip.row.minY, width: 0, height: chip.row.height)
        } else {
            let used = lineFragmentUsedRect.pointee
            lineFragmentRect.pointee = CGRect(x: chip.chipEnd, y: chip.row.minY,
                                              width: max(1, chip.row.maxX - chip.chipEnd), height: chip.row.height)
            lineFragmentUsedRect.pointee = CGRect(x: chip.chipEnd, y: chip.row.minY, width: used.width, height: chip.row.height)
        }
        return true
    }
}

// MARK: - Drawing

/// The editor's layout manager: draws everything except a big payload's hidden glyphs (see
/// `EmbeddedImageFoldLayout.payloadChunk`), which sit on the chip's row between the chip and the
/// rest of the document in glyph order, so every redraw of that row would walk them all.
final class EmbeddedFoldLayoutManager: NSLayoutManager {
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        for part in visibleParts(of: glyphsToShow) { super.drawGlyphs(forGlyphRange: part, at: origin) }
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        for part in visibleParts(of: glyphsToShow) { super.drawBackground(forGlyphRange: part, at: origin) }
        drawFrontMatterSummary(in: glyphsToShow, at: origin)
    }

    /// The folded front matter's gray line, on its first line (layout only; the text is untouched).
    private func drawFrontMatterSummary(in glyphsToShow: NSRange, at origin: CGPoint) {
        guard let layout = delegate as? EmbeddedImageFoldLayout, let folded = layout.frontMatter.folded,
              folded.length > 0, NSMaxRange(folded) <= (textStorage?.length ?? 0) else { return }
        let glyph = glyphIndexForCharacter(at: folded.location)
        guard NSLocationInRange(glyph, glyphsToShow) || glyph == glyphsToShow.location else { return }
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard line.height > 0 else { return }
        let font = layout.bodyFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: layout.frontMatterInk, .paragraphStyle: paragraph]
        let height = font.lineHeight
        let box = CGRect(x: origin.x + line.minX + (textContainers.first?.lineFragmentPadding ?? 0),
                         y: origin.y + line.minY + max(0, (line.height - height) / 2),
                         width: max(0, line.width - 2 * (textContainers.first?.lineFragmentPadding ?? 0)), height: height)
        (layout.frontMatter.summary as NSString).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                                     attributes: attributes, context: nil)
    }

    /// `range` minus the hidden glyphs (all but the chip's) of every big fold in it.
    func visibleParts(of range: NSRange) -> [NSRange] {
        guard range.length > 0, let layout = delegate as? EmbeddedImageFoldLayout, !layout.index.folds.isEmpty else { return [range] }
        let characters = characterRange(forGlyphRange: range, actualGlyphRange: nil)
        var parts: [NSRange] = []
        var start = range.location
        for fold in layout.index.folds(intersecting: characters) where fold.foldRange.length > EmbeddedImageFoldLayout.payloadChunk {
            let hidden = NSRange(location: fold.foldRange.location + 1, length: fold.foldRange.length - 1)
            let glyphs = glyphRange(forCharacterRange: hidden, actualCharacterRange: nil)
            let cut = NSIntersectionRange(glyphs, NSRange(location: start, length: NSMaxRange(range) - start))
            guard cut.length > 0 else { continue }
            if cut.location > start { parts.append(NSRange(location: start, length: cut.location - start)) }
            start = NSMaxRange(cut)
        }
        if start < NSMaxRange(range) { parts.append(NSRange(location: start, length: NSMaxRange(range) - start)) }
        return parts
    }
}

/// The chip's and pill's look (mockup `embedded-images.html`): a capsule with a faint fill of the
/// page's ink, a hairline border, and secondary ink made AA on the page (`Theme.readableInk`).
struct EmbeddedImageChipStyle {
    let ink: UIColor
    let fill: UIColor
    let border: UIColor

    /// Horizontal padding: 7 pt before the glyph, 9 pt after the text; 5 pt between them.
    static let leadingPadding: CGFloat = 7
    static let trailingPadding: CGFloat = 9
    static let iconGap: CGFloat = 5
    static let verticalPadding: CGFloat = 3
    /// Room before and after the chip so the caret beside it is never drawn on its border.
    static let leadingRoom: CGFloat = 3
    static let trailingRoom: CGFloat = 3

    init(theme: Theme) {
        ink = theme.readableInk(theme.textColor.withAlphaComponent(0.72), minimumRatio: 4.5)
        fill = theme.textColor.withAlphaComponent(0.06)
        border = theme.textColor.withAlphaComponent(0.16)
    }

    static func chipFont(forBody body: UIFont) -> UIFont {
        UIFont.systemFont(ofSize: max(11, (body.pointSize * 0.8).rounded()), weight: .medium)
    }

    static func iconSize(chipFont: UIFont) -> CGFloat { (chipFont.pointSize + 1).rounded() }

    static func chipHeight(chipFont: UIFont) -> CGFloat {
        ceil(max(chipFont.lineHeight, iconSize(chipFont: chipFont)) + verticalPadding * 2)
    }

    static func chipWidth(text: String, chipFont: UIFont) -> CGFloat {
        let textWidth = (text as NSString).size(withAttributes: [.font: chipFont]).width
        return ceil(leadingPadding + iconSize(chipFont: chipFont) + iconGap + textWidth + trailingPadding)
    }
}

/// Draws the visible chips, behind the text; never hit-tested or read by VoiceOver (the text
/// itself is what VoiceOver reads).
final class EmbeddedImageChipsView: UIView {
    struct Chip: Equatable {
        let rect: CGRect
        let text: String
    }

    private var chips: [Chip] = []
    private var origin: CGPoint = .zero
    private var style: EmbeddedImageChipStyle?
    private var font = UIFont.systemFont(ofSize: 12, weight: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    var drawnChips: [Chip] { chips }

    func update(chips: [Chip], origin: CGPoint, style: EmbeddedImageChipStyle, font: UIFont) {
        self.chips = chips
        self.origin = origin
        self.style = style
        self.font = font
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let style else { return }
        let iconSide = EmbeddedImageChipStyle.iconSize(chipFont: font)
        let icon = UIImage(systemName: "photo", withConfiguration: UIImage.SymbolConfiguration(pointSize: iconSide * 0.82, weight: .medium))?
            .withTintColor(style.ink, renderingMode: .alwaysOriginal)
        for chip in chips {
            let box = chip.rect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: 0.5, dy: 0.5)
            let path = UIBezierPath(roundedRect: box, cornerRadius: box.height / 2)
            style.fill.setFill()
            path.fill()
            style.border.setStroke()
            path.lineWidth = 1
            path.stroke()
            var x = box.minX + EmbeddedImageChipStyle.leadingPadding
            if let icon {
                let size = icon.size
                icon.draw(in: CGRect(x: x + (iconSide - size.width) / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
            }
            x += iconSide + EmbeddedImageChipStyle.iconGap
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.ink]
            let textHeight = font.lineHeight
            let available = max(0, box.maxX - EmbeddedImageChipStyle.trailingPadding + 2 - x)
            (chip.text as NSString).draw(
                with: CGRect(x: x, y: box.midY - textHeight / 2, width: available, height: textHeight),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: attributes, context: nil
            )
        }
    }
}

/// "Linked ▾" / "Embedded ▾": a small capsule in the chip's look whose tap opens the one-item menu.
/// Its target is at least 44 pt tall.
final class EmbeddedImagePillButton: UIButton {
    static let leadingGap: CGFloat = 6
    private var isEmbeddedPicture: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsMenuAsPrimaryAction = true
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    func configure(isEmbedded: Bool, style: EmbeddedImageChipStyle) {
        isEmbeddedPicture = isEmbedded
        let font = UIFont.systemFont(ofSize: 12, weight: .medium)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: isEmbedded ? "photo" : "link",
                                      withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .medium))
        configuration.imagePadding = 4
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 9, bottom: 4, trailing: 9)
        let title = isEmbedded ? String(localized: "Embedded") : String(localized: "Linked")
        configuration.attributedTitle = AttributedString(title + " ▾", attributes: AttributeContainer([.font: font]))
        configuration.baseForegroundColor = style.ink
        configuration.background.backgroundColor = style.fill
        configuration.background.strokeColor = style.border
        configuration.background.strokeWidth = 1
        configuration.cornerStyle = .capsule
        self.configuration = configuration
        accessibilityLabel = title
    }

    /// A 44 pt tall target around the small capsule.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let extra = max(0, (44 - bounds.height) / 2)
        return bounds.insetBy(dx: -4, dy: -extra).contains(point)
    }
}
