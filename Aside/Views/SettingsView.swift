import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var apiKey = AppConfig.apiKey ?? ""
    @AppStorage(AppConfig.Key.transcription) private var transcription = ""
    @AppStorage(AppConfig.Key.fast) private var fast = ""
    @AppStorage(AppConfig.Key.deep) private var deep = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-…", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        // Saved as it is typed, like the fields below, so that swiping the
                        // sheet away keeps it and an import started from here can use it.
                        .onChange(of: apiKey) {
                            AppConfig.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                } header: {
                    Text("OpenAI API Key")
                } footer: {
                    Text("Kept in this device's Keychain. Recordings and transcripts are sent to OpenAI to be transcribed and summarised; everything else stays on this iPhone.")
                }

                Section {
                    ModelField(label: "Transcription", text: $transcription, fallback: AppConfig.Default.transcription)
                    ModelField(label: "Each entry", text: $fast, fallback: AppConfig.Default.fast)
                    ModelField(label: "Across entries", text: $deep, fallback: AppConfig.Default.deep)
                } header: {
                    Text("Models")
                } footer: {
                    Text("“Each entry” writes titles, summaries and highlights, and files entries under themes. “Across entries” writes theme notes and answers questions. Leave a field empty to use the default shown.")
                }

                ImportSection()
            }
            .font(.journalSummary)
            .scrollContentBackground(.hidden)
            .background(Color.paper)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Settings").font(.journalTitle(24)) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct ModelField: View {
    let label: String
    @Binding var text: String
    let fallback: String

    var body: some View {
        LabeledContent(label) {
            TextField(fallback, text: $text)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
        }
    }
}
