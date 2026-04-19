import SwiftData
import SwiftUI

struct WatchSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ModelServiceSettings.updatedAt, order: .reverse) private var allSettings: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    /*Section("Sync") {
                        LabeledRow(label: "Storage", value: syncStorageLabel)
                        LabeledRow(label: "Container", value: WatchPersistenceController.runtimeStatus.containerIdentifier ?? "Unavailable")
                    }*/

                    Section("Configuration") {
                        NavigationLink {
                            WatchProviderSettingsView(settings: settings)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("LLM Provider")
                                Text(providerSubtitle(for: settings))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        NavigationLink {
                            WatchBehaviorSettingsView(settings: settings)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Behavior")
                                Text(behaviorSubtitle(for: settings))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        NavigationLink {
                            WatchContextSettingsView(settings: settings)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Context & Limits")
                                Text(contextSubtitle(for: settings))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        NavigationLink {
                            WatchNamingSettingsView(settings: settings)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Naming & Merge")
                                Text(namingSubtitle(for: settings))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        NavigationLink {
                            WatchToolSettingsView(settings: settings)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Tool Settings")
                                Text(toolSummary(for: settings))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    
                    Section("About") {
                        LabeledRow(
                            label: "Nexus",
                            value: WatchAppInfo.versionDisplay
                        )
                        LabeledRow(label: "Source", value: settings.activeSource.displayName)
                    }
                }
            } else {
                ProgressView()
                    .task {
                        _ = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
                    }
            }
        }
        .navigationTitle("Settings")
    }

    private var settings: ModelServiceSettings? {
        allSettings.first(where: { $0.singletonID == ModelServiceSettings.defaultSingletonID }) ?? allSettings.first
    }

    private var syncStorageLabel: String {
        switch WatchPersistenceController.runtimeStatus.storageMode {
        case .cloudKit:
            "iCloud Sync"
        case .localPersistent:
            "Local Persistent"
        case .inMemory:
            "In Memory"
        }
    }

    private func providerSubtitle(for settings: ModelServiceSettings) -> String {
        switch settings.activeSource {
        case .foundationModels:
            return WatchFoundationModelAvailability.statusText
        case .onDeviceModels:
            return "Unavailable on watchOS"
        case .localModelServer:
            let model = settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            return model.isEmpty ? "Configure endpoint and model" : model
        case .openAICompatibleHTTP:
            let model = settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            return model.isEmpty ? "Configure endpoint and model" : model
        }
    }

    private func toolSummary(for settings: ModelServiceSettings) -> String {
        guard settings.toolsEnabled ?? true else {
            return "Tools off"
        }
        let count = enabledToolCount(for: settings)
        return count == 1 ? "1 tool enabled" : "\(count) tools enabled"
    }

    private func behaviorSubtitle(for settings: ModelServiceSettings) -> String {
        let assistantName = (settings.preferredAssistantName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let modelOverride = (settings.normalResponseModelIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if assistantName.isEmpty == false {
            return modelOverride.isEmpty ? assistantName : "\(assistantName) • \(modelOverride)"
        }
        return modelOverride.isEmpty ? "Prompt, names, and temperature" : modelOverride
    }

    private func contextSubtitle(for settings: ModelServiceSettings) -> String {
        let turnCount = settings.conversationContextDefaultTurnCount ?? 6
        let budget = settings.automaticContextMaxCharacters ?? 2400
        return "\(turnCount) turns • \(budget) chars"
    }

    private func namingSubtitle(for settings: ModelServiceSettings) -> String {
        let mergeModel = (settings.mergeModelIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if mergeModel.isEmpty == false {
            return "Merge via \(mergeModel)"
        }
        return (settings.nodeNamingEnabled ?? true) ? "Auto naming enabled" : "Manual titles only"
    }

    private func enabledToolCount(for settings: ModelServiceSettings) -> Int {
        [
            settings.currentDateTimeToolEnabled ?? true,
            settings.currentLocationToolEnabled ?? false,
            settings.deviceStatusToolEnabled ?? false,
            settings.memoryToolEnabled ?? false,
            settings.projectContextToolEnabled ?? true,
            settings.workspaceBrowserToolEnabled ?? false,
            settings.workspaceFileLinkToolEnabled ?? false,
            settings.searchConversationToolEnabled ?? false,
            settings.conversationContextToolEnabled ?? true,
            settings.renameConversationTitleToolEnabled ?? true,
            settings.webRequestToolEnabled ?? false,
            settings.appleRemindersToolEnabled ?? false,
            settings.appleCalendarToolEnabled ?? false,
            settings.appleWalletToolEnabled ?? false,
            settings.divingFishMaimaiToolEnabled ?? false
        ].filter { $0 }.count
    }
}

struct WatchProviderSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: ModelServiceSettings

    @State private var availableModels: [String] = []
    @State private var modelLoadError: String?
    @State private var isLoadingModels = false

    var body: some View {
        Form {
            Section("Provider") {
                Picker("Source", selection: activeSourceBinding) {
                    ForEach(ModelServiceSource.allCases, id: \.rawValue) { source in
                        Text(source.displayName).tag(source)
                    }
                }
            }

            switch settings.activeSource {
            case .openAICompatibleHTTP:
                connectionSection(
                    baseURL: stringBinding(\.openAIBaseURL, default: "https://api.openai.com/v1/"),
                    apiKey: stringBinding(\.openAIAPIKey, default: ""),
                    model: stringBinding(\.openAIModelIdentifier, default: "gpt-4o"),
                    allowsAPIKey: true
                )
            case .localModelServer:
                connectionSection(
                    baseURL: stringBinding(\.externalLocalEndpoint, default: ""),
                    apiKey: .constant(""),
                    model: stringBinding(\.externalLocalModelIdentifier, default: ""),
                    allowsAPIKey: false
                )
            case .foundationModels:
                Section("Foundation Models") {
                    Text(WatchFoundationModelAvailability.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    TextField("Model Identifier", text: stringBinding(\.foundationModelIdentifier, default: "apple.foundation.default"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            case .onDeviceModels:
                Section("On-Device Models") {
                    Text("On-Device Models is excluded from the watch build.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("LLM Provider")
    }

    @ViewBuilder
    private func connectionSection(
        baseURL: Binding<String>,
        apiKey: Binding<String>,
        model: Binding<String>,
        allowsAPIKey: Bool
    ) -> some View {
        Section("Connection") {
            TextField("Base URL", text: baseURL, axis: .vertical)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if allowsAPIKey {
                SecureField("API Key", text: apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }

        Section("Model") {
            TextField("Model", text: model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if availableModels.isEmpty == false {
                Picker("Known Models", selection: model) {
                    ForEach(availableModels, id: \.self) { identifier in
                        Text(identifier).tag(identifier)
                    }
                }
            }

            Button {
                refreshModels()
            } label: {
                HStack {
                    Text("Refresh Models")
                    Spacer()
                    if isLoadingModels {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .disabled(isLoadingModels)

            if let modelLoadError {
                Text(modelLoadError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var activeSourceBinding: Binding<ModelServiceSource> {
        Binding(
            get: { settings.activeSource },
            set: {
                settings.activeSource = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func stringBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String>,
        default defaultValue: String
    ) -> Binding<String> {
        Binding(
            get: {
                let value = settings[keyPath: keyPath]
                return value.isEmpty ? defaultValue : value
            },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func refreshModels() {
        isLoadingModels = true
        modelLoadError = nil
        Task {
            do {
                let service = WatchModelCatalogService()
                let models = try await service.fetchModelIdentifiers(for: settings)
                await MainActor.run {
                    availableModels = models
                    isLoadingModels = false
                }
            } catch {
                await MainActor.run {
                    modelLoadError = error.localizedDescription
                    isLoadingModels = false
                }
            }
        }
    }
}

struct WatchBehaviorSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: ModelServiceSettings

    var body: some View {
        Form {
            Section("Identity") {
                TextField("Assistant Name", text: optionalStringBinding(\.preferredAssistantName))
                TextField("User Name", text: optionalStringBinding(\.preferredUserName))
            }

            Section("Generation") {
                TextField("Response Model Override", text: optionalStringBinding(\.normalResponseModelIdentifier))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("Temperature")
                Slider(value: doubleBinding(\.normalResponseTemperature, default: 0.3), in: 0...1.2)
            }

            Section("Prompts") {
                TextField("System Prompt", text: optionalStringBinding(\.customSystemPrompt), axis: .vertical)
                    .lineLimit(3...8)
                TextField("Chat Naming Prompt", text: optionalStringBinding(\.customChatNamingPrompt), axis: .vertical)
                    .lineLimit(2...6)
                TextField("Node Naming Prompt", text: optionalStringBinding(\.customNodeNamingPrompt), axis: .vertical)
                    .lineLimit(2...6)
            }

            Section("Automation") {
                Toggle("Skills Enabled", isOn: boolBinding(\.skillsEnabled, default: true))
                Toggle("Automatic Context", isOn: boolBinding(\.automaticContextEnabled, default: true))
                Toggle("Compact Transcript", isOn: boolBinding(\.automaticTranscriptCompactionEnabled, default: true))
            }
        }
        .navigationTitle("Behavior")
    }

    private func optionalStringBinding(_ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] ?? "" },
            set: {
                settings[keyPath: keyPath] = $0.isEmpty ? nil : $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func doubleBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Double?>,
        default defaultValue: Double
    ) -> Binding<Double> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func boolBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }
}

struct WatchContextSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: ModelServiceSettings

    var body: some View {
        List {
            Section("Automatic Context") {
                Toggle("Enable", isOn: boolBinding(\.automaticContextEnabled, default: true))
                StepperRow(title: "Budget", value: intBinding(\.automaticContextMaxCharacters, default: 2400, minimum: 400), range: 400...8000, step: 100, suffix: " chars")
                StepperRow(title: "Memory Entries", value: intBinding(\.automaticContextMemoryEntryLimit, default: 4, minimum: 1), range: 1...16, step: 1)
                StepperRow(title: "Memory Length", value: intBinding(\.automaticContextMemoryEntryCharacterLimit, default: 180, minimum: 60), range: 60...800, step: 20, suffix: " chars")
                StepperRow(title: "Summary Length", value: intBinding(\.automaticContextProjectSummaryCharacterLimit, default: 220, minimum: 80), range: 80...1200, step: 20, suffix: " chars")
            }

            Section("Transcript") {
                Toggle("Compact Transcript", isOn: boolBinding(\.automaticTranscriptCompactionEnabled, default: true))
                StepperRow(title: "Recent Turns", value: intBinding(\.automaticTranscriptRecentTurnLimit, default: 10, minimum: 2), range: 2...40, step: 1)
                StepperRow(title: "Per-Turn Length", value: intBinding(\.automaticTranscriptTurnCharacterLimit, default: 500, minimum: 120), range: 120...2000, step: 20, suffix: " chars")
                StepperRow(title: "Conversation Turns", value: intBinding(\.conversationContextDefaultTurnCount, default: 6, minimum: 1), range: 1...24, step: 1)
                StepperRow(title: "Search Result Limit", value: intBinding(\.conversationSearchDefaultLimit, default: 8, minimum: 1), range: 1...20, step: 1)
            }

            Section("Project Context") {
                StepperRow(title: "File Limit", value: intBinding(\.projectContextDefaultFileLimit, default: 4, minimum: 1), range: 1...20, step: 1)
                StepperRow(title: "Conversation Limit", value: intBinding(\.projectContextDefaultConversationLimit, default: 2, minimum: 0), range: 0...12, step: 1)
                Toggle("Include Summary", isOn: boolBinding(\.projectContextIncludeSummaryByDefault, default: true))
            }

            Section("Web Request") {
                StepperRow(title: "Timeout", value: intBinding(\.webRequestTimeoutSeconds, default: 20, minimum: 5), range: 5...120, step: 5, suffix: " sec")
                StepperRow(title: "Response Limit", value: intBinding(\.webRequestMaxResponseCharacters, default: 8000, minimum: 500), range: 500...32000, step: 500, suffix: " chars")
            }

            Section("Device Status") {
                Toggle("General", isOn: boolBinding(\.deviceStatusIncludeGeneralSection, default: true))
                Toggle("Power", isOn: boolBinding(\.deviceStatusIncludePowerSection, default: true))
                Toggle("Display", isOn: boolBinding(\.deviceStatusIncludeDisplaySection, default: true))
                Toggle("Audio", isOn: boolBinding(\.deviceStatusIncludeAudioSection, default: false))
                Toggle("Storage", isOn: boolBinding(\.deviceStatusIncludeStorageSection, default: true))
                Toggle("Locale", isOn: boolBinding(\.deviceStatusIncludeLocaleSection, default: true))
            }
        }
        .navigationTitle("Context & Limits")
    }

    private func boolBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func intBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
        default defaultValue: Int,
        minimum minimumValue: Int
    ) -> Binding<Int> {
        Binding(
            get: { max(settings[keyPath: keyPath] ?? defaultValue, minimumValue) },
            set: {
                settings[keyPath: keyPath] = max($0, minimumValue)
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }
}

struct WatchNamingSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: ModelServiceSettings

    var body: some View {
        Form {
            Section("Chat Titles") {
                TextField("Naming Model", text: optionalStringBinding(\.chatNamingModelIdentifier))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("Title Temperature")
                Slider(value: doubleBinding(\.chatTitleTemperature, default: 0.2), in: 0...1)
                Toggle("Periodic Renaming", isOn: boolBinding(\.periodicChatNamingEnabled, default: true))
                StepperRow(title: "Rename Every", value: intBinding(\.periodicChatNamingInterval, default: 8, minimum: 1), range: 1...50, step: 1, suffix: " turns")
                Toggle("Auto Approve Rename", isOn: boolBinding(\.autoApprovePeriodicChatRename, default: true))
                Toggle("Reset On Tool Rename", isOn: boolBinding(\.resetAutoRenameCountOnToolRename, default: true))
            }

            Section("Node Titles") {
                Toggle("Node Naming", isOn: boolBinding(\.nodeNamingEnabled, default: true))
                TextField("Node Model", text: optionalStringBinding(\.nodeNamingModelIdentifier))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("Node Temperature")
                Slider(value: doubleBinding(\.nodeTitleTemperature, default: 0.2), in: 0...1)
            }

            Section("Merge") {
                TextField("Merge Model", text: optionalStringBinding(\.mergeModelIdentifier))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text("Merge Temperature")
                Slider(value: doubleBinding(\.mergeTemperature, default: 0.3), in: 0...1)
            }
        }
        .navigationTitle("Naming & Merge")
    }

    private func optionalStringBinding(_ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] ?? "" },
            set: {
                settings[keyPath: keyPath] = $0.isEmpty ? nil : $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func doubleBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Double?>,
        default defaultValue: Double
    ) -> Binding<Double> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func boolBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func intBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
        default defaultValue: Int,
        minimum minimumValue: Int
    ) -> Binding<Int> {
        Binding(
            get: { max(settings[keyPath: keyPath] ?? defaultValue, minimumValue) },
            set: {
                settings[keyPath: keyPath] = max($0, minimumValue)
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }
}

struct WatchToolSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var settings: ModelServiceSettings

    var body: some View {
        List {
            Section {
                Toggle("Enable Tools", isOn: boolBinding(\.toolsEnabled, default: true))
            }

            if settings.toolsEnabled ?? true {
                Section("Context") {
                    toolToggle("Current Date & Time", keyPath: \.currentDateTimeToolEnabled, default: true)
                    toolToggle("Current Location", keyPath: \.currentLocationToolEnabled, default: false)
                    toolToggle("Device Status", keyPath: \.deviceStatusToolEnabled, default: false)
                    toolToggle("Memory", keyPath: \.memoryToolEnabled, default: false)
                    toolToggle("Project Context", keyPath: \.projectContextToolEnabled, default: true)
                    toolToggle("Conversation Context", keyPath: \.conversationContextToolEnabled, default: true)
                }

                Section("Workspace") {
                    toolToggle("Workspace Browser", keyPath: \.workspaceBrowserToolEnabled, default: false)
                    toolToggle("Workspace File Link", keyPath: \.workspaceFileLinkToolEnabled, default: false)
                    toolToggle("Search Conversation", keyPath: \.searchConversationToolEnabled, default: false)
                    toolToggle("Rename Conversation Title", keyPath: \.renameConversationTitleToolEnabled, default: true)
                }

                Section("External") {
                    toolToggle("Web Request", keyPath: \.webRequestToolEnabled, default: false)
                    toolToggle("Apple Reminders", keyPath: \.appleRemindersToolEnabled, default: false)
                    toolToggle("Apple Calendar", keyPath: \.appleCalendarToolEnabled, default: false)
                    toolToggle("Apple Wallet", keyPath: \.appleWalletToolEnabled, default: false)
                    toolToggle("Diving Fish maimai", keyPath: \.divingFishMaimaiToolEnabled, default: false)
                }

                Section("Tool Defaults") {
                    StepperRow(title: "Conversation Turns", value: intBinding(\.conversationContextDefaultTurnCount, default: 6, minimum: 1), range: 1...24, step: 1)
                    StepperRow(title: "Search Limit", value: intBinding(\.conversationSearchDefaultLimit, default: 8, minimum: 1), range: 1...20, step: 1)
                    StepperRow(title: "Project Files", value: intBinding(\.projectContextDefaultFileLimit, default: 4, minimum: 1), range: 1...20, step: 1)
                    StepperRow(title: "Project Chats", value: intBinding(\.projectContextDefaultConversationLimit, default: 2, minimum: 0), range: 0...12, step: 1)
                    Toggle("Project Summary", isOn: boolBinding(\.projectContextIncludeSummaryByDefault, default: true))
                    StepperRow(title: "Web Timeout", value: intBinding(\.webRequestTimeoutSeconds, default: 20, minimum: 5), range: 5...120, step: 5, suffix: " sec")
                    StepperRow(title: "Web Response", value: intBinding(\.webRequestMaxResponseCharacters, default: 8000, minimum: 500), range: 500...32000, step: 500, suffix: " chars")
                }

                Section {
                    HStack {
                        Text("Local Shell Runtime")
                        Spacer()
                        Text("Off")
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                } header: {
                    Text("Unavailable on Watch")
                } footer: {
                    Text("Local Shell Runtime is intentionally excluded from the watch build.")
                }
            }
        }
        .navigationTitle("Tool Settings")
    }

    @ViewBuilder
    private func toolToggle(
        _ title: String,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> some View {
        Toggle(isOn: boolBinding(keyPath, default: defaultValue)) {
            Text(title)
                .font(.footnote)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
    }

    private func boolBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: {
                settings[keyPath: keyPath] = $0
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }

    private func intBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
        default defaultValue: Int,
        minimum minimumValue: Int
    ) -> Binding<Int> {
        Binding(
            get: { max(settings[keyPath: keyPath] ?? defaultValue, minimumValue) },
            set: {
                settings[keyPath: keyPath] = max($0, minimumValue)
                settings.updatedAt = .now
                try? modelContext.save()
#if canImport(WatchConnectivity)
                WatchCompanionSyncService.shared.syncSettingsIfPossible(modelContext: modelContext)
#endif
            }
        )
    }
}

