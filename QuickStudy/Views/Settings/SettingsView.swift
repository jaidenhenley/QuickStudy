//
//  SettingsView.swift
//  QuickStudy
//
//  Created by Jaiden Henley on 2/26/26.
//

import StoreKit
import SwiftUI

struct SettingsView: View {
    @Environment(StudyViewModel.self) var studyViewModel
    @Environment(AISettings.self) var aiSettings
    @Environment(AppState.self) var appState
    @Environment(StoreController.self) var store
    @Environment(AnalyticsRecorder.self) var analytics
    @Environment(DraftStore.self) var draftStore
    @Environment(SessionStore.self) var sessionStore
    @State private var viewModel = SettingsViewModel()
    @State private var showClearDataAlert = false
    @State private var showPaywall = false
    @State private var showManageSubscription = false
    @State private var apiKeyDraft = ""
    @State private var keychainErrorMessage: String?
    @State private var showKeychainError = false
    @State private var showExternalAPIConfirmation = false
    @State private var pendingAPIMode: CardGenerationMode?
    @State private var whatsNew: WhatsNewViewModel?
    @FocusState private var apiKeyFocused: Bool

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
    
    private func commitAPIKey() {
        do {
            try KeychainManager.saveAPIKey(apiKeyDraft)
        } catch {
            keychainErrorMessage = error.localizedDescription
            showKeychainError = true
        }
    }

    private var modelNameBinding: Binding<String> {
        Binding(
            get: { aiSettings.modelName ?? "" },
            set: { newValue in
                let cleaned = newValue
                    .replacingOccurrences(of: "\u{200B}", with: "")
                    .replacingOccurrences(of: "\u{FEFF}", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                aiSettings.modelName = cleaned.isEmpty ? nil : cleaned
            }
        )
    }

    private var analyticsBinding: Binding<Bool> {
        Binding(
            get: { analytics.isEnabled },
            set: { analytics.setEnabled($0) }
        )
    }

    private var cloudDraftingBinding: Binding<Bool> {
        Binding(
            get: { viewModel.isCloudDraftingOn },
            set: { viewModel.setCloudDrafting($0) }
        )
    }

    private var endpointBinding: Binding<String> {
        Binding(
            get: { aiSettings.endpoint?.absoluteString ?? "" },
            set: { newValue in
                // Strip zero-width spaces and other invisible Unicode characters
                let cleaned = newValue.filter { !$0.isWhitespace || $0 == " " }
                    .replacingOccurrences(of: "\u{200B}", with: "")
                    .replacingOccurrences(of: "\u{FEFF}", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                aiSettings.endpoint = URL(string: cleaned)
            }
        )
    }

    var body: some View {
        @Bindable var studyViewModel = studyViewModel
        @Bindable var aiSettings = aiSettings
        NavigationStack {
            Form {
                Section {
                    Toggle("Handwriting Mode", isOn: $studyViewModel.isHandwritingMode)
                    Toggle("Spell Check", isOn: $studyViewModel.isSpellCheckEnabled)

                    Picker("AI Source", selection: Binding(
                        get: { aiSettings.mode },
                        set: { newValue in
                            if newValue == .externalAPI && aiSettings.mode != .externalAPI {
                                pendingAPIMode = newValue
                                showExternalAPIConfirmation = true
                            } else {
                                aiSettings.mode = newValue
                            }
                        }
                    )) {
                        Text(store.isPro ? String(localized: "QuickStudy's Server") : String(localized: "On-Device")).tag(CardGenerationMode.onDevice)
                        Text("External API").tag(CardGenerationMode.externalAPI)
                    }

                    if aiSettings.mode == .externalAPI {
                        Picker("API Provider", selection: $aiSettings.apiFormat) {
                            Text("OpenAI").tag(APIFormat.openAI)
                            Text("Anthropic").tag(APIFormat.anthropic)
                        }

                        SecureField("API Key", text: $apiKeyDraft)
                            .focused($apiKeyFocused)
                            .onChange(of: apiKeyFocused) { _, isFocused in
                                if !isFocused { commitAPIKey() }
                            }
                            .onSubmit { commitAPIKey() }
                        TextField("Endpoint URL", text: endpointBinding)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Model Name", text: modelNameBinding)
                    }
                } header: {
                    Text("AI + Input")
                } footer: {
                    if aiSettings.mode == .externalAPI {
                        Text("Your notes will be sent to your chosen provider using your key, under that provider's privacy policy.")
                    }
                }
                .listRowBackground(Theme.chipFill)

                Section {
                    Toggle("Draft in the cloud", isOn: cloudDraftingBinding)
                    Link("Privacy Policy", destination: LegalLinks.privacyPolicyURL)
                } footer: {
                    Text("Drafts may run on Apple's Private Cloud Compute or on QuickStudy's server. The server sends your text to Anthropic's Claude, which deletes it within 30 days. Turn this off to keep every draft on this iPhone.")
                }
                .listRowBackground(Theme.chipFill)

                Section {
                    if store.isPro {
                        LabeledContent("QuickStudy Pro", value: String(localized: "Active"))
                        Button("Manage Subscription") { showManageSubscription = true }
                    } else {
                        Button("Upgrade to QuickStudy Pro") { showPaywall = true }
                    }
                } header: {
                    Text("Pro")
                } footer: {
                    Text(store.isPro
                         ? String(localized: "Cards are generated on QuickStudy's server with Anthropic's Claude, which deletes your text within 30 days.")
                         : String(localized: "Better cards on any iPhone, generated in the cloud."))
                }
                .listRowBackground(Theme.chipFill)

                Section {
                    Toggle("Show Sample Set", isOn: $studyViewModel.demoModeEnabled)
                } header: {
                    Text("Sample Content")
                } footer: {
                    Text("Adds a sample biology set you can study right away. Turning this off removes it; turning it back on starts it fresh.")
                }
                .listRowBackground(Theme.chipFill)

                Section {
                    Toggle("Share anonymous usage", isOn: analyticsBinding)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Sends anonymous counts, like whether onboarding finished or a paywall was shown, to help improve QuickStudy. It never sends card text or document text.")
                }
                .listRowBackground(Theme.chipFill)

                Section {
                    Button("Delete All Study Sets", role: .destructive) {
                        showClearDataAlert = true
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("This will permanently delete all study sets, cards, drafts and study history.")
                }
                .listRowBackground(Theme.chipFill)

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                    Button("What's New") {
                        whatsNew = WhatsNewViewModel(note: ReleaseNotes.current)
                    }
                    Link("Rate QuickStudy", destination: AppLinks.writeReviewURL)
                    Link("Send Feedback", destination: AppLinks.supportURL)
                    Link("Privacy Policy", destination: LegalLinks.privacyPolicyURL)
                }
                .listRowBackground(Theme.chipFill)
            }
            .scrollContentBackground(.hidden)
            .background(BackgroundView())
            .navigationTitle("Settings")
            .onAppear { viewModel.refreshCloudDrafting() }
            .paywallSheet(isPresented: $showPaywall, surface: .settings)
            .sheet(item: $whatsNew) { presented in
                WhatsNewView()
                    .environment(presented)
            }
            .manageSubscriptionsSheet(isPresented: $showManageSubscription)
            .onAppear { apiKeyDraft = aiSettings.apiKey ?? "" }
            .confirmationDialog("Use External API", isPresented: $showExternalAPIConfirmation) {
                Button("Use External API") {
                    if let mode = pendingAPIMode {
                        aiSettings.mode = mode
                    }
                    pendingAPIMode = nil
                }
                Button("Cancel", role: .cancel) {
                    pendingAPIMode = nil
                }
            } message: {
                Text("Your notes will be sent to your chosen provider using your key, under that provider's privacy policy.")
            }
            .alert("Couldn't Save API Key", isPresented: $showKeychainError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(keychainErrorMessage ?? String(localized: "Please try again."))
            }
            .onChange(of: aiSettings.apiFormat) { _, newFormat in
                switch newFormat {
                case .openAI:
                    if aiSettings.endpoint == nil || aiSettings.endpoint?.host() == "api.anthropic.com" {
                        aiSettings.endpoint = URL(string: "https://api.openai.com/v1/chat/completions")
                    }
                    if aiSettings.modelName == nil || aiSettings.modelName?.hasPrefix("claude") == true {
                        aiSettings.modelName = "gpt-4.1-mini"
                    }
                case .anthropic:
                    if aiSettings.endpoint == nil || aiSettings.endpoint?.host() == "api.openai.com" {
                        aiSettings.endpoint = URL(string: "https://api.anthropic.com/v1/messages")
                    }
                    if aiSettings.modelName == nil || aiSettings.modelName?.hasPrefix("gpt") == true {
                        aiSettings.modelName = "claude-sonnet-4-20250514"
                    }
                }
            }
        }
        .alert("Delete All Data", isPresented: $showClearDataAlert) {
            Button("Delete Everything", role: .destructive) {
                studyViewModel.deleteAllStudyData(drafts: draftStore, sessions: sessionStore)
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will permanently delete all of your study sets, cards, drafts and study history. This action cannot be undone.")
        }
    }
}
