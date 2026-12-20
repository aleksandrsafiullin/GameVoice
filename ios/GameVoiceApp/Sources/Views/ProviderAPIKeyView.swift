import GameVoiceCore
import SwiftUI

enum APIKeyProvider: String, Identifiable {
    case google
    case openAI = "openai"

    var id: Self { self }

    var manageTitleKey: String {
        self == .google ? "api_key.manage_google" : "api_key.manage_openai"
    }

    var titleKey: String {
        self == .google ? "api_key.google_title" : "api_key.openai_title"
    }

    var keychainKey: KeychainKey {
        self == .google ? .googleAPIKey : .openAIAPIKey
    }

    var helpTitleKey: String {
        self == .google ? "How to get a Google API key" : "openai.get_key"
    }
}

struct ProviderAPIKeyView: View {
    let provider: APIKeyProvider

    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var editingKey: Bool
    @State private var key = ""
    @State private var storedKey: String?
    @State private var didLoadKey = false
    @State private var showingKey = false
    @State private var showingConsent = false
    @State private var keychainError = false

    private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canSave: Bool {
        !screenshotModeEnabled && !trimmedKey.isEmpty && trimmedKey != storedKey
    }

    private var screenshotModeEnabled: Bool {
#if DEBUG
        vm.screenshotModeEnabled
#else
        false
#endif
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    keyEntry
                    PasteButton(payloadType: String.self) { values in
                        if let value = values.first { key = value }
                    }
                    .disabled(screenshotModeEnabled)
                    .accessibilityIdentifier("\(provider.rawValue)-paste-api-key")
                } footer: {
                    if storedKey != nil {
                        Text(L10n.t("api_key.saved"))
                    }
                }

                Section {
                    Button(L10n.t(provider == .google ? "api_key.save" : "openai.connect")) {
                        editingKey = false
                        if provider == .openAI {
                            showingConsent = true
                        } else {
                            updateKey(trimmedKey)
                        }
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier(provider == .google ? "google-save-api-key" : "openai-connect")

                    if storedKey != nil {
                        Button(L10n.t("api_key.remove"), role: .destructive) { updateKey(nil) }
                            .disabled(screenshotModeEnabled)
                            .accessibilityIdentifier("\(provider.rawValue)-remove-api-key")
                    }

                    if keychainError {
                        Text(L10n.t("api_key.keychain_error"))
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    NavigationLink {
                        switch provider {
                        case .google: GoogleAPIKeyHelpView()
                        case .openAI: OpenAIAPIKeyHelpView()
                        }
                    } label: {
                        Label(L10n.t(provider.helpTitleKey), systemImage: "questionmark.circle")
                    }
                    .accessibilityIdentifier("\(provider.rawValue)-api-key-help-link")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(L10n.t(provider.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("Done")) { dismiss() }
                        .accessibilityIdentifier("\(provider.rawValue)-api-key-done")
                }
            }
            .onAppear(perform: loadKey)
            .onDisappear { showingKey = false }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { showingKey = false }
            }
            .alert(L10n.t("openai.consent.title"), isPresented: $showingConsent) {
                Button(L10n.t("openai.consent.allow")) { updateKey(trimmedKey) }
                Button(L10n.t("openai.consent.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.t("openai.consent.message"))
            }
        }
    }

    private var keyEntry: some View {
        HStack {
            Group {
                if showingKey {
                    TextField(L10n.t("Enter key"), text: $key)
                } else {
                    SecureField(L10n.t("Enter key"), text: $key)
                }
            }
            .textContentType(.password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($editingKey)
            .onSubmit { editingKey = false }
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityLabel(L10n.t("API Key"))
            .accessibilityIdentifier("\(provider.rawValue)-api-key-field")
            .privacySensitive()
            .disabled(screenshotModeEnabled)

            Button {
                editingKey = false
                showingKey.toggle()
            } label: {
                Image(systemName: showingKey ? "eye.slash" : "eye")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(L10n.t(showingKey ? "api_key.hide" : "api_key.show"))
            .accessibilityIdentifier("\(provider.rawValue)-toggle-api-key-visibility")
        }
    }

    private func loadKey() {
        guard !didLoadKey else { return }
        didLoadKey = true
#if DEBUG
        if screenshotModeEnabled {
            if provider == .google {
                storedKey = ScreenshotMode.fakeGoogleKeyDisplay
                key = ScreenshotMode.fakeGoogleKeyDisplay
            }
            return
        }
#endif
        do {
            let value = try vm.keychain.get(provider.keychainKey)
            storedKey = value
            key = value
        } catch KeychainError.itemNotFound {
            // First-time setup.
        } catch {
            keychainError = true
        }
    }

    private func updateKey(_ value: String?) {
        guard !screenshotModeEnabled else { return }
        do {
            try vm.updateAPIKey(value, for: provider.keychainKey)
            storedKey = value
            key = value ?? ""
            editingKey = false
            showingKey = false
            keychainError = false
        } catch {
            keychainError = true
        }
    }
}
