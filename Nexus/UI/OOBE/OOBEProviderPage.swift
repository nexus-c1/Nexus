import SwiftUI

struct OOBEProviderPage: View {
    @Binding var activeSource: ModelServiceSource
    @Binding var openAIBaseURL: String
    @Binding var openAIAPIKey: String
    @Binding var openAIModelIdentifier: String
    @Binding var foundationModelIdentifier: String
    @Binding var appleManagedLocalModelIdentifier: String
    @Binding var externalLocalEndpoint: String
    @Binding var externalLocalModelIdentifier: String

    let availableOpenAIModels: [String]
    let isLoadingOpenAIModels: Bool
    let openAIModelLoadError: String?
    let foundationModelsStatusText: String
    let verificationState: ProviderVerificationState
    let refreshModels: () -> Void
    let onIconTap: () -> Void

    var body: some View {
        OOBEPageContainer(
            icon: .system("brain.head.profile"),
            title: activeSource.oobeDetailTitle,
            subtitle: activeSource.oobeDetailSubtitle,
            onIconTap: onIconTap
        ) {
            providerEssentials
        }
    }

    @ViewBuilder
    private var providerEssentials: some View {
        switch activeSource {
        case .openAICompatibleHTTP:
            VStack(alignment: .leading, spacing: 14) {
                TextField(
                    AppLocalization.string("Base URL", default: "Base URL"),
                    text: $openAIBaseURL
                )
                .textFieldStyle(.roundedBorder)
#if !os(macOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif

                SecureField(
                    AppLocalization.string("API Key", default: "API Key"),
                    text: $openAIAPIKey
                )
                .textFieldStyle(.roundedBorder)
#if !os(macOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(AppLocalization.string("Model", default: "Model"))
                            .font(.headline)
                        Spacer()
                        Button(AppLocalization.string("Refresh Models", default: "Refresh Models"), action: refreshModels)
                            .buttonStyle(.bordered)
                            .disabled(isLoadingOpenAIModels)
                    }

                    if availableOpenAIModels.isEmpty {
                        TextField(
                            AppLocalization.string("Model Identifier", default: "Model Identifier"),
                            text: $openAIModelIdentifier
                        )
                        .textFieldStyle(.roundedBorder)
                    } else {
                        Picker("", selection: $openAIModelIdentifier) {
                            ForEach(availableOpenAIModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }

                    Text(openAIModelLoadError ?? AppLocalization.string("Enter your API key, refresh the provider catalog if needed, and choose the model you want Nexus to use.", default: "Enter your API key, refresh the provider catalog if needed, and choose the model you want Nexus to use."))
                        .foregroundStyle(.secondary)

                    verificationStatusRow
                }
            }

        case .foundationModels:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "apple.intelligence")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(
                            Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppLocalization.string("Foundation Model Framework", default: "Foundation Model Framework"))
                            .font(.subheadline.weight(.semibold))
                        Text(AppLocalization.string("Managed automatically by Apple", default: "Managed automatically by Apple"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )

                Text(foundationModelsStatusText)
                    .foregroundStyle(.secondary)
            }

        case .onDeviceModels:
            OOBEOnDeviceModelsSetupPage(
                selectedModelIdentifier: $appleManagedLocalModelIdentifier
            )

        case .localModelServer:
            VStack(alignment: .leading, spacing: 12) {
                TextField(
                    AppLocalization.string("Ollama Command", default: "Ollama Command"),
                    text: $externalLocalEndpoint
                )
                .textFieldStyle(.roundedBorder)
#if !os(macOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif

                TextField(
                    AppLocalization.string("Model Identifier", default: "Model Identifier"),
                    text: $externalLocalModelIdentifier
                )
                .textFieldStyle(.roundedBorder)

                Text(AppLocalization.string("Use the Ollama command path you want Nexus to launch, or leave it blank for auto-detection. Then enter the model identifier exposed by your local model server.", default: "Use the Ollama command path you want Nexus to launch, or leave it blank for auto-detection. Then enter the model identifier exposed by your local model server."))
                    .foregroundStyle(.secondary)

                verificationStatusRow
            }
        }
    }

    private var verificationStatusRow: some View {
        HStack(spacing: 10) {
            if verificationState == .verifying {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: verificationState.isVerified ? "checkmark.circle.fill" : "clock.badge.exclamationmark")
                    .foregroundStyle(verificationState.isVerified ? .green : .secondary)
            }

            if let message = verificationState.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(verificationState.isVerified ? .green : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
