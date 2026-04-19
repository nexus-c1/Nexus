import SwiftUI
import SwiftData

struct OnDeviceModelsGalleryPickerWindowView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var records: [ModelServiceSettings]

    let encodedModel: String

    @State private var actionError: String?
    @State private var busyIdentifiers: Set<String> = []

    var body: some View {
        Group {
            if let model = decodedModel {
                NavigationStack {
                    HuggingFaceModelPickerSheet(
                        model: model,
                        busyIdentifiers: busyIdentifiers,
                        onClose: { dismiss() },
                        onSaveToLibrary: { file in
                            saveGallerySelection(model: model, file: file)
                        },
                        onDownloadAndUse: { file in
                            downloadInstallAndUseGallerySelection(model: model, file: file)
                        }
                    )
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Model Unavailable", default: "Model Unavailable"),
                    systemImage: "doc.questionmark",
                    description: Text(AppLocalization.string("Nexus could not load this model selection payload.", default: "Nexus could not load this model selection payload."))
                )
                .padding()
            }
        }
        .alert(
            AppLocalization.string("On-Device Models Error", default: "On-Device Models Error"),
            isPresented: Binding(
                get: { actionError != nil },
                set: { newValue in
                    if newValue == false {
                        actionError = nil
                    }
                }
            )
        ) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    private var decodedModel: HuggingFaceGalleryModel? {
        guard let data = encodedModel.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(HuggingFaceGalleryModel.self, from: data)
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func localizedRepositoryFileDetails(repositoryID: String, fileName: String) -> String {
        AppLocalization.format("%@ • %@", default: "%@ • %@", repositoryID, fileName)
    }

    private func saveGallerySelection(model: HuggingFaceGalleryModel, file: HuggingFaceGalleryFile) {
        do {
            let asset = try LocalRuntimeLibraryService.createDownloadEntry(
                displayName: file.displayName,
                runtimeModelIdentifier: file.runtimeModelIdentifier,
                downloadURL: file.downloadURL,
                sourceLabel: model.sourceLabel,
                detailsText: localizedRepositoryFileDetails(repositoryID: model.repositoryID, fileName: file.fileName),
                modelContext: modelContext
            )
            if let estimatedSize = file.sizeBytes {
                asset.expectedSizeBytes = estimatedSize
                try? modelContext.save()
            }
        } catch {
            presentActionError(error)
        }
    }

    private func downloadInstallAndUseGallerySelection(model: HuggingFaceGalleryModel, file: HuggingFaceGalleryFile) {
        do {
            let asset = try LocalRuntimeLibraryService.createDownloadEntry(
                displayName: file.displayName,
                runtimeModelIdentifier: file.runtimeModelIdentifier,
                downloadURL: file.downloadURL,
                sourceLabel: model.sourceLabel,
                detailsText: localizedRepositoryFileDetails(repositoryID: model.repositoryID, fileName: file.fileName),
                modelContext: modelContext
            )
            if let estimatedSize = file.sizeBytes {
                asset.expectedSizeBytes = estimatedSize
                try? modelContext.save()
            }

            busyIdentifiers.insert(asset.runtimeModelIdentifier)
            let executableHint = settings?.externalLocalEndpoint

            Task {
                defer {
                    Task { @MainActor in
                        busyIdentifiers.remove(asset.runtimeModelIdentifier)
                    }
                }

                do {
                    if asset.isInstalled == false {
                        if (asset.localFilePath ?? "").isEmpty {
                            try await LocalRuntimeLibraryService.downloadModel(asset, modelContext: modelContext)
                        }
                        try await LocalRuntimeLibraryService.installModel(
                            asset,
                            executablePathHint: executableHint,
                            modelContext: modelContext
                        )
                    }

                    if let settings {
                        try LocalRuntimeLibraryService.applyModel(asset, to: settings, modelContext: modelContext)
                    }
                } catch {
                    await MainActor.run {
                        presentActionError(error)
                    }
                }
            }
        } catch {
            presentActionError(error)
        }
    }

    private func presentActionError(_ error: Error) {
        guard shouldIgnoreCancellation(error) == false else {
            return
        }
        actionError = error.localizedDescription
    }

    private func shouldIgnoreCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return true
        }

        let normalized = nsError.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "cancelled" || normalized == "canceled"
    }
}
