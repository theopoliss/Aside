import SwiftData
import SwiftUI

private enum AppTab: String {
    case journal, themes, ask
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @State private var tab = AppTab(rawValue: Launch.value(after: "-tab") ?? "") ?? .journal
    @State private var importResult: String?

    var body: some View {
        TabView(selection: $tab) {
            Tab("Journal", image: "AsideMark", value: .journal) { JournalView() }
            Tab("Themes", systemImage: "square.stack.3d.up", value: .themes) { ThemesView() }
            Tab("Ask", systemImage: "sparkles", value: .ask) { AskView() }
        }
        // A recording sent here from another app's share sheet.
        .onOpenURL { url in
            guard url.isFileURL else { return }
            tab = .journal
            Task {
                let outcome = await Importer.importFiles(at: [url], in: context)
                importResult = outcome.summary + Importer.processingReminder(after: outcome)
            }
        }
        .alert("Import", isPresented: Binding(get: { importResult != nil }, set: { if !$0 { importResult = nil } })) {
            Button("OK") {}
        } message: {
            Text(importResult ?? "")
        }
        .task {
            Pipeline.resumeUnfinished(in: context)
        }
    }
}

/// A value pushed onto a navigation stack to open an entry, optionally playing from a moment in it.
struct EntryLink: Hashable {
    let entry: Entry
    var startAt: Double?
}

extension View {
    /// Registers the screens that entries and themes push. Apply once at the root of each stack.
    func journalDestinations() -> some View {
        navigationDestination(for: EntryLink.self) { link in
            EntryDetailView(entry: link.entry, startAt: link.startAt)
                .toolbarVisibility(.hidden, for: .tabBar)
        }
        .navigationDestination(for: Theme.self) { theme in
            ThemeDetailView(theme: theme)
                .toolbarVisibility(.hidden, for: .tabBar)
                .miniPlayerInset()
        }
    }
}

extension Color {
    /// The one colour in the app. It means "recording" and nothing else.
    static let record = Color.red
}

func formatTime(_ seconds: Double) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
    return hours > 0
        ? String(format: "%d:%02d:%02d", hours, minutes, secs)
        : String(format: "%d:%02d", minutes, secs)
}

/// How entries are dated and grouped in lists, in the manner of Notes.
nonisolated enum JournalDates {
    /// "Today", "Yesterday", "Previous 7 Days", "Previous 30 Days", then the month.
    static func bucket(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "Today"
        case 1: return "Yesterday"
        case 2...7: return "Previous 7 Days"
        case 8...30: return "Previous 30 Days"
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return date.formatted(sameYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
        }
    }

    /// The time for today and yesterday (their section already names the day), the weekday within
    /// a week, otherwise the date.
    static func label(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...1: return date.formatted(date: .omitted, time: .shortened)
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            return date.formatted(sameYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
        }
    }
}

/// Lays children out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = arrange(width: bounds.width, subviews: subviews).positions
        for (subview, position) in zip(subviews, positions) {
            subview.place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y),
                          proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        var positions: [CGPoint] = []
        for subview in subviews {
            // Let a long theme wrap within the reading column at larger text sizes.
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + rowHeight), positions)
    }
}
