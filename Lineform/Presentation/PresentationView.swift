import AppKit
import LineformCore
import SwiftUI

/// The presentation's content (the mockup's Mac full screen): the slide on the page colour, the
/// floating control (← · All slides · → · End) at the bottom centre and the count ("3 / 8") at the
/// bottom right, both fading after 2 s; G or All slides lays every slide out as a grid.
struct PresentationView: View {
    @ObservedObject var model: PresentationModel
    var onEnd: () -> Void

    var body: some View {
        let theme = model.theme
        ZStack {
            Color(nsColor: theme.backgroundColor)
            SlideCanvas(model: model)
            VStack {
                Spacer()
                ZStack(alignment: .bottom) {
                    PresentationControls(model: model, theme: theme, onEnd: onEnd)
                    HStack {
                        Spacer()
                        Text(verbatim: "\(model.deck.index + 1) / \(model.deck.count)")
                            .font(.system(size: 13))
                            .foregroundStyle(Color(nsColor: theme.readableInk(theme.textColor.withAlphaComponent(0.6))))
                            .padding(.trailing, 22)
                            .padding(.bottom, 16)
                            .accessibilityLabel(model.positionLabel)
                    }
                }
            }
            .opacity(model.controlsVisible ? 1 : 0)
            .animation(.easeInOut(duration: 0.4), value: model.controlsVisible)
            if model.isShowingOverview {
                SlideOverviewView(model: model)
            }
        }
        .ignoresSafeArea()
    }
}

/// ← · All slides · → · End, on a soft capsule. Real buttons with labels, for VoiceOver.
private struct PresentationControls: View {
    @ObservedObject var model: PresentationModel
    var theme: Theme
    var onEnd: () -> Void

    var body: some View {
        let ink = Color(nsColor: theme.textColor)
        let soft = Color(nsColor: theme.textColor.withAlphaComponent(0.06))
        HStack(spacing: 6) {
            control("←", label: String(localized: "Previous Slide")) { model.move(by: -1) }
            control(String(localized: "All slides"), label: nil) { model.toggleOverview() }
            control("→", label: String(localized: "Next Slide")) { model.move(by: 1) }
            control(String(localized: "End"), label: nil) { onEnd() }
        }
        .padding(4)
        .background(Capsule().fill(soft))
        .foregroundStyle(ink)
        .padding(.bottom, 18)
    }

    private func control(_ title: String, label: String?, action: @escaping () -> Void) -> some View {
        Button(action: { action(); model.wake() }) {
            Text(verbatim: title)
                .font(.system(size: 14))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
    }
}

/// The slide: a read-only text view drawn by Read's renderer, vertically centred when it fits and
/// scrolling from its top when it does not. A click on its left third goes back; anywhere else
/// goes forward.
private struct SlideCanvas: NSViewRepresentable {
    @ObservedObject var model: PresentationModel

    func makeNSView(context: Context) -> SlideCanvasView {
        SlideCanvasView()
    }

    func updateNSView(_ view: SlideCanvasView, context: Context) {
        view.model = model
        view.renderIfNeeded()
    }
}

final class SlideCanvasView: NSScrollView {
    weak var model: PresentationModel?
    private let textView = SlideClickTextView()
    private let cache = SlideRenderCache()
    private var shown: (SlideRenderCache.Key, Int)?

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        borderType = .noBorder
        textView.isEditable = false
        textView.isSelectable = false
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.setAccessibilityRole(.staticText)
        textView.onClick = { [weak self] point in self?.clicked(at: point) }
        documentView = textView
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        renderIfNeeded()
        centre()
    }

    private var sideInset: CGFloat { SlideRendering.sideMarginFraction(isCompact: false) * bounds.width }

    func renderIfNeeded() {
        guard let model, bounds.width > 0, model.deck.current != nil else { return }
        let key = SlideRenderCache.Key(text: model.text, profile: model.profile, width: bounds.width,
                                       documentDirectory: model.documentDirectory)
        let index = model.deck.index
        if let shown, shown.0 == key, shown.1 == index { return }
        let render = Self.renderer(model: model, width: bounds.width, column: bounds.width - 2 * sideInset,
                                   screen: window?.screen)
        let rendered = cache.slide(at: index, key: key, render: render)
        shown = (key, index)
        textView.textStorage?.setAttributedString(rendered)
        textView.scroll(.zero)
        centre()
        DispatchQueue.main.async { [cache] in
            cache.prefetch(around: index, count: model.deck.count, key: key, render: render)
        }
    }

    /// Renders slide `i` of `model`'s deck for a slide area `width` wide.
    static func renderer(model: PresentationModel, width: CGFloat, column: CGFloat, screen: NSScreen?) -> (Int) -> NSAttributedString {
        let deck = model.deck
        let text = model.text
        let metrics = RenderDisplayMetrics(
            scale: screen?.backingScaleFactor ?? RenderDisplayMetrics.current.scale,
            visibleViewportHeight: screen?.frame.height ?? RenderDisplayMetrics.current.visibleViewportHeight
        )
        return { [profile = model.profile, directory = model.documentDirectory, providers = model.providers] i in
            SlideRendering.render(deck.slides[i], in: text, profile: profile, areaWidth: width,
                                  columnWidth: max(1, column), providers: providers,
                                  documentDirectory: directory, displayMetrics: metrics)
        }
    }

    /// Centred when it fits; from its top when it does not (room kept for the controls).
    private func centre() {
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer,
              bounds.height > 0 else { return }
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container).height
        let minimum: CGFloat = 48
        let top = max(minimum, (bounds.height - used) / 2)
        let inset = NSSize(width: sideInset, height: top)
        if textView.textContainerInset != inset { textView.textContainerInset = inset }
        textView.frame.size.width = contentSize.width
        textView.sizeToFit()
    }

    private func clicked(at point: NSPoint) {
        let x = convert(point, from: textView).x
        model?.move(by: x < bounds.width / 3 ? -1 : 1)
        model?.wake()
    }
}

/// The slide text view: clicks move the slides (it is not selectable, so a click has no other use).
final class SlideClickTextView: NSTextView {
    var onClick: ((NSPoint) -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?(convert(event.locationInWindow, from: nil))
    }

    override var acceptsFirstResponder: Bool { false }
}
