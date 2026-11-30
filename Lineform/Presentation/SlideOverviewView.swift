import AppKit
import LineformCore
import SwiftUI

/// All slides (G, or the control's button): every slide as a small card in a grid of four, the
/// current one marked. Click one to go there. Esc or G closes the grid without ending.
struct SlideOverviewView: View {
    @ObservedObject var model: PresentationModel
    @State private var thumbnails: [Int: NSImage] = [:]
    @State private var thumbnailsKey: String?

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)
    /// The size each slide is drawn at before it shrinks into its card.
    private static let referenceSize = CGSize(width: 1280, height: 800)

    var body: some View {
        let theme = model.theme
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 14) {
                ForEach(0..<model.deck.count, id: \.self) { index in
                    card(index, theme: theme)
                }
            }
            .padding(26)
        }
        .background(Color(nsColor: theme.textColor.withAlphaComponent(0.05)).background(Color(nsColor: theme.backgroundColor)))
        .onAppear { resetIfNeeded() }
        .onChange(of: model.text) { resetIfNeeded() }
    }

    private func card(_ index: Int, theme: Theme) -> some View {
        let isCurrent = index == model.deck.index
        return Button {
            model.go(to: index)
        } label: {
            ZStack {
                Color(nsColor: theme.backgroundColor)
                if let image = thumbnails[index] {
                    Image(nsImage: image).resizable().scaledToFit()
                }
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isCurrent ? Color.accentColor : Color(nsColor: theme.textColor.withAlphaComponent(0.12)),
                                  lineWidth: isCurrent ? 2 : 1)
            )
            .shadow(color: .black.opacity(theme.usesDarkChrome ? 0 : 0.07), radius: 7, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Slide \(index + 1) of \(model.deck.count)"))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .onAppear { drawThumbnail(index) }
    }

    private func resetIfNeeded() {
        let key = model.text
        guard key != thumbnailsKey else { return }
        thumbnailsKey = key
        thumbnails = [:]
    }

    /// Draws slide `index` at the reference size and keeps the picture (only while the grid shows).
    private func drawThumbnail(_ index: Int) {
        guard thumbnails[index] == nil, model.deck.slides.indices.contains(index) else { return }
        let size = Self.referenceSize
        let render = SlideCanvasView.renderer(
            model: model, width: size.width,
            column: size.width * (1 - 2 * SlideRendering.sideMarginFraction(isCompact: false)),
            screen: NSScreen.main
        )
        let rendered = render(index)
        let view = NSTextView(frame: NSRect(origin: .zero, size: size))
        view.drawsBackground = true
        view.backgroundColor = model.theme.backgroundColor
        view.appearance = NSAppearance(named: model.theme.usesDarkChrome ? .darkAqua : .aqua)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textStorage?.setAttributedString(rendered)
        if let layoutManager = view.layoutManager, let container = view.textContainer {
            let side = size.width * SlideRendering.sideMarginFraction(isCompact: false)
            container.containerSize = NSSize(width: size.width - 2 * side, height: .greatestFiniteMagnitude)
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height
            view.textContainerInset = NSSize(width: side, height: max(24, (size.height - used) / 2))
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        thumbnails[index] = image
    }
}
