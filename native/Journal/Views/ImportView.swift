import SwiftData
import SwiftUI

/// The part of Settings that brings in recordings made in other apps.
struct ImportSection: View {
    @Environment(\.modelContext) private var context
    @State private var choosingFiles = false
    @State private var progress: (done: Int, total: Int)?
    @State private var result: String?

    var body: some View {
        Section {
            Button {
                choosingFiles = true
            } label: {
                Label("Choose Files…", systemImage: "folder")
            }
            .fileImporter(isPresented: $choosingFiles, allowedContentTypes: Importer.contentTypes, allowsMultipleSelection: true) { picked in
                guard case .success(let urls) = picked, !urls.isEmpty else { return }
                importFiles(urls)
            }
            .alert("Import", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
                Button("OK") {}
            } message: {
                Text(result ?? "")
            }

            if let progress {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading \(min(progress.done + 1, progress.total)) of \(progress.total)…")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Import")
        } footer: {
            Text("Bring in recordings you already have. In Voice Memos, share recordings and choose Save to Files, then pick the files or their folder here. Sharing a single recording straight to Aside also works.")
        }
        .disabled(progress != nil)
    }

    private func importFiles(_ urls: [URL]) {
        progress = (0, urls.count)
        Task {
            let outcome = await Importer.importFiles(at: urls, in: context) { done, total in
                progress = (done, total)
            }
            progress = nil
            result = outcome.summary + Importer.keyReminder(after: outcome)
        }
    }
}

extension Importer {
    /// Imported entries wait, marked as failed, until there is a key to process them with.
    static func keyReminder(after outcome: Outcome) -> String {
        outcome.recordings > 0 && !AppConfig.hasAPIKey && !Launch.isDemo
            ? " Add your OpenAI key, then open each one and tap Try Again to have it summarised."
            : ""
    }
}
