import SwiftUI
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

extension SettingsView {
#if os(macOS)
    @ViewBuilder
    var macOSProviderTab: some View {
        if let settings {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLocalization.string("LLM Provider", default: "LLM Provider"))
                            .font(.title3.weight(.semibold))
                        Text(activeProviderDescription(for: settings.activeSource))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    macOSSettingsSection(AppLocalization.string("Provider", default: "Provider")) {
                        Picker(AppLocalization.string("Source", default: "Source"), selection: binding(\.activeSource, default: .openAICompatibleHTTP)) {
                            ForEach(ModelServiceSource.allCases, id: \.rawValue) { source in
                                Text(source.displayName).tag(source)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    if showsConnectionSection(for: settings.activeSource) {
                        macOSSettingsSection(AppLocalization.string("Connection", default: "Connection")) {
                            connectionSettingsContent(for: settings)
                        }
                    }

                    macOSSettingsSection(AppLocalization.string("Model", default: "Model")) {
                        modelSelectionContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("Capabilities", default: "Capabilities")) {
                        visionCapabilityToggle
                    }

                }
                .padding()
            }
            .onChange(of: providerVerificationSignature) { _, newValue in
                if lastVerifiedProviderSignature != newValue {
                    providerVerificationState = .idle
                }
            }
            .task(id: providerVerificationSignature) {
                await autoVerifyProviderIfNeeded(settings: settings)
            }
        } else {
            unavailableSettingsContent
        }
    }
#endif

#if !os(macOS)
    func iosProviderPage(settings: ModelServiceSettings) -> some View {
        Form {
            Section {
                Picker(AppLocalization.string("Source", default: "Source"), selection: binding(\.activeSource, default: .openAICompatibleHTTP)) {
                    ForEach(ModelServiceSource.allCases, id: \.rawValue) { source in
                        Text(source.displayName).tag(source)
                    }
                }
            } header: {
                Text(AppLocalization.string("Provider", default: "Provider"))
            } footer: {
                Text(activeProviderDescription(for: settings.activeSource))
            }

            providerFormSections(for: settings)

            Section {
                visionCapabilityToggle
            } header: {
                Text(AppLocalization.string("Capabilities", default: "Capabilities"))
            }
        }
        .navigationTitle(AppLocalization.string("LLM Provider", default: "LLM Provider"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: providerVerificationSignature) { _, newValue in
            if lastVerifiedProviderSignature != newValue {
                providerVerificationState = .idle
            }
        }
        .task(id: providerVerificationSignature) {
            await autoVerifyProviderIfNeeded(settings: settings)
        }
    }
#endif

    @ViewBuilder
    func providerCard(for settings: ModelServiceSettings) -> some View {
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            openAIProviderCard
        case .foundationModels:
            foundationModelsProviderCard
        case .onDeviceModels:
            onDeviceModelsProviderCard
        case .localModelServer:
            localModelServerProviderCard
        }
    }

    var openAIProviderCard: some View {
        settingsCard(
            title: AppLocalization.string("OpenAI API", default: "OpenAI API"),
            description: AppLocalization.string("Uses live model discovery from the configured OpenAI account.", default: "Uses live model discovery from the configured OpenAI account.")
        ) {
            SettingsTextFieldRow(
                title: AppLocalization.string("Base URL", default: "Base URL"),
                text: binding(\.openAIBaseURL, default: "https://api.openai.com/v1/")
            )

            SettingsSecureFieldRow(
                title: AppLocalization.string("API Key", default: "API Key"),
                text: binding(\.openAIAPIKey, default: "")
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(AppLocalization.string("Available Models", default: "Available Models"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    refreshModelsButton
                }

                if availableOpenAIModels.isEmpty {
                    Text(openAIModelLoadError ?? AppLocalization.string("Enter a valid API key to load models.", default: "Enter a valid API key to load models."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(AppLocalization.string("Model", default: "Model"), selection: binding(\.openAIModelIdentifier, default: "gpt-4o")) {
                        ForEach(availableOpenAIModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            Text(AppLocalization.string("The current runtime uses the selected model for assistant generation and records the provider and model identifier in each generation run.", default: "The current runtime uses the selected model for assistant generation and records the provider and model identifier in each generation run."))
                .font(.caption)
                .foregroundStyle(.secondary)

            providerVerificationStatusRow
        }
    }

    var foundationModelsProviderCard: some View {
        settingsCard(
            title: AppLocalization.string("Foundation Models", default: "Foundation Models"),
            description: AppLocalization.string("Uses Apple’s built-in Foundation Model framework when it is available on this device.", default: "Uses Apple’s built-in Foundation Model framework when it is available on this device.")
        ) {
            foundationModelsFrameworkSummary
            Text(foundationModelsStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    var onDeviceModelsProviderCard: some View {
        settingsCard(
            title: AppLocalization.string("On-Device Models", default: "On-Device Models"),
            description: AppLocalization.string("Run downloaded GGUF models directly inside Nexus as on-device models.", default: "Run downloaded GGUF models directly inside Nexus as on-device models.")
        ) {
            VStack(alignment: .leading, spacing: 8) {
                NavigationLink {
                    OnDeviceModelsSettingsPage(wrapsInNavigationStack: false)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLocalization.string("Open On-Device Models", default: "Open On-Device Models"))
                        Text(AppLocalization.string("Browse Hugging Face, import GGUF files, download models, install them in-app, and choose the active on-device model.", default: "Browse Hugging Face, import GGUF files, download models, install them in-app, and choose the active on-device model."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                providerVerificationStatusRow
            }
        }
    }

    var localModelServerProviderCard: some View {
        settingsCard(
            title: AppLocalization.string("Local Model Server", default: "Local Model Server"),
            description: AppLocalization.string("Connect Nexus to a local model server such as Ollama.", default: "Connect Nexus to a local model server such as Ollama.")
        ) {
            localRuntimeProviderSummary
            providerVerificationStatusRow
        }
    }

#if !os(macOS)
    @ViewBuilder
    func providerFormSections(for settings: ModelServiceSettings) -> some View {
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            Section(AppLocalization.string("Connection", default: "Connection")) {
                TextField(AppLocalization.string("Base URL", default: "Base URL"), text: binding(\.openAIBaseURL, default: "https://api.openai.com/v1/"))
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
                SecureField(AppLocalization.string("API Key", default: "API Key"), text: binding(\.openAIAPIKey, default: ""))
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
            }

            Section {
                Picker(AppLocalization.string("Model", default: "Model"), selection: binding(\.openAIModelIdentifier, default: "gpt-4o")) {
                    if availableOpenAIModels.isEmpty {
                        Text(AppLocalization.string("No models loaded", default: "No models loaded")).tag(binding(\.openAIModelIdentifier, default: "gpt-4o").wrappedValue)
                    } else {
                        ForEach(availableOpenAIModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                }

                Button {
                    Task {
                        await refreshOpenAIModelsIfNeeded(force: true)
                    }
                } label: {
                    HStack {
                        Text(AppLocalization.string("Refresh Models", default: "Refresh Models"))
                        Spacer()
                        if isLoadingOpenAIModels {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(isLoadingOpenAIModels)
            } header: {
                Text(AppLocalization.string("Model", default: "Model"))
            } footer: {
                Text(openAIModelLoadError ?? AppLocalization.string("Fetch the provider model list, then choose the model used for generation.", default: "Fetch the provider model list, then choose the model used for generation."))
            }
            
            Section {
                providerVerificationStatusRow
            }
        case .foundationModels:
            Section {
                foundationModelsFrameworkSummary
            } header: {
                Text(AppLocalization.string("Model", default: "Model"))
            } footer: {
                Text(foundationModelsStatusText)
            }
        case .onDeviceModels:
            Section {
                NavigationLink {
                    OnDeviceModelsSettingsPage(wrapsInNavigationStack: false)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLocalization.string("Open On-Device Models", default: "Open On-Device Models"))
                        Text(AppLocalization.string("Browse Hugging Face, import GGUF files, install models in-app, and select the active on-device model.", default: "Browse Hugging Face, import GGUF files, install models in-app, and select the active on-device model."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text(AppLocalization.string("On-Device Models runs downloaded GGUF models directly inside Nexus.", default: "On-Device Models runs downloaded GGUF models directly inside Nexus."))
            }
        case .localModelServer:
            Section {
                TextField(AppLocalization.string("Ollama Command", default: "Ollama Command"), text: binding(\.externalLocalEndpoint, default: ""))
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
                TextField(AppLocalization.string("Model Identifier", default: "Model Identifier"), text: binding(\.externalLocalModelIdentifier, default: ""))
            } header: {
                Text(AppLocalization.string("Connection", default: "Connection"))
            } footer: {
                Text(AppLocalization.string("Enter the command Nexus should use to reach your local model server, then choose the model identifier exposed by that server.", default: "Enter the command Nexus should use to reach your local model server, then choose the model identifier exposed by that server."))
            }

            Section {
                providerVerificationStatusRow
            }
        }
    }
#endif

    @ViewBuilder
    func modelSelectionContent(for settings: ModelServiceSettings) -> some View {
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(AppLocalization.string("Available Models", default: "Available Models"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    refreshModelsButton
                }

                if availableOpenAIModels.isEmpty {
                    Text(openAIModelLoadError ?? AppLocalization.string("Enter a valid API key to load models.", default: "Enter a valid API key to load models."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(AppLocalization.string("Model", default: "Model"), selection: binding(\.openAIModelIdentifier, default: "gpt-4o")) {
                        ForEach(availableOpenAIModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .pickerStyle(.menu)
                }

                providerVerificationStatusRow
            }
        case .foundationModels:
            foundationModelsFrameworkSummary
            Text(foundationModelsStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        case .onDeviceModels:
            Text(AppLocalization.string("Use the On-Device Models library to choose the active in-app GGUF model.", default: "Use the On-Device Models library to choose the active in-app GGUF model."))
                .font(.caption)
                .foregroundStyle(.secondary)
            providerVerificationStatusRow
        case .localModelServer:
            localRuntimeProviderSummary
            providerVerificationStatusRow
        }
    }

    @ViewBuilder
    func connectionSettingsContent(for settings: ModelServiceSettings) -> some View {
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            SettingsTextFieldRow(
                title: AppLocalization.string("Base URL", default: "Base URL"),
                text: binding(\.openAIBaseURL, default: "https://api.openai.com/v1/")
            )

            SettingsSecureFieldRow(
                title: AppLocalization.string("API Key", default: "API Key"),
                text: binding(\.openAIAPIKey, default: "")
            )

            Text(AppLocalization.string("The current runtime uses the selected model for assistant generation and records the provider and model identifier in each generation run.", default: "The current runtime uses the selected model for assistant generation and records the provider and model identifier in each generation run."))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .foundationModels:
            Text(AppLocalization.string("Foundation Models does not require remote connection settings.", default: "Foundation Models does not require remote connection settings."))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .onDeviceModels:
            Text(AppLocalization.string("On-Device Models does not require manual connection settings.", default: "On-Device Models does not require manual connection settings."))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .localModelServer:
            localRuntimeProviderSummary
        }
    }

    @ViewBuilder
    func systemPromptOverrideContent(for settings: ModelServiceSettings) -> some View {
        SettingsPromptEditor(
            title: AppLocalization.string("System Prompt Override", default: "System Prompt Override"),
            prompt: Binding(
                get: {
                    let overridePrompt = (settings.customSystemPrompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return overridePrompt.isEmpty ? LocalAgentPlanner.defaultSystemPrompt : settings.customSystemPrompt ?? LocalAgentPlanner.defaultSystemPrompt
                },
                set: { newValue in
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    let defaultTrimmed = LocalAgentPlanner.defaultSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    settings.customSystemPrompt = trimmed.isEmpty || trimmed == defaultTrimmed ? nil : newValue
                    settings.updatedAt = .now
                    try? modelContext.save()
                }
            ),
            footer: "Leave blank to use the default Nexus system prompt.",
            onRestoreDefault: {
                settings.customSystemPrompt = nil
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    var refreshModelsButton: some View {
        Button {
            Task {
                await refreshOpenAIModelsIfNeeded(force: true)
            }
        } label: {
            ZStack {
                if isLoadingOpenAIModels {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .help(AppLocalization.string("Refresh Model List", default: "Refresh Model List"))
        .modifier(SettingsCircularButtonModifier(tint: .secondary))
        .disabled(isLoadingOpenAIModels)
        .animation(.easeInOut(duration: 0.18), value: isLoadingOpenAIModels)
    }

    var unavailableSettingsContent: some View {
        ContentUnavailableView(
            "Settings Unavailable",
            systemImage: "gearshape.2",
            description: Text(loadError ?? AppLocalization.string("The model configuration store could not be loaded.", default: "The model configuration store could not be loaded."))
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func settingsCard<Content: View>(
        title: String,
        description: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(title))
                    .font(.headline)
                Text(LocalizedStringKey(description))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.secondary.opacity(0.12), lineWidth: 1)
        )
    }

    var localRuntimeSelectionSummary: String {
        guard let settings else {
            return AppLocalization.string("No local model server configuration is loaded yet.", default: "No local model server configuration is loaded yet.")
        }

        let endpoint = settings.externalLocalEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelIdentifier = settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let sourceLabel = activeLocalModelServerSourceName
        let modelLabel = activeLocalModelServerModelName

        if endpoint.isEmpty || modelIdentifier.isEmpty {
            return AppLocalization.string(
                "Choose a saved runtime source and model, or type the Ollama command and model identifier directly.",
                default: "Choose a saved runtime source and model, or type the Ollama command and model identifier directly."
            )
        }

        return AppLocalization.format(
            "Source: %@ | Model: %@",
            default: "Source: %@ | Model: %@",
            sourceLabel,
            modelLabel
        )
    }

    var activeLocalModelServerSourceName: String {
        guard let settings else {
            return AppLocalization.string("Not configured", default: "Not configured")
        }

        let endpoint = settings.externalLocalEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let matchingSource = localRuntimeSources.first(where: { $0.normalizedBaseURL == endpoint }) {
            return matchingSource.name
        }

        return endpoint.isEmpty ? AppLocalization.string("Auto Detect", default: "Auto Detect") : endpoint
    }

    var activeLocalModelServerModelName: String {
        guard let settings else {
            return AppLocalization.string("Not configured", default: "Not configured")
        }

        let modelIdentifier = settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if let matchingModel = localRuntimeModels.first(where: { $0.runtimeModelIdentifier == modelIdentifier }) {
            return matchingModel.displayName
        }

        return modelIdentifier.isEmpty ? AppLocalization.string("Not configured", default: "Not configured") : modelIdentifier
    }

    var localRuntimeProviderSummary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "cpu")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Color.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(activeLocalModelServerSourceName)
                        .font(.subheadline.weight(.semibold))
                    Text(activeLocalModelServerModelName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

#if os(macOS)
                Button(AppLocalization.string("Manage", default: "Manage")) {
                    selectedMacSettingsTabRawValue = SettingsView.MacSettingsTab.localRuntime.rawValue
                }
                .buttonStyle(.bordered)
#endif
            }

            SettingsTextFieldRow(
                title: "Ollama Command",
                text: binding(\.externalLocalEndpoint, default: "")
            )

            SettingsTextFieldRow(
                title: "Model Identifier",
                text: binding(\.externalLocalModelIdentifier, default: "")
            )

            Text(AppLocalization.string("Use these fields to configure the command and model identifier for your local model server.", default: "Use these fields to configure the command and model identifier for your local model server."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    func activeProviderDescription(for source: ModelServiceSource) -> String {
        switch source {
        case .foundationModels:
            AppLocalization.string(
                "Use Apple’s on-device Foundation Models path when Apple Intelligence is available on this device.",
                default: "Use Apple’s on-device Foundation Models path when Apple Intelligence is available on this device."
            )
        case .onDeviceModels:
            AppLocalization.string("Run GGUF models directly inside Nexus as on-device models.", default: "Run GGUF models directly inside Nexus as on-device models.")
        case .localModelServer:
            AppLocalization.string(
                "Use a local model server such as Ollama when you want Nexus to connect through a local command-backed server instead of running GGUF models in-app.",
                default: "Use a local model server such as Ollama when you want Nexus to connect through a local command-backed server instead of running GGUF models in-app."
            )
        case .openAICompatibleHTTP:
            AppLocalization.string("Use live model discovery against the configured OpenAI API account.", default: "Use live model discovery against the configured OpenAI API account.")
        }
    }

    func modelTabDescription(for source: ModelServiceSource) -> String {
        switch source {
        case .openAICompatibleHTTP:
            AppLocalization.string(
                "Select the remote model exposed by the configured OpenAI-compatible provider.",
                default: "Select the remote model exposed by the configured OpenAI-compatible provider."
            )
        case .foundationModels:
            AppLocalization.string("Foundation Models uses Apple’s built-in framework and does not require choosing a model manually.", default: "Foundation Models uses Apple’s built-in framework and does not require choosing a model manually.")
        case .onDeviceModels:
            AppLocalization.string("Choose the active in-app model from the On-Device Models library.", default: "Choose the active in-app model from the On-Device Models library.")
        case .localModelServer:
            AppLocalization.string("Select or type the active model identifier exposed by your local model server.", default: "Select or type the active model identifier exposed by your local model server.")
        }
    }

    func showsConnectionSection(for source: ModelServiceSource) -> Bool {
        switch source {
        case .foundationModels:
            false
        case .onDeviceModels, .localModelServer, .openAICompatibleHTTP:
            true
        }
    }

    var foundationModelsFrameworkSummary: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "apple.intelligence")
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(AppLocalization.string("Foundation Model Framework", default: "Foundation Model Framework"))
                    .font(.subheadline.weight(.semibold))
                Text(AppLocalization.string("Managed automatically by Apple", default: "Managed automatically by Apple"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    func ensureSettings() {
        do {
            if settings == nil {
                _ = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
            }
            try LocalRuntimeLibraryService.ensureBootstrapData(modelContext: modelContext)
        } catch {
            loadError = error.localizedDescription
        }
    }

    var visionCapabilityToggle: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(
                AppLocalization.string("Vision Model", default: "Vision Model"),
                isOn: Binding(
                    get: { settings?.visionEnabled ?? false },
                    set: { newValue in
                        settings?.visionEnabled = newValue
                        settings?.updatedAt = .now
                        try? modelContext.save()
                    }
                )
            )

            Text(AppLocalization.string("When enabled, image attachments are sent natively to the model as base64-encoded images instead of being converted to text via OCR. Enable this for vision-capable models like GPT-4o, Claude, and Gemini.", default: "When enabled, image attachments are sent natively to the model as base64-encoded images instead of being converted to text via OCR. Enable this for vision-capable models like GPT-4o, Claude, and Gemini."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

}
