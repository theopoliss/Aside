import SwiftUI
import UIKit

// The system tab bar's width cannot be set, and its selection lens (the glass bubble that lifts
// under the finger and can be dragged between tabs) is not offered to custom views. The one other
// control that has the lens is the segmented control, whose width is ours to choose, so the tabs
// here are a segmented control dressed as a tab bar.
//
// The technique and parts of the code are adapted from FabBar by Ryan Ashcraft
// (https://github.com/ryanashcraft/fabbar), used under the MIT License:
//
// Copyright (c) 2025 Ryan Ashcraft
//
// Permission is hereby granted, free of charge, to any person obtaining a copy of this software
// and associated documentation files (the "Software"), to deal in the Software without
// restriction, including without limitation the rights to use, copy, modify, merge, publish,
// distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
// Software is furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all copies or
// substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
// BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
// NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
// DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

/// The tabs on iOS 26 and later: the system's glass capsule and selection lens, at whatever width
/// the layout gives it.
@available(iOS 26, *)
struct GlassTabStrip: UIViewRepresentable {
    @Binding var selection: AppTab
    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeUIView(context: Context) -> GlassTabStripView {
        let view = GlassTabStripView(control: .make(tabs: AppTab.allCases, selected: selection))
        view.control.addTarget(context.coordinator, action: #selector(Coordinator.selected(_:)), for: .valueChanged)
        return view
    }

    func updateUIView(_ view: GlassTabStripView, context: Context) {
        context.coordinator.selection = $selection
        view.control.show(selection, in: AppTab.allCases)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GlassTabStripView, context: Context) -> CGSize? {
        // Take the space offered. The control's own preferred width is that of a small picker.
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: BottomBar.height))
    }

    final class Coordinator: NSObject {
        var selection: Binding<AppTab>

        init(selection: Binding<AppTab>) {
            self.selection = selection
        }

        @objc func selected(_ control: UISegmentedControl) {
            let tabs = AppTab.allCases
            guard tabs.indices.contains(control.selectedSegmentIndex) else { return }
            selection.wrappedValue = tabs[control.selectedSegmentIndex]
        }
    }
}

/// The glass capsule with the segmented control inside it.
@available(iOS 26, *)
final class GlassTabStripView: UIView {
    let control: TabSegmentedControl
    private let glass: UIVisualEffectView

    init(control: TabSegmentedControl) {
        self.control = control
        let effect = UIGlassEffect()
        effect.isInteractive = true
        glass = UIVisualEffectView(effect: effect)
        super.init(frame: .zero)

        glass.translatesAutoresizingMaskIntoConstraints = false
        control.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        glass.contentView.addSubview(control)

        let inset: CGFloat = 2
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),

            control.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: inset),
            control.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -inset),
            control.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: inset),
            // One point more at the bottom makes up for the control's own padding, so the lens
            // sits centred in the capsule.
            control.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -inset - 1),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.cornerConfiguration = .capsule()
    }
}

/// A segmented control made to behave as a tab bar:
///
/// - Each segment shows an icon over a title. The control's own labels are hidden and a
///   `TabItemView` is placed inside each segment, where the lens can magnify it.
/// - The lens goes to the finger on touch-down, as a tab bar's does. A segmented control on its
///   own only lifts the lens when a drag starts on the selected segment.
/// - The control's grey track is hidden; the glass capsule around it is the bar.
///
/// It reaches into the control's view hierarchy to do this, so it can break in a later iOS. If the
/// segments cannot be found, the icons and titles are laid over the control instead, which loses
/// the magnification and nothing else.
final class TabSegmentedControl: UISegmentedControl {
    private var itemViews: [TabItemView] = []
    /// The selection when the current touch began; nil when the control is not being touched.
    private var indexAtTouchDown: Int?

    static func make(tabs: [AppTab], selected: AppTab) -> TabSegmentedControl {
        // The titles are what VoiceOver reads; they are not shown.
        let control = TabSegmentedControl(items: tabs.map(\.title))
        control.itemViews = tabs.map { TabItemView(title: $0.title, symbol: $0.symbol) }
        control.selectedSegmentIndex = tabs.firstIndex(of: selected) ?? 0
        control.selectedSegmentTintColor = UIColor { traits in
            UIColor.label.resolvedColor(with: traits)
                .withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.15 : 0.08)
        }
        control.accessibilityTraits = .tabBar
        control.showsLargeContentViewer = false
        return control
    }

    /// Moves the selection to `tab` when it was changed from outside. Left alone during a touch,
    /// when the lens is deliberately ahead of the selected tab.
    func show(_ tab: AppTab, in tabs: [AppTab]) {
        guard indexAtTouchDown == nil, let index = tabs.firstIndex(of: tab), selectedSegmentIndex != index else { return }
        selectedSegmentIndex = index
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        // The track and dividers are image views directly inside the control. Before iOS 26 the
        // segments were image views too, so make sure never to hide one of those.
        for subview in subviews where subview is UIImageView && !Self.isSegment(subview) {
            subview.alpha = 0
        }
        hideLabels(in: self)
        placeItemViews()
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        // The control can rebuild its labels during layout.
        hideLabels(in: subview)
    }

    private func hideLabels(in view: UIView) {
        if let label = view as? UILabel {
            label.isHidden = true
        }
        for subview in view.subviews {
            hideLabels(in: subview)
        }
    }

    private func placeItemViews() {
        let segments = segmentViews()
        if segments.count == itemViews.count {
            for (segment, item) in zip(segments, itemViews) {
                if item.superview !== segment {
                    segment.addSubview(item)
                }
                item.bounds.size = item.intrinsicContentSize
                item.center = CGPoint(x: segment.bounds.midX, y: segment.bounds.midY)
            }
        } else if !itemViews.isEmpty {
            let slot = bounds.width / CGFloat(itemViews.count)
            for (index, item) in itemViews.enumerated() {
                if item.superview !== self {
                    addSubview(item)
                }
                item.bounds.size = item.intrinsicContentSize
                item.center = CGPoint(x: slot * (CGFloat(index) + 0.5), y: bounds.midY)
            }
        }
    }

    /// The control's own view for each segment, left to right. They sit a few levels down.
    private func segmentViews() -> [UIView] {
        var found: [UIView] = []
        func search(_ view: UIView) {
            for subview in view.subviews {
                if Self.isSegment(subview) {
                    found.append(subview)
                } else {
                    search(subview)
                }
            }
        }
        search(self)
        return found.sorted { $0.convert($0.bounds, to: self).minX < $1.convert($1.bounds, to: self).minX }
    }

    private static func isSegment(_ view: UIView) -> Bool {
        String(describing: type(of: view)) == "UISegment"
    }

    // MARK: Touches

    /// At accessibility text sizes a long press on a segment shows it enlarged, and moving the
    /// selection under the finger gets in the way of that.
    private var movesLensOnTouchDown: Bool {
        !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    private func segmentIndex(at point: CGPoint) -> Int {
        guard numberOfSegments > 0, bounds.width > 0 else { return 0 }
        let width = bounds.width / CGFloat(numberOfSegments)
        return min(max(Int(point.x / width), 0), numberOfSegments - 1)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if movesLensOnTouchDown, let touch = touches.first {
            indexAtTouchDown = selectedSegmentIndex
            selectedSegmentIndex = segmentIndex(at: touch.location(in: self))
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if indexAtTouchDown != nil, let touch = touches.first {
            let index = segmentIndex(at: touch.location(in: self))
            if selectedSegmentIndex != index {
                selectedSegmentIndex = index
            }
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        // The selection was moved in code as the finger went, which sends no action; say so now.
        if let indexAtTouchDown {
            self.indexAtTouchDown = nil
            if selectedSegmentIndex != indexAtTouchDown {
                sendActions(for: .valueChanged)
            }
        }
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let indexAtTouchDown {
            self.indexAtTouchDown = nil
            selectedSegmentIndex = indexAtTouchDown
        }
        super.touchesCancelled(touches, with: event)
    }
}

/// One tab's icon and title, drawn directly so it stays sharp when the lens magnifies it.
///
/// At accessibility text sizes the system copies a segment's contents into its enlarged preview by
/// archiving them. A copy made that way hides itself, leaving the control's own title to show.
@objc(JournalTabItemView)
final class TabItemView: UIView {
    private var title = ""
    private var symbol = ""

    private let font = UIFont.systemFont(ofSize: 10, weight: .semibold)
    private let iconAreaHeight: CGFloat = 28

    init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (view: Self, _) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) {
        title = coder.decodeObject(of: NSString.self, forKey: "title") as String? ?? ""
        symbol = coder.decodeObject(of: NSString.self, forKey: "symbol") as String? ?? ""
        super.init(coder: coder)
        isHidden = true
    }

    override func encode(with coder: NSCoder) {
        super.encode(with: coder)
        coder.encode(title, forKey: "title")
        coder.encode(symbol, forKey: "symbol")
    }

    /// Tab bars show the filled form of a symbol where it has one.
    private var icon: UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium, scale: .large)
        return UIImage(systemName: symbol + ".fill", withConfiguration: configuration)
            ?? UIImage(systemName: symbol, withConfiguration: configuration)
    }

    override var intrinsicContentSize: CGSize {
        let text = (title as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(max(icon?.size.width ?? 0, text.width)), height: ceil(iconAreaHeight + text.height))
    }

    override func draw(_ rect: CGRect) {
        let color = UIColor.label
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let text = (title as NSString).size(withAttributes: attributes)

        if let icon {
            let origin = CGPoint(x: (bounds.width - icon.size.width) / 2, y: (iconAreaHeight - icon.size.height) / 2 - 1)
            color.setFill()
            icon.withRenderingMode(.alwaysTemplate).draw(in: CGRect(origin: origin, size: icon.size))
        }
        (title as NSString).draw(at: CGPoint(x: (bounds.width - text.width) / 2, y: iconAreaHeight), withAttributes: attributes)
    }
}
