import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppConfig.consentKey) private var consent = false
    @State private var asking = false
    @State private var plan = Subscription()
    @State private var balance: Allowance?
    @State private var error: String?

    private var available: Bool { !Launch.isDemo && AppConfig.serviceURL != nil }
    private var enabled: Bool { consent && available }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("AI processing", isOn: Binding(get: { enabled }, set: { value in
                        if value { asking = true } else { consent = false }
                    }))
                    .disabled(!available)
                } footer: {
                    Text(available
                        ? "Automatically transcribe and summarize new recordings and imports. Older local recordings stay on your iPhone until you choose Transcribe."
                        : "AI is unavailable in this build. You can still record, import and listen on this iPhone.")
                }

                Section {
                    if let balance, enabled {
                        LabeledContent(balance.subscribed ? "This month" : "Free allowance",
                                       value: "\(balance.remainingSeconds / 60)m \(balance.remainingSeconds % 60)s left")
                        ProgressView(value: Double(balance.remainingSeconds), total: Double(balance.limitSeconds))
                            .tint(.primary)
                        if !balance.textRemaining { Text("You’ve used your AI text allowance.") }
                    } else {
                        Text("5 free minutes").font(.headline)
                        Text("Try transcription, summaries, themes and Ask with a one-time allowance.")
                    }
                    if let error {
                        Text(error).foregroundStyle(.secondary)
                        Button("Refresh allowance") { Task { await refresh() } }
                    }
                }

                Section {
                    Text("300 minutes per month").font(.headline)
                    Text("Includes transcription, summaries, themes and Ask. Unused minutes don’t roll over.")
                    if plan.isSubscribed {
                        Button("Manage Subscription") { Task { await plan.manage() } }
                    } else if let price = plan.price {
                        Button("Subscribe for \(price) per month") {
                            Task { await plan.purchase() }
                        }
                        .disabled(!enabled || balance == nil || plan.isBusy)
                    }
                    if available {
                        Button("Restore Purchases") { Task { await plan.restore() } }.disabled(plan.isBusy)
                        if let message = plan.message { Text(message).foregroundStyle(.secondary) }
                    }
                } header: {
                    Text("Aside Plus")
                } footer: {
                    Text("Renews monthly until canceled in your Apple Account. Turning off AI won’t cancel your plan. Both plans limit text use separately. Local recording and playback are always free.")
                }

                ImportSection()
                Section {
                    Link("Privacy Policy", destination: URL(string: "https://github.com/theopoliss/Aside/blob/main/docs/privacy.md")!)
                    Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link("Support", destination: URL(string: "https://github.com/theopoliss/Aside/blob/main/docs/support.md")!)
                }
            }
            .font(.journalSummary)
            .scrollContentBackground(.hidden)
            .background(Color.paper)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Settings").font(.journalTitle(24)) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Allow AI processing?", isPresented: $asking) {
                Button("Allow") { consent = true }
                Button("Keep on iPhone", role: .cancel) {}
            } message: {
                Text("Aside sends new recordings and imports, pending entries, journal text and themes, questions and recent replies through its Google Firebase service to OpenAI for transcription, summaries, search and Ask. Apple purchase details verify your allowance with Aside. You can turn this off anytime in Settings.")
            }
            .task { if available { await plan.load() } }
            .task(id: enabled) { await refresh() }
            .onChange(of: plan.isSubscribed) { Task { await refresh() } }
        }
    }

    private func refresh() async {
        balance = nil
        error = nil
        guard enabled else { return }
        do {
            let result = try await OpenAIClient.current().usage()
            if !Task.isCancelled { balance = result }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
