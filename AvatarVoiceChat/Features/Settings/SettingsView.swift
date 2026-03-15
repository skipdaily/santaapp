import SwiftUI

/// Settings screen for API key, model, voice, personality, and avatar config.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = AppSettings.shared

    @State private var apiKeyInput: String = ""
    @State private var showAPIKey = false
    @State private var saveStatus: String?
    @State private var hasStoredKey = false

    var body: some View {
        NavigationStack {
            Form {
                // ── Authentication ──────────────────────────
                Section {
                    Picker("Mode", selection: $settings.authMode) {
                        ForEach(AppSettings.AuthMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    if settings.authMode == .development {
                        apiKeySection
                    } else {
                        TextField("Backend URL", text: $settings.backendURL)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                    }
                } header: {
                    Text("Authentication")
                } footer: {
                    if settings.authMode == .development {
                        Text("Your API key is stored in the iOS Keychain on this device. For production, use a backend that mints ephemeral tokens.")
                    } else {
                        Text("The app will POST to <Backend URL>/session to get a short-lived token.")
                    }
                }

                // ── Model & Voice ───────────────────────────
                Section("Model & Voice") {
                    Picker("Model", selection: $settings.selectedModel) {
                        ForEach(AppSettings.availableModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    Picker("Voice", selection: $settings.selectedVoice) {
                        ForEach(AppSettings.availableVoices, id: \.self) { voice in
                            Text(voice.capitalized).tag(voice)
                        }
                    }
                }

                // ── Personality ─────────────────────────────
                Section {
                    TextEditor(text: $settings.systemPrompt)
                        .frame(minHeight: 100)
                        .font(.callout)
                } header: {
                    Text("System Prompt / Personality")
                } footer: {
                    Button("Reset to Default") {
                        settings.systemPrompt = SessionConfig.defaultPrompt
                    }
                    .font(.caption)
                }

                // ── Conversation ────────────────────────────
                Section("Conversation") {
                    Picker("Mode", selection: $settings.conversationMode) {
                        ForEach(AppSettings.ConversationMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                // ── Avatar ──────────────────────────────────
                Section("Avatar Style") {
                    Picker("Style", selection: $settings.avatarStyle) {
                        ForEach(AppSettings.AvatarStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                // ── Debug ───────────────────────────────────
                Section {
                    Toggle("Debug Mode", isOn: $settings.debugMode)
                } footer: {
                    Text("Shows audio meters, event logs, and system messages in the transcript.")
                }

                // ── About ───────────────────────────────────
                Section("About") {
                    LabeledContent("Version", value: appVersion)
                    LabeledContent("Architecture", value: "WebRTC + OpenAI Realtime")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                hasStoredKey = APIKeyManager.shared.hasStoredKey
                if hasStoredKey {
                    apiKeyInput = "••••••••••••••••"
                }
            }
        }
    }

    // MARK: - API Key Section

    @ViewBuilder
    private var apiKeySection: some View {
        HStack {
            Group {
                if showAPIKey {
                    TextField("sk-…", text: $apiKeyInput)
                } else {
                    SecureField("sk-…", text: $apiKeyInput)
                }
            }
            .textContentType(.password)
            .autocapitalization(.none)
            .disableAutocorrection(true)

            Button {
                showAPIKey.toggle()
            } label: {
                Image(systemName: showAPIKey ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }

        HStack {
            Button("Save Key") {
                saveAPIKey()
            }
            .disabled(apiKeyInput.isEmpty || apiKeyInput.hasPrefix("••"))
            .buttonStyle(.borderedProminent)

            if hasStoredKey {
                Button("Delete Key", role: .destructive) {
                    deleteAPIKey()
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            if let status = saveStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(status.contains("✓") ? .green : .red)
            }
        }
    }

    // MARK: - Helpers

    private func saveAPIKey() {
        do {
            try APIKeyManager.shared.storeAPIKey(apiKeyInput)
            hasStoredKey = true
            apiKeyInput = "••••••••••••••••"
            showAPIKey = false
            saveStatus = "✓ Saved"
            HapticsManager.shared.success()
        } catch {
            saveStatus = "✗ \(error.localizedDescription)"
            HapticsManager.shared.error()
        }
    }

    private func deleteAPIKey() {
        APIKeyManager.shared.deleteAPIKey()
        hasStoredKey = false
        apiKeyInput = ""
        saveStatus = "✓ Deleted"
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

// MARK: - Preview

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
    }
}
