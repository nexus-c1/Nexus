import SwiftUI
import SwiftData

struct OOBEOnDeviceModelsSetupPage: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\LocalRuntimeModelAsset.updatedAt, order: .reverse)]) private var runtimeModels: [LocalRuntimeModelAsset]

    @Binding var selectedModelIdentifier: String

    @State private var gallerySearchText = ""
    @State private var galleryResults: [HuggingFaceGalleryModel] = []
    @State private var isLoadingGallery = false
    @State private var selectedGalleryModel: HuggingFaceGalleryModel?
    @State private var trackedAssetID: UUID?
    @State private var actionError: String?
    @State private var busyModelIDs: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            stageContent
        }
        .task(id: selectedModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)) {
            autoStartImportedSelectionIfNeeded()
        }
        .task {
            await loadGallery(query: gallerySearchText)
        }
        .task(id: gallerySearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
            try? await Task.sleep(for: .milliseconds(250))
            guard Task.isCancelled == false else {
                return
            }
            await loadGallery(query: gallerySearchText)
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

    @ViewBuilder
    private var stageContent: some View {
        if let asset = trackedAsset {
            OOBEOnDeviceModelsProgressView(
                asset: asset,
                onBack: {
                    trackedAssetID = nil
                },
                onPause: {
                    pauseDownload(asset)
                },
                onResume: {
                    resumeDownload(asset)
                }
            )
        } else if let selectedGalleryModel {
            OOBEOnDeviceModelsFilePickerView(
                model: selectedGalleryModel,
                installedIdentifier: selectedModelIdentifier,
                runtimeModels: runtimeModels,
                onBack: {
                    self.selectedGalleryModel = nil
                },
                onChooseFile: { file in
                    beginDownloadFlow(model: selectedGalleryModel, file: file)
                }
            )
        } else {
            OOBEOnDeviceModelsGalleryView(
                searchText: $gallerySearchText,
                isLoadingGallery: isLoadingGallery,
                models: galleryResults,
                onChooseModel: { model in
                    selectedGalleryModel = model
                }
            )
        }
    }

    private var trackedAsset: LocalRuntimeModelAsset? {
        guard let trackedAssetID else {
            return nil
        }
        return runtimeModels.first(where: { $0.id == trackedAssetID })
    }

    private func autoStartImportedSelectionIfNeeded() {
        guard trackedAssetID == nil else {
            return
        }

        let identifier = selectedModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard identifier.isEmpty == false,
              let asset = runtimeModels.first(where: {
                  $0.runtimeModelIdentifier.caseInsensitiveCompare(identifier) == .orderedSame
              }),
              asset.isInstalled == false else {
            return
        }

        trackedAssetID = asset.id
        runDownloadInstallSelectionFlow(for: asset)
    }

    @MainActor
    private func loadGallery(query: String) async {
        isLoadingGallery = true
        defer { isLoadingGallery = false }

        do {
            galleryResults = try await HuggingFaceModelGalleryService.searchModels(query: query, limit: 18)
        } catch {
            presentActionErrorIfNeeded(error)
        }
    }

    private func beginDownloadFlow(model: HuggingFaceGalleryModel, file: HuggingFaceGalleryFile) {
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

            trackedAssetID = asset.id

            if asset.isInstalled {
                selectedModelIdentifier = asset.runtimeModelIdentifier
                return
            }

            runDownloadInstallSelectionFlow(for: asset)
        } catch {
            presentActionErrorIfNeeded(error)
        }
    }

    private func pauseDownload(_ asset: LocalRuntimeModelAsset) {
        Task {
            await LocalRuntimeLibraryService.pauseDownload(asset, modelContext: modelContext)
        }
    }

    private func resumeDownload(_ asset: LocalRuntimeModelAsset) {
        runDownloadInstallSelectionFlow(for: asset)
    }

    private func waitForDownloadCompletion(of model: LocalRuntimeModelAsset) async throws -> Bool {
        while (model.localFilePath ?? "").isEmpty {
            try Task.checkCancellation()
            if model.installState == .failed {
                throw NSError(
                    domain: "LocalRuntimeDownload",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: model.downloadError ?? AppLocalization.string("The model download failed.", default: "The model download failed.")]
                )
            }
            if model.installState == .paused {
                return false
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        return true
    }

    private func localizedRepositoryFileDetails(repositoryID: String, fileName: String) -> String {
        AppLocalization.format("%@ • %@", default: "%@ • %@", repositoryID, fileName)
    }

    private func runDownloadInstallSelectionFlow(for asset: LocalRuntimeModelAsset) {
        guard busyModelIDs.contains(asset.id) == false else {
            return
        }

        busyModelIDs.insert(asset.id)
        Task {
            defer {
                Task { @MainActor in
                    busyModelIDs.remove(asset.id)
                }
            }

            do {
                if (asset.localFilePath ?? "").isEmpty {
                    if asset.installState == .paused {
                        try await LocalRuntimeLibraryService.resumeDownload(asset, modelContext: modelContext)
                    } else {
                        try await LocalRuntimeLibraryService.downloadModel(asset, modelContext: modelContext)
                    }
                    let completed = try await waitForDownloadCompletion(of: asset)
                    guard completed else {
                        return
                    }
                }

                try await LocalRuntimeLibraryService.installModel(
                    asset,
                    executablePathHint: nil,
                    modelContext: modelContext
                )

                await MainActor.run {
                    selectedModelIdentifier = asset.runtimeModelIdentifier
                }
            } catch {
                await MainActor.run {
                    presentActionErrorIfNeeded(error)
                }
            }
        }
    }

    @MainActor
    private func presentActionErrorIfNeeded(_ error: Error) {
        guard isExpectedControlFlowError(error) == false else {
            return
        }
        actionError = error.localizedDescription
    }

    private func isExpectedControlFlowError(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return true
        }

        let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return message == "cancelled" || message == "canceled"
    }
}

private struct OOBEOnDeviceModelsGalleryView: View {
    @Binding var searchText: String
    let isLoadingGallery: Bool
    let models: [HuggingFaceGalleryModel]
    let onChooseModel: (HuggingFaceGalleryModel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            searchBar

            if isLoadingGallery && models.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(AppLocalization.string("Loading Hugging Face models…", default: "Loading Hugging Face models…"))
                        .foregroundStyle(.secondary)
                }
            } else if models.isEmpty {
                ContentUnavailableView(
                    AppLocalization.string("No Models Found", default: "No Models Found"),
                    systemImage: "magnifyingglass",
                    description: Text(AppLocalization.string("Try a different search term to find GGUF models from Hugging Face.", default: "Try a different search term to find GGUF models from Hugging Face."))
                )
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(models, id: \.id) { model in
                        HuggingFaceGalleryModelRow(model: model) {
                            onChooseModel(model)
                        }
                    }
                }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(
                AppLocalization.string("Search Hugging Face models", default: "Search Hugging Face models"),
                text: $searchText
            )
#if !os(macOS)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
#endif

            if searchText.isEmpty == false {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct OOBEOnDeviceModelsFilePickerView: View {
    let model: HuggingFaceGalleryModel
    let installedIdentifier: String
    let runtimeModels: [LocalRuntimeModelAsset]
    let onBack: () -> Void
    let onChooseFile: (HuggingFaceGalleryFile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: onBack) {
                Label(AppLocalization.string("Back to Models", default: "Back to Models"), systemImage: "chevron.left")
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                Text(model.title)
                    .font(.title3.weight(.semibold))
                Text(model.repositoryID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(model.detailsText.isEmpty ? model.summary : model.detailsText)
                    .foregroundStyle(.secondary)
            }

            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(model.supportedFiles, id: \.id) { file in
                    OOBEOnDeviceModelsFileRow(
                        file: file,
                        state: fileState(for: file),
                        isSelected: installedIdentifier == file.runtimeModelIdentifier,
                        onTap: {
                            onChooseFile(file)
                        }
                    )
                }
            }
        }
    }

    private func fileState(for file: HuggingFaceGalleryFile) -> OOBEOnDeviceModelsFileState {
        if let asset = runtimeModels.first(where: { $0.runtimeModelIdentifier == file.runtimeModelIdentifier }) {
            return .asset(asset)
        }
        return .ready
    }
}

private struct OOBEOnDeviceModelsProgressView: View {
    let asset: LocalRuntimeModelAsset
    let onBack: () -> Void
    let onPause: () -> Void
    let onResume: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: onBack) {
                Label(AppLocalization.string("Back to Files", default: "Back to Files"), systemImage: "chevron.left")
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 8) {
                Text(asset.displayName)
                    .font(.title3.weight(.semibold))
                Text(asset.runtimeModelIdentifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(statusDescription)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                OOBEOnDeviceModelsProgressBar(progress: progressValue)

                HStack {
                    Text(sizeProgressText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let downloadError = asset.downloadError, downloadError.isEmpty == false {
                Label(downloadError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            actionRow
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    @ViewBuilder
    private var actionRow: some View {
        if asset.isInstalled {
            Label(AppLocalization.string("Successfully installed.", default: "Successfully installed."), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if asset.installState == .downloading {
            Button(AppLocalization.string("Stop Download", default: "Stop Download"), action: onPause)
                .buttonStyle(.borderedProminent)
        } else if asset.installState == .paused {
            Button(AppLocalization.string("Resume Download", default: "Resume Download"), action: onResume)
                .buttonStyle(.borderedProminent)
        } else if asset.installState == .failed {
            Button(AppLocalization.string("Resume Download", default: "Resume Download"), action: onResume)
                .buttonStyle(.borderedProminent)
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }

    private var progressValue: Double? {
        if asset.isInstalled {
            return 1
        }
        return asset.expectedSizeBytes == nil ? nil : asset.downloadProgress
    }

    private var sizeProgressText: String {
        if progressValue == nil {
            return AppLocalization.string("Preparing download…", default: "Preparing download…")
        }
        if let expected = asset.expectedSizeBytes, expected > 0 {
            return AppLocalization.format(
                "%@ of %@",
                default: "%@ of %@",
                LocalRuntimeLibraryService.formattedByteCount(asset.downloadedBytes),
                LocalRuntimeLibraryService.formattedByteCount(expected)
            )
        }
        if asset.downloadedBytes > 0 {
            return LocalRuntimeLibraryService.formattedByteCount(asset.downloadedBytes)
        }
        return AppLocalization.string("Preparing download…", default: "Preparing download…")
    }

    private var statusDescription: String {
        switch asset.installState {
        case .available:
            if asset.isInstalled {
                AppLocalization.string("The selected model is installed and ready for On-Device Models.", default: "The selected model is installed and ready for On-Device Models.")
            } else {
                AppLocalization.string("Preparing the selected model for download.", default: "Preparing the selected model for download.")
            }
        case .downloading:
            if (asset.localFilePath ?? "").isEmpty == false {
                AppLocalization.string("Download finished. Installing the model now.", default: "Download finished. Installing the model now.")
            } else {
                AppLocalization.string("Downloading the selected GGUF file from Hugging Face.", default: "Downloading the selected GGUF file from Hugging Face.")
            }
        case .paused:
            AppLocalization.string("Download paused. Resume when you are ready.", default: "Download paused. Resume when you are ready.")
        case .installed:
            AppLocalization.string("Installation passed and the model is selected for On-Device Models.", default: "Installation passed and the model is selected for On-Device Models.")
        case .failed:
            AppLocalization.string("Download or installation needs attention before you can continue.", default: "Download or installation needs attention before you can continue.")
        }
    }
}

private struct OOBEOnDeviceModelsFileRow: View {
    let file: HuggingFaceGalleryFile
    let state: OOBEOnDeviceModelsFileState
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(file.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let quantizationLabel = file.quantizationLabel {
                            Text(quantizationLabel)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.15), in: Capsule())
                                .foregroundStyle(.blue)
                        }
                    }

                    Text(file.relativePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        if let sizeBytes = file.sizeBytes {
                            Label(LocalRuntimeLibraryService.formattedByteCount(sizeBytes), systemImage: "internaldrive")
                        }
                        Text(state.label)
                    }
                    .font(.caption)
                    .foregroundStyle(state.tint)
                }

                Spacer(minLength: 12)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private enum OOBEOnDeviceModelsFileState {
    case ready
    case asset(LocalRuntimeModelAsset)

    var label: String {
        switch self {
        case .ready:
            AppLocalization.string("Choose", default: "Choose")
        case .asset(let asset):
            asset.installStateLabel
        }
    }

    var tint: Color {
        switch self {
        case .ready:
            .secondary
        case .asset(let asset):
            asset.installStateTint
        }
    }
}

private struct OOBEOnDeviceModelsProgressBar: View {
    let progress: Double?
    @State private var animate = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.secondary.opacity(0.18))

                if let progress {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor.opacity(0.72), Color.accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geometry.size.width * min(max(progress, 0), 1)))
                } else {
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.opacity(0.9))
                        .frame(width: max(56, geometry.size.width * 0.22))
                        .offset(x: animate ? max(0, geometry.size.width * 0.78) : 0)
                        .animation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true), value: animate)
                }
            }
        }
        .frame(height: 8)
        .onAppear {
            animate = progress == nil
        }
        .onChange(of: progress == nil) { _, isIndeterminate in
            animate = isIndeterminate
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.string("Download Progress", default: "Download Progress"))
    }
}
