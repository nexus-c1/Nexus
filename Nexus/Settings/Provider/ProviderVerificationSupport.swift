import SwiftUI
import OSLog
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

enum ProviderVerificationState: Equatable {
    case idle
    case verifying
    case verified
    case failed(String)

    var message: String? {
        switch self {
        case .idle:
            AppLocalization.string("Waiting for a valid provider configuration.", default: "Waiting for a valid provider configuration.")
        case .verifying:
            AppLocalization.string("Checking provider connectivity…", default: "Checking provider connectivity…")
        case .verified:
            AppLocalization.string("Provider verified and ready to use.", default: "Provider verified and ready to use.")
        case .failed(let error):
            error
        }
    }

    var isVerified: Bool {
        if case .verified = self {
            return true
        }
        return false
    }
}

extension SettingsView {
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

    var foundationModelsStatusText: String {
#if canImport(FoundationModels)
        FoundationModelAvailability.describe(SystemLanguageModel.default.availability)
#else
        FoundationModelAvailability.describeUnavailableInBuild()
#endif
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

    func providerRequiresVerification(_ source: ModelServiceSource) -> Bool {
        switch source {
        case .openAICompatibleHTTP, .localModelServer, .onDeviceModels:
            true
        case .foundationModels:
            false
        }
    }

    var providerVerificationStatusRow: some View {
        HStack(spacing: 10) {
            if providerVerificationState == .verifying {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: providerVerificationState.isVerified ? "checkmark.circle.fill" : "clock.badge.exclamationmark")
                    .foregroundStyle(providerVerificationState.isVerified ? .green : .secondary)
            }

            if let message = providerVerificationState.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(providerVerificationState.isVerified ? .green : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @MainActor
    func verifyProviderConnectivity(
        source: ModelServiceSource,
        baseURL: String,
        apiKey: String?,
        modelIdentifier: String
    ) async {
        providerVerificationState = .verifying
        do {
            try await ProviderConnectivityVerifier.verify(
                source: source,
                baseURL: baseURL,
                apiKey: apiKey,
                modelIdentifier: modelIdentifier
            )
            providerVerificationState = .verified
            lastVerifiedProviderSignature = providerVerificationSignature
        } catch {
            providerVerificationState = .failed(error.localizedDescription)
        }
    }

    @MainActor
    func autoVerifyProviderIfNeeded(settings: ModelServiceSettings) async {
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
            guard settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                providerVerificationState = .idle
                return
            }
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

        let source = settings.activeSource
        let baseURL: String
        switch source {
        case .localModelServer:
            baseURL = settings.externalLocalEndpoint
        case .onDeviceModels:
            let selectedIdentifier = settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            baseURL = localRuntimeModels.first(where: {
                $0.runtimeModelIdentifier.caseInsensitiveCompare(selectedIdentifier) == .orderedSame
            })?.localFilePath ?? ""
        case .openAICompatibleHTTP, .foundationModels:
            baseURL = settings.openAIBaseURL
        }
        let apiKey = source == .openAICompatibleHTTP ? settings.openAIAPIKey : nil
        let modelIdentifier: String
        switch source {
        case .localModelServer:
            modelIdentifier = settings.externalLocalModelIdentifier
        case .onDeviceModels:
            modelIdentifier = settings.appleManagedLocalModelIdentifier
        case .openAICompatibleHTTP, .foundationModels:
            modelIdentifier = settings.openAIModelIdentifier
        }
        await verifyProviderConnectivity(
            source: source,
            baseURL: baseURL,
            apiKey: apiKey,
            modelIdentifier: modelIdentifier
        )
    }

    func refreshOpenAIModelsIfNeeded(force: Bool = false) async {
        guard let settings, settings.activeSource == .openAICompatibleHTTP else {
            Self.logger.debug("Skipping model refresh because active source is not OpenAI-compatible HTTP.")
            await MainActor.run {
                availableOpenAIModels = []
                openAIModelLoadError = nil
                isLoadingOpenAIModels = false
            }
            return
        }

        let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)

        Self.logger.debug(
            "Starting model refresh. force=\(force, privacy: .public), baseURL=\(baseURL.isEmpty ? "<default>" : baseURL, privacy: .public), hasAPIKey=\((!apiKey.isEmpty), privacy: .public)"
        )

        guard !apiKey.isEmpty else {
            Self.logger.error("Model refresh aborted because API key is empty.")
            await MainActor.run {
                availableOpenAIModels = []
                openAIModelLoadError = AppLocalization.string("API key required to fetch models.", default: "API key required to fetch models.")
                isLoadingOpenAIModels = false
            }
            return
        }

        if !force, !availableOpenAIModels.isEmpty {
            Self.logger.debug("Skipping model refresh because cached models already exist and force is false.")
            return
        }

        await MainActor.run {
            isLoadingOpenAIModels = true
            openAIModelLoadError = nil
        }

        do {
            let models = try await fetchOpenAIModels(apiKey: apiKey, baseURL: baseURL)
            let currentSettings = settings
            Self.logger.debug("Model refresh completed successfully with \(models.count, privacy: .public) models.")
            await MainActor.run {
                availableOpenAIModels = models
                isLoadingOpenAIModels = false
                if !models.contains(currentSettings.openAIModelIdentifier), let first = models.first {
                    currentSettings.openAIModelIdentifier = first
                    currentSettings.updatedAt = .now
                    try? modelContext.save()
                }
            }
        } catch {
            Self.logger.error("Model refresh failed with error: \(error.localizedDescription, privacy: .public)")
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
            Self.logger.error("Model list fetch failed because base URL is invalid: \(normalizedBaseURL, privacy: .public)")
            throw SettingsFetchError.invalidBaseURL
        }

        var request = URLRequest(url: url)
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "GET"
        request.timeoutInterval = 30

        Self.logger.debug("Requesting model list from \(url.absoluteString, privacy: .public)")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                Self.logger.error("Model list fetch returned a non-HTTP response.")
                throw SettingsFetchError.invalidResponse
            }

            let responsePreview = String(data: data.prefix(400), encoding: .utf8) ?? "<non-utf8>"
            Self.logger.debug(
                "Model list response status=\(httpResponse.statusCode, privacy: .public), bytes=\(data.count, privacy: .public), preview=\(responsePreview, privacy: .public)"
            )

            guard (200..<300).contains(httpResponse.statusCode) else {
                throw SettingsFetchError.httpFailure(httpResponse.statusCode)
            }

            let payload = try JSONDecoder().decode(OpenAIModelListPayload.self, from: data)
            let models = payload.data
                .map(\.id)
                .sorted()

            guard !models.isEmpty else {
                Self.logger.error("Decoded an empty model list from provider response.")
                throw SettingsFetchError.emptyCatalog
            }

            Self.logger.debug(
                "Decoded \(payload.data.count, privacy: .public) models from payload and exposing \(models.count, privacy: .public) model IDs."
            )
            return models
        } catch {
            Self.logger.error("Model list request threw error: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }
}
