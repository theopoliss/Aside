import SwiftUI

/// Slide only the content of the cell to reveal Delete.
struct JournalEntryRow: View {
    let entry: Entry
    @Binding var revealedID: UUID?
    let open: () -> Void
    let requestDelete: () -> Void

    @Environment(\.layoutDirection) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGFloat = 0
    @State private var width: CGFloat = 0

    private let reveal: CGFloat = 76
    private var isOpen: Bool { revealedID == entry.id }
    private var direction: CGFloat { layout == .rightToLeft ? -1 : 1 }
    private var distance: CGFloat { max(0, (isOpen ? reveal : 0) + drag) }
    private var fullSwipe: Bool { width > 0 && distance > width * 0.55 }
    private var travel: CGFloat {
        distance <= reveal ? distance : reveal + (distance - reveal) * 0.25
    }

    var body: some View {
        Button {
            if revealedID != nil { settle(open: false) } else { open() }
        } label: {
            EntryRow(entry: entry)
                .padding(.horizontal, 22)
                .padding(.vertical, 15)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: -direction * travel)
        .accessibilityAction(named: "Delete") { confirmDelete() }
        .overlay(alignment: .trailing) {
            if distance > 0 {
                Button(action: confirmDelete) {
                    Image(systemName: "trash")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.red, in: Circle())
                        .scaleEffect(fullSwipe && !reduceMotion ? 1.12 : 1)
                        .animation(.snappy(duration: 0.18), value: fullSwipe)
                        .frame(width: reveal)
                }
                .accessibilityLabel("Delete")
                .buttonStyle(.plain)
                .offset(x: direction * (reveal - min(travel, reveal)))
                .allowsHitTesting(isOpen)
                .accessibilityHidden(!isOpen)
                .transition(.move(edge: .trailing))
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(RowPan { pan in
            switch pan.state {
            case .began, .changed:
                if !isOpen && revealedID != nil { revealedID = nil }
                drag = -direction * pan.translation(in: pan.view).x
            case .ended:
                let velocity = -direction * pan.velocity(in: pan.view).x
                if fullSwipe {
                    confirmDelete()
                } else {
                    settle(open: distance + velocity * 0.12 > reveal / 2)
                }
            default:
                settle(open: isOpen)
            }
        })
        .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: isOpen)
        .sensoryFeedback(.selection, trigger: fullSwipe) { _, new in new }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.paper)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 22 }
        .alignmentGuide(.listRowSeparatorTrailing) { $0.width - 22 }
    }

    private func settle(open: Bool) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.23)) {
            drag = 0
            revealedID = open ? entry.id : nil
        }
    }

    private func confirmDelete() {
        settle(open: false)
        requestDelete()
    }
}

/// Decide the axis before recognizing so vertical drags still scroll the journal.
private struct RowPan: UIGestureRecognizerRepresentable {
    let handle: (UIPanGestureRecognizer) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        handle(recognizer)
    }
}
