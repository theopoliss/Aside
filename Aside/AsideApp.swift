import SwiftData
import SwiftUI

@main
struct AsideApp: App {
    private let container: ModelContainer
    @State private var player = Player()

    init() {
        RecordingSession.clearOrphanedActivities()
        let schema = Schema(JournalSchema.models)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: Launch.isDemo)
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Could not open the journal database: \(error)")
        }
        #if DEBUG
        if Launch.isDemo { DemoData.seed(into: container.mainContext) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(player)
        }
        .modelContainer(container)
    }
}

/// Launch arguments used to open the app in a known state while developing:
/// `-demo` (sample data, nothing saved), `-tab themes|ask`, `-openEntry`, `-openTheme`,
/// `-openConversation`, `-record`.
nonisolated enum Launch {
    #if DEBUG
    static let arguments = ProcessInfo.processInfo.arguments
    #else
    static let arguments: [String] = []
    #endif

    static var isDemo: Bool { has("-demo") }

    static func has(_ flag: String) -> Bool {
        arguments.contains(flag)
    }

    static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
