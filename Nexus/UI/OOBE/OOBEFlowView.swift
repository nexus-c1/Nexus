import SwiftUI
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

struct OOBEFlowView: View {
    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var continuitySettingsStore: ContinuitySettingsStore
    @EnvironmentObject var appSetupStateStore: AppSetupStateStore
    @Query var records: [ModelServiceSettings]
    @Query var localRuntimeModels: [LocalRuntimeModelAsset]

    @State var availableOpenAIModels: [String] = []
    @State var isLoadingOpenAIModels = false
    @State var openAIModelLoadError: String?
    @State var setupLoadError: String?
    @State var displayedInlineProgress: Double = 0
    @State var displayedStep: AppSetupStateStore.Step = .welcome
    @State var pageTransitionDirection: OOBEPageTransitionDirection = .forward
    @State var providerVerificationState: ProviderVerificationState = .idle
    @State var lastVerifiedProviderSignature: String?
    @State var providerImportTapCount = 0
    @State var isShowingProviderImportSheet = false
    @State var providerImportCode = ""
    @State var providerImportStatusMessage: String?
    @State var providerImportStatusIsError = false

    let totalSteps = AppSetupStateStore.Step.allCases.count

    var body: some View {
        Group {
            if let settings {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        if showsInlineProgressHeader {
                            progressHeader
                        }
                        animatedPageContent(settings: settings)
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 28)
                    .padding(.bottom, scrollBottomPadding)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .modifier(OOBEBottomActionPresentationModifier(actions: { controlBar(settings: settings) }))
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Setup Unavailable", default: "Setup Unavailable"),
                    systemImage: "gear.badge.questionmark",
                    description: Text(setupLoadError ?? AppLocalization.string("Nexus could not load the setup configuration.", default: "Nexus could not load the setup configuration."))
                )
            }
        }
#if os(macOS)
        .toolbar {
            ToolbarItem(placement: .principal) {
                macOSToolbarProgress
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(removing: .title)
#endif
        .sheet(isPresented: $isShowingProviderImportSheet) {
            NavigationStack {
                OOBEProviderImportSheet(
                    code: $providerImportCode,
                    statusMessage: providerImportStatusMessage,
                    statusIsError: providerImportStatusIsError,
                    onCancel: resetProviderImportSheet,
                    onApply: {
                        applyImportedProviderConfiguration()
                    }
                )
            }
#if os(iOS)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
#endif
        }
        .task {
            ensureSettings()
        }
        .task(id: openAIModelFetchKey) {
            await refreshOpenAIModelsIfNeeded()
        }
        .onAppear {
            displayedInlineProgress = currentStepProgress
            displayedStep = appSetupStateStore.currentStep
        }
        .onChange(of: currentStepProgress) { _, newValue in
            withAnimation(.easeInOut(duration: 0.32)) {
                displayedInlineProgress = newValue
            }
        }
        .onChange(of: appSetupStateStore.currentStep) { oldValue, newValue in
            pageTransitionDirection = newValue.rawValue >= oldValue.rawValue ? .forward : .backward
            withAnimation(.easeInOut(duration: 0.34)) {
                displayedStep = newValue
            }
        }
        .onChange(of: providerVerificationSignature) { _, newValue in
            if lastVerifiedProviderSignature != newValue {
                providerVerificationState = .idle
            }
        }
        .task(id: providerVerificationSignature) {
            guard let settings else {
                return
            }
            await autoVerifyCurrentProviderIfNeeded(settings: settings)
        }
    }

    var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    var openAIModelFetchKey: String {
        guard let settings else {
            return "missing-settings"
        }

        return [
            settings.activeSource.rawValue,
            settings.openAIBaseURL,
            settings.openAIAPIKey,
        ].joined(separator: "|")
    }

    var stepNumberText: String {
        AppLocalization.format(
            "Step %lld of %lld",
            default: "Step %lld of %lld",
            appSetupStateStore.currentStep.rawValue + 1,
            totalSteps
        )
    }

    var providerVerificationSignature: String {
        guard let settings else {
            return "missing-settings"
        }

        return [
            settings.activeSource.rawValue,
            settings.openAIBaseURL,
            settings.openAIAPIKey,
            settings.openAIModelIdentifier,
            settings.externalLocalEndpoint,
            settings.externalLocalModelIdentifier,
            settings.foundationModelIdentifier,
            settings.appleManagedLocalModelIdentifier,
        ].joined(separator: "|")
    }

    var scrollBottomPadding: CGFloat {
#if os(iOS)
        showsPreviousButton ? 168 : 104
#else
        0
#endif
    }

    var showsInlineProgressHeader: Bool {
#if os(macOS)
        false
#else
        true
#endif
    }

    @ViewBuilder
    private func pageContent(for step: AppSetupStateStore.Step, settings: ModelServiceSettings) -> some View {
        switch step {
        case .welcome:
            OOBEWelcomePage()

        case .policies:
            OOBEPoliciesPage(
                isAccepted: Binding(
                    get: { appSetupStateStore.policiesAccepted },
                    set: { appSetupStateStore.setPoliciesAccepted($0) }
                )
            )

        case .providerSource:
            OOBEProviderSourcePage(
                selectedSource: Binding(
                    get: { appSetupStateStore.providerSourceSelected ? settings.activeSource : nil },
                    set: { newValue in
                        guard let newValue else {
                            return
                        }
                        if settings.activeSource != newValue {
                            settings.activeSource = newValue
                            saveSettings()
                        }
                        appSetupStateStore.setProviderSourceSelected(true)
                    }
                ),
                onIconTap: handleProviderIconTap
            )

        case .providerDetails:
            OOBEProviderPage(
                activeSource: binding(for: settings, keyPath: \.activeSource, default: .openAICompatibleHTTP),
                openAIBaseURL: binding(for: settings, keyPath: \.openAIBaseURL, default: "https://api.openai.com/v1/"),
                openAIAPIKey: binding(for: settings, keyPath: \.openAIAPIKey, default: ""),
                openAIModelIdentifier: binding(for: settings, keyPath: \.openAIModelIdentifier, default: "gpt-4o"),
                foundationModelIdentifier: binding(for: settings, keyPath: \.foundationModelIdentifier, default: "apple.foundation.default"),
                appleManagedLocalModelIdentifier: binding(for: settings, keyPath: \.appleManagedLocalModelIdentifier, default: ""),
                externalLocalEndpoint: binding(for: settings, keyPath: \.externalLocalEndpoint, default: ""),
                externalLocalModelIdentifier: binding(for: settings, keyPath: \.externalLocalModelIdentifier, default: ""),
                availableOpenAIModels: availableOpenAIModels,
                isLoadingOpenAIModels: isLoadingOpenAIModels,
                openAIModelLoadError: openAIModelLoadError,
                foundationModelsStatusText: foundationModelsStatusText,
                verificationState: providerVerificationState,
                refreshModels: {
                    Task { await refreshOpenAIModelsIfNeeded(force: true) }
                },
                onIconTap: handleProviderIconTap
            )

        case .assistantName:
            OOBEAssistantNamePage(
                assistantName: optionalStringBinding(for: settings, keyPath: \.preferredAssistantName)
            )

        case .userName:
            OOBEUserNamePage(
                userName: optionalStringBinding(for: settings, keyPath: \.preferredUserName)
            )

        case .sync:
            OOBESyncPage(
                handoffEnabled: Binding(
                    get: { continuitySettingsStore.handoffEnabled },
                    set: { continuitySettingsStore.setHandoffEnabled($0) }
                ),
                nearbyDiscoveryEnabled: Binding(
                    get: { continuitySettingsStore.nearbyDiscoveryEnabled },
                    set: { continuitySettingsStore.setNearbyDiscoveryEnabled($0) }
                ),
                iCloudStorageEnabled: Binding(
                    get: { continuitySettingsStore.iCloudStorageEnabled },
                    set: { continuitySettingsStore.setICloudStorageEnabled($0) }
                ),
                requiresRestartForCloudPreferenceChange: continuitySettingsStore.requiresRestartForCloudPreferenceChange
            )

        case .behavior:
            OOBEBehaviorPage(
                chatNamingMode: chatNamingModeBinding(for: settings),
                nodeNamingEnabled: boolBinding(for: settings, keyPath: \.nodeNamingEnabled, default: false)
            )

        case .discover:
            OOBEDiscoverPage()

        case .finish:
            OOBEFinishPage()
        }
    }

    private func animatedPageContent(settings: ModelServiceSettings) -> some View {
        ZStack(alignment: .topLeading) {
            pageContent(for: displayedStep, settings: settings)
                .id(displayedStep.rawValue)
                .transition(pageTransitionDirection.transition)
        }
    }

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(stepNumberText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

#if os(iOS)
            OOBEInlineProgressBar(
                progress: displayedStepProgress
            )
#else
            ProgressView(value: displayedStepProgress)
                .progressViewStyle(.linear)
#endif
        }
    }

}
