import SwiftUI
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

extension OOBEFlowView {
#if os(macOS)
    var macOSToolbarProgress: some View {
        OOBEToolbarProgressControl(
            title: stepNumberText,
            progress: Double(appSetupStateStore.currentStep.rawValue + 1) / Double(totalSteps)
        )
        .fixedSize(horizontal: true, vertical: false)
    }
#endif

    func controlBar(settings: ModelServiceSettings) -> some View {
#if os(iOS)
        iosControlBar(settings: settings)
#else
        VStack(spacing: 0) {
            Divider()

            HStack(spacing: 12) {
                if showsPreviousButton {
                    Button(AppLocalization.string("Previous", default: "Previous")) {
                        appSetupStateStore.moveToPreviousStep()
                    }
                    .buttonStyle(.bordered)
                }

                Spacer(minLength: 0)

                Button(primaryButtonTitle) {
                    handleContinue()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isContinueDisabled(for: settings))
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
        }
        .background(.bar)
#endif
    }

#if os(iOS)
    func iosControlBar(settings: ModelServiceSettings) -> some View {
        VStack(spacing: 12) {
            Button(primaryButtonTitle) {
                handleContinue()
            }
            .buttonStyle(OOBEPrimaryCapsuleButtonStyle())
            .disabled(isContinueDisabled(for: settings))

            if showsPreviousButton {
                Button(AppLocalization.string("Previous", default: "Previous")) {
                    appSetupStateStore.moveToPreviousStep()
                }
                .buttonStyle(OOBESecondaryCapsuleButtonStyle())
            }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(Color.clear)
    }
#endif

    var primaryButtonTitle: String {
        switch appSetupStateStore.currentStep {
        case .finish:
            AppLocalization.string("Continue", default: "Continue")
        default:
            AppLocalization.string("Continue", default: "Continue")
        }
    }

    func handleContinue() {
        switch appSetupStateStore.currentStep {
        case .finish:
            appSetupStateStore.completeSetup()
        default:
            appSetupStateStore.moveToNextStep()
        }
    }

    func isContinueDisabled(for settings: ModelServiceSettings) -> Bool {
        switch appSetupStateStore.currentStep {
        case .welcome, .assistantName, .userName, .sync, .behavior, .discover, .finish:
            false
        case .policies:
            appSetupStateStore.policiesAccepted == false
        case .providerSource:
            appSetupStateStore.providerSourceSelected == false
        case .providerDetails:
            providerStepIsComplete(for: settings) == false
        }
    }

    var showsPreviousButton: Bool {
        appSetupStateStore.canMoveBackward && appSetupStateStore.currentStep != .finish
    }

    func providerStepIsComplete(for settings: ModelServiceSettings) -> Bool {
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
            settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
            URL(string: settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)) != nil &&
            providerVerificationState.isVerified
        case .foundationModels:
            foundationModelsIsReady
        case .onDeviceModels:
            selectedOnDeviceModel(for: settings)?.isInstalled == true &&
            providerVerificationState.isVerified
        case .localModelServer:
            settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false &&
            providerVerificationState.isVerified
        }
    }

    var foundationModelsIsReady: Bool {
#if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability {
            return true
        }
        return false
#else
        return false
#endif
    }
    var foundationModelsStatusText: String {
        #if canImport(FoundationModels)
        FoundationModelAvailability.describe(SystemLanguageModel.default.availability)
        #else
        FoundationModelAvailability.describeUnavailableInBuild()
        #endif
    }

    func ensureSettings() {
        guard settings == nil else {
            return
        }

        do {
            _ = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        } catch {
            setupLoadError = error.localizedDescription
        }
    }

    func refreshOpenAIModelsIfNeeded(force: Bool = false) async {
        guard let settings, settings.activeSource == .openAICompatibleHTTP else {
            await MainActor.run {
                availableOpenAIModels = []
                openAIModelLoadError = nil
                isLoadingOpenAIModels = false
            }
            return
        }

        let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard apiKey.isEmpty == false else {
            await MainActor.run {
                availableOpenAIModels = []
                openAIModelLoadError = AppLocalization.string("API key required to fetch models.", default: "API key required to fetch models.")
                isLoadingOpenAIModels = false
            }
            return
        }

        if force == false, availableOpenAIModels.isEmpty == false {
            return
        }

        await MainActor.run {
            isLoadingOpenAIModels = true
            openAIModelLoadError = nil
        }

        do {
            let models = try await fetchOpenAIModels(apiKey: apiKey, baseURL: baseURL)
            await MainActor.run {
                availableOpenAIModels = models
                isLoadingOpenAIModels = false
                if models.contains(settings.openAIModelIdentifier) == false, let first = models.first {
                    settings.openAIModelIdentifier = first
                    saveSettings()
                }
            }
        } catch {
            await MainActor.run {
                availableOpenAIModels = []
                openAIModelLoadError = error.localizedDescription
                isLoadingOpenAIModels = false
            }
        }
    }

    func fetchOpenAIModels(apiKey: String, baseURL: String) async throws -> [String] {
        let normalizedBaseURL = baseURL.isEmpty ? "https://api.openai.com/v1/" : baseURL
        guard let url = OpenAICompatibleEndpointResolver.modelsURL(baseURL: normalizedBaseURL) else {
            throw SettingsFetchError.invalidBaseURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "GET"
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SettingsFetchError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw SettingsFetchError.httpFailure(httpResponse.statusCode)
        }

        let payload = try JSONDecoder().decode(OpenAIModelListPayload.self, from: data)
        let models = payload.data.map(\.id).sorted()
        guard models.isEmpty == false else {
            throw SettingsFetchError.emptyCatalog
        }
        return models
    }

    @MainActor
    func verifyCurrentProvider(settings: ModelServiceSettings) async {
        providerVerificationState = .verifying
        do {
            switch settings.activeSource {
            case .openAICompatibleHTTP:
                try await ProviderConnectivityVerifier.verify(
                    source: .openAICompatibleHTTP,
                    baseURL: settings.openAIBaseURL,
                    apiKey: settings.openAIAPIKey,
                    modelIdentifier: settings.openAIModelIdentifier
                )
            case .localModelServer:
                try await ProviderConnectivityVerifier.verify(
                    source: .localModelServer,
                    baseURL: settings.externalLocalEndpoint,
                    apiKey: nil,
                    modelIdentifier: settings.externalLocalModelIdentifier
                )
            case .foundationModels:
                if foundationModelsIsReady == false {
                    throw ModelServiceError.foundationModelUnavailable(foundationModelsStatusText)
                }
            case .onDeviceModels:
                guard let model = selectedOnDeviceModel(for: settings),
                      model.isInstalled == true,
                      let localFilePath = model.localFilePath,
                      localFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                    throw ModelServiceError.missingModelIdentifier
                }
                try await ProviderConnectivityVerifier.verify(
                    source: .onDeviceModels,
                    baseURL: localFilePath,
                    apiKey: nil,
                    modelIdentifier: settings.appleManagedLocalModelIdentifier
                )
            }

            providerVerificationState = .verified
            lastVerifiedProviderSignature = providerVerificationSignature
        } catch {
            providerVerificationState = .failed(error.localizedDescription)
        }
    }

    @MainActor
    func autoVerifyCurrentProviderIfNeeded(settings: ModelServiceSettings) async {
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            guard settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                  settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                  OpenAICompatibleEndpointResolver.modelsURL(
                    baseURL: settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                  ) != nil else {
                providerVerificationState = .idle
                return
            }
        case .localModelServer:
            guard settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                providerVerificationState = .idle
                return
            }
        case .foundationModels:
            providerVerificationState = foundationModelsIsReady ? .verified : .failed(foundationModelsStatusText)
            lastVerifiedProviderSignature = foundationModelsIsReady ? providerVerificationSignature : nil
            return
        case .onDeviceModels:
            providerVerificationState = selectedOnDeviceModel(for: settings)?.isInstalled == true
                ? .verified
                : .idle
            lastVerifiedProviderSignature = providerVerificationState.isVerified ? providerVerificationSignature : nil
            return
        }

        guard lastVerifiedProviderSignature != providerVerificationSignature || providerVerificationState.isVerified == false else {
            return
        }

        try? await Task.sleep(for: .milliseconds(350))
        guard providerVerificationSignature == [
            settings.activeSource.rawValue,
            settings.openAIBaseURL,
            settings.openAIAPIKey,
            settings.openAIModelIdentifier,
            settings.externalLocalEndpoint,
            settings.externalLocalModelIdentifier,
            settings.foundationModelIdentifier,
            settings.appleManagedLocalModelIdentifier,
        ].joined(separator: "|") else {
            return
        }

        await verifyCurrentProvider(settings: settings)
    }

    func selectedOnDeviceModel(for settings: ModelServiceSettings) -> LocalRuntimeModelAsset? {
        let identifier = settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard identifier.isEmpty == false else {
            return nil
        }

        return localRuntimeModels.first(where: {
            $0.runtimeModelIdentifier.caseInsensitiveCompare(identifier) == .orderedSame
        })
    }

    func saveSettings() {
        settings?.updatedAt = .now
        try? modelContext.save()
    }

    func handleProviderIconTap() {
        providerImportTapCount += 1
        guard providerImportTapCount >= 10 else {
            return
        }

        providerImportTapCount = 0
        providerImportCode = ""
        providerImportStatusMessage = nil
        providerImportStatusIsError = false
        isShowingProviderImportSheet = true
    }

    @MainActor
    func applyImportedProviderConfiguration() {
        guard let settings else {
            providerImportStatusMessage = AppLocalization.string("Nexus could not load the current runtime settings.", default: "Nexus could not load the current runtime settings.")
            providerImportStatusIsError = true
            return
        }

        do {
            let payload = try RuntimeConfigurationTransferCodec.decode(providerImportCode)
            try RuntimeConfigurationTransferCodec.apply(payload, to: settings, modelContext: modelContext)
            appSetupStateStore.setProviderSourceSelected(true)
            providerImportStatusMessage = AppLocalization.string("Completed. The runtime configuration was applied.", default: "Completed. The runtime configuration was applied.")
            providerImportStatusIsError = false

            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(650))
                resetProviderImportSheet()

                let importedAppleLocalModelNeedsSetup =
                    payload.activeSource == .onDeviceModels &&
                    selectedOnDeviceModel(for: settings)?.isInstalled != true

                if importedAppleLocalModelNeedsSetup {
                    providerVerificationState = .idle
                    lastVerifiedProviderSignature = nil
                    appSetupStateStore.setCurrentStep(.providerDetails)
                } else {
                    providerVerificationState = .verified
                    lastVerifiedProviderSignature = providerVerificationSignature
                    appSetupStateStore.setCurrentStep(.assistantName)
                }
            }
        } catch {
            providerImportStatusMessage = error.localizedDescription
            providerImportStatusIsError = true
        }
    }

    func resetProviderImportSheet() {
        isShowingProviderImportSheet = false
        providerImportCode = ""
        providerImportStatusMessage = nil
        providerImportStatusIsError = false
    }

    func binding<Value>(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Value>,
        default defaultValue: Value
    ) -> Binding<Value> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                saveSettings()
            }
        )
    }

    func optionalStringBinding(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>
    ) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                settings[keyPath: keyPath] = trimmed.isEmpty ? nil : newValue
                saveSettings()
            }
        )
    }

    func boolBinding(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                saveSettings()
            }
        )
    }

    func chatNamingModeBinding(for settings: ModelServiceSettings) -> Binding<ChatNamingMode> {
        Binding(
            get: { ChatNamingMode(rawValue: settings.chatNamingModeRawValue ?? "") ?? .afterFirstMessage },
            set: { newValue in
                settings.chatNamingModeRawValue = newValue.rawValue
                saveSettings()
            }
        )
    }

    var displayedStepProgress: Double {
        displayedInlineProgress
    }

    var currentStepProgress: Double {
        Double(appSetupStateStore.currentStep.rawValue + 1) / Double(totalSteps)
    }
}
