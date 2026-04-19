import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct OnDeviceModelsSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif
    @Query private var records: [ModelServiceSettings]
    @Query(sort: [SortDescriptor(\LocalRuntimeModelAsset.updatedAt, order: .reverse)]) private var runtimeModels: [LocalRuntimeModelAsset]

    let wrapsInNavigationStack: Bool

    @State private var actionError: String?
    @State private var isImportingModel = false
    @State private var isShowingDownloadEditor = false
    @State private var isRunningBootstrap = false
    @State private var isLoadingGallery = false
    @State private var busyModelIDs: Set<UUID> = []
    @State private var gallerySearchText = ""
    @State private var galleryResults: [HuggingFaceGalleryModel] = []
    @State private var downloadDraft = OnDeviceModelsDownloadDraft()
    @State private var selectedGalleryModel: HuggingFaceGalleryModel?
    @State private var pendingModelRemoval: LocalRuntimeModelAsset?
    @State private var pendingModelUninstall: LocalRuntimeModelAsset?
    init(wrapsInNavigationStack: Bool) {
        self.wrapsInNavigationStack = wrapsInNavigationStack
    }

    var body: some View {
        Group {
            if wrapsInNavigationStack {
                NavigationStack {
                    pageContent
                }
            } else {
                pageContent
            }
        }
        .sheet(isPresented: $isShowingDownloadEditor) {
            NavigationStack {
                OnDeviceModelsDownloadEditor(
                    draft: $downloadDraft,
                    onCancel: {
                        isShowingDownloadEditor = false
                    },
                    onSave: {
                        saveDownloadDraft()
                    }
                )
            }
#if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
#endif
        }
        #if !os(macOS)
        .sheet(item: $selectedGalleryModel) { model in
            NavigationStack {
                HuggingFaceModelPickerSheet(
                    model: model,
                    busyIdentifiers: busyRuntimeModelIdentifiers,
                    onClose: {
                        selectedGalleryModel = nil
                    },
                    onSaveToLibrary: { file in
                        saveGallerySelection(model: model, file: file)
                    },
                    onDownloadAndUse: { file in
                        selectedGalleryModel = nil
                        downloadInstallAndUseGallerySelection(model: model, file: file)
                    }
                )
            }
#if os(iOS)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
#endif
        }
        #endif
        .fileImporter(
            isPresented: $isImportingModel,
            allowedContentTypes: [.data]
        ) { result in
            handleImportResult(result)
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
        .alert(
            AppLocalization.string("Uninstall Model?", default: "Uninstall Model?"),
            isPresented: Binding(
                get: { pendingModelUninstall != nil },
                set: { newValue in
                    if newValue == false {
                        pendingModelUninstall = nil
                    }
                }
            ),
            presenting: pendingModelUninstall
        ) { model in
            Button(AppLocalization.string("Uninstall", default: "Uninstall"), role: .destructive) {
                uninstallModel(model)
            }
            Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel) {
                pendingModelUninstall = nil
            }
        } message: { model in
            Text(
                AppLocalization.format(
                    "Remove the local file for \"%@\"? Download entries can be installed again later.",
                    default: "Remove the local file for \"%@\"? Download entries can be installed again later.",
                    model.displayName
                )
            )
        }
        .alert(
            AppLocalization.string("Remove Model?", default: "Remove Model?"),
            isPresented: Binding(
                get: { pendingModelRemoval != nil },
                set: { newValue in
                    if newValue == false {
                        pendingModelRemoval = nil
                    }
                }
            ),
            presenting: pendingModelRemoval
        ) { model in
            Button(AppLocalization.string("Remove", default: "Remove"), role: .destructive) {
                removeModel(model)
            }
            Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel) {
                pendingModelRemoval = nil
            }
        } message: { model in
            Text(
                AppLocalization.format(
                    "Remove \"%@\" from the on-device models library?",
                    default: "Remove \"%@\" from the on-device models library?",
                    model.displayName
                )
            )
        }
    }

    private var pageContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                OnDeviceModelsHeroCard(
                    isActiveProvider: settings?.activeSource == .onDeviceModels,
                    activeSourceName: activeSourceName,
                    activeModelName: activeModelName,
                    storageFootprint: LocalRuntimeLibraryService.formattedByteCount(storageFootprint),
                    installedCount: installedModels.count
                )

                quickActionsCard
                galleryCard
                modelsCard
            }
            .padding()
        }
        .navigationTitle(AppLocalization.string("On-Device Models", default: "On-Device Models"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task {
            await bootstrap()
        }
        .task(id: gallerySearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) {
            await refreshGallery()
        }
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func localizedRepositoryFileDetails(repositoryID: String, fileName: String) -> String {
        AppLocalization.format(
            "%@ • %@",
            default: "%@ • %@",
            repositoryID,
            fileName
        )
    }

    private var activeSourceName: String {
        AppLocalization.string("In-App Models", default: "In-App Models")
    }

    private var activeModelName: String {
        guard let settings else {
            return AppLocalization.string("Not configured", default: "Not configured")
        }
        let identifier = settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if let model = runtimeModels.first(where: {
            $0.runtimeModelIdentifier.caseInsensitiveCompare(identifier) == .orderedSame
        }) {
            return model.displayName
        }
        return identifier.isEmpty ? AppLocalization.string("Not configured", default: "Not configured") : identifier
    }

    private var installedModels: [LocalRuntimeModelAsset] {
        runtimeModels.filter(\.isInstalled)
    }

    private var downloadableModels: [LocalRuntimeModelAsset] {
        runtimeModels.filter { $0.isInstalled == false }
    }

    private var busyRuntimeModelIdentifiers: Set<String> {
        Set(
            runtimeModels
                .filter { busyModelIDs.contains($0.id) || $0.installState == .downloading }
                .map(\.runtimeModelIdentifier)
        )
    }

    private var hasActiveDownloads: Bool {
        runtimeModels.contains { model in
            model.installState == .downloading && (model.localFilePath ?? "").isEmpty
        }
    }

    private var storageFootprint: Int64 {
        LocalRuntimeLibraryService.storageFootprint(for: installedModels)
    }

    @ViewBuilder
    private var quickActionButtons: some View {
        Button {
            isImportingModel = true
        } label: {
            Label(AppLocalization.string("Import", default: "Import"), systemImage: "square.and.arrow.down")
        }
        .buttonStyle(.borderedProminent)

        Button {
            downloadDraft = OnDeviceModelsDownloadDraft()
            isShowingDownloadEditor = true
        } label: {
            Label(AppLocalization.string("Add Link", default: "Add Link"), systemImage: "arrow.down.circle")
        }
        .buttonStyle(.bordered)

        Button {
            startParallelDownloadsForAvailableModels()
        } label: {
            if hasActiveDownloads {
                Label(AppLocalization.string("Downloading…", default: "Downloading…"), systemImage: "arrow.down.circle.fill")
            } else {
                Label(AppLocalization.string("Download All", default: "Download All"), systemImage: "tray.and.arrow.down.fill")
            }
        }
        .buttonStyle(.bordered)
        .disabled(hasActiveDownloads || modelsReadyForDownload.isEmpty)
    }

    private var modelsReadyForDownload: [LocalRuntimeModelAsset] {
        downloadableModels.filter { model in
            (model.downloadURL ?? "").isEmpty == false &&
            (model.localFilePath ?? "").isEmpty &&
            busyModelIDs.contains(model.id) == false
        }
    }

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardHeader(
                title: AppLocalization.string("Library Actions", default: "Library Actions"),
                subtitle: AppLocalization.string(
                    "Import a local GGUF file, browse Hugging Face, or create a direct-download entry for the in-app on-device models library.",
                    default: "Import a local GGUF file, browse Hugging Face, or create a direct-download entry for the in-app on-device models library."
                )
            )

            ViewThatFits {
                HStack(spacing: 12) { quickActionButtons }
                VStack(alignment: .leading, spacing: 10) { quickActionButtons }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.secondary.opacity(0.12), lineWidth: 1)
        )
    }

    private var galleryCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardHeader(
                title: AppLocalization.string("Hugging Face Gallery", default: "Hugging Face Gallery"),
                subtitle: AppLocalization.string(
                    "Browse GGUF repositories, pick a weight file, then download, install, and apply it directly into On-Device Models.",
                    default: "Browse GGUF repositories, pick a weight file, then download, install, and apply it directly into On-Device Models."
                )
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(
                        AppLocalization.string("Search models, repos, or families", default: "Search models, repos, or families"),
                        text: $gallerySearchText
                    )
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif

                    if gallerySearchText.isEmpty == false {
                        Button {
                            gallerySearchText = ""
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

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(gallerySuggestions, id: \.self) { suggestion in
                            Button {
                                gallerySearchText = suggestion
                            } label: {
                                Text(suggestion)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            if isLoadingGallery, galleryResults.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(AppLocalization.string("Loading the Hugging Face gallery…", default: "Loading the Hugging Face gallery…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if galleryResults.isEmpty {
                ContentUnavailableView(
                    AppLocalization.string("No Gallery Results", default: "No Gallery Results"),
                    systemImage: "shippingbox",
                    description: Text(
                        AppLocalization.string(
                            "Try another search term, or clear the search to browse top downloaded GGUF repositories.",
                            default: "Try another search term, or clear the search to browse top downloaded GGUF repositories."
                        )
                    )
                )
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 12) {
                    ForEach(galleryResults, id: \.id) { model in
                        HuggingFaceGalleryModelRow(
                            model: model,
                            onBrowseFiles: {
                                openPicker(for: model)
                            }
                        )
                    }
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.secondary.opacity(0.12), lineWidth: 1)
        )
    }

    private var modelsCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardHeader(
                title: AppLocalization.string("Model Library", default: "Model Library"),
                subtitle: AppLocalization.string(
                    "Import or download GGUF files, then install them into On-Device Models before using them in Nexus.",
                    default: "Import or download GGUF files, then install them into On-Device Models before using them in Nexus."
                )
            )

            if runtimeModels.isEmpty {
                Text(AppLocalization.string("The library is empty. Import a local model file or add a direct download URL to start building the runtime catalog.", default: "The library is empty. Import a local model file or add a direct download URL to start building the runtime catalog."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                if installedModels.isEmpty == false {
                    modelSection(
                        title: AppLocalization.string("Installed", default: "Installed"),
                        models: installedModels
                    )
                }

                if downloadableModels.isEmpty == false {
                    modelSection(
                        title: AppLocalization.string("Available", default: "Available"),
                        models: downloadableModels
                    )
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.secondary.opacity(0.12), lineWidth: 1)
        )
    }

    private func modelSection(title: String, models: [LocalRuntimeModelAsset]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)

            VStack(spacing: 12) {
                ForEach(models, id: \.id) { model in
                    OnDeviceModelRow(
                        model: model,
                        isSelected: settings?.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines) == model.runtimeModelIdentifier,
                        isBusy: busyModelIDs.contains(model.id),
                        onUse: {
                            applyModel(model)
                        },
                        onInstall: {
                            installModel(model)
                        },
                        onDownload: {
                            startDownload(model)
                        },
                        onPause: {
                            pauseDownload(model)
                        },
                        onResume: {
                            resumeDownload(model)
                        },
                        onUninstall: {
                            pendingModelUninstall = model
                        },
                        onRemove: {
                            pendingModelRemoval = model
                        }
                    )
                }
            }
        }
    }

    private func cardHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var gallerySuggestions: [String] {
        [
            AppLocalization.string("llama", default: "llama"),
            AppLocalization.string("qwen", default: "qwen"),
            AppLocalization.string("gemma", default: "gemma"),
            AppLocalization.string("mistral", default: "mistral"),
            AppLocalization.string("phi", default: "phi")
        ]
    }

    @MainActor
    private func bootstrap() async {
        guard isRunningBootstrap == false else {
            return
        }
        isRunningBootstrap = true
        defer { isRunningBootstrap = false }

        do {
            if settings == nil {
                _ = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
            }
            try LocalRuntimeLibraryService.ensureBootstrapData(modelContext: modelContext)
            if galleryResults.isEmpty {
                await refreshGallery()
            }
        } catch {
            presentActionError(error)
        }
    }

    @MainActor
    private func refreshGallery() async {
        isLoadingGallery = true
        defer { isLoadingGallery = false }

        do {
            try await Task.sleep(for: .milliseconds(250))
            let results = try await HuggingFaceModelGalleryService.searchModels(query: gallerySearchText)
            if Task.isCancelled {
                return
            }
            galleryResults = results
        } catch {
            presentActionError(error)
            galleryResults = []
        }
    }

    private func openPicker(for model: HuggingFaceGalleryModel) {
#if os(macOS)
        if let payload = try? JSONEncoder().encode(model),
           let encodedModel = String(data: payload, encoding: .utf8) {
            openWindow(id: "local-runtime-gallery-picker", value: encodedModel)
            return
        }
#endif
        selectedGalleryModel = model
    }

    private func startParallelDownloadsForAvailableModels() {
        let models = modelsReadyForDownload
        guard models.isEmpty == false else {
            return
        }
        for model in models {
            startDownload(model)
        }
    }

    private func saveDownloadDraft() {
        do {
            _ = try LocalRuntimeLibraryService.createDownloadEntry(
                displayName: downloadDraft.displayName,
                runtimeModelIdentifier: downloadDraft.runtimeModelIdentifier,
                downloadURL: downloadDraft.downloadURL,
                sourceLabel: downloadDraft.sourceLabel,
                detailsText: downloadDraft.detailsText,
                modelContext: modelContext
            )
            downloadDraft = OnDeviceModelsDownloadDraft()
            isShowingDownloadEditor = false
        } catch {
            presentActionError(error)
        }
    }

    private func handleImportResult(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                _ = try LocalRuntimeLibraryService.importModel(from: url, modelContext: modelContext)
            } catch {
                presentActionError(error)
            }
        case .failure(let error):
            presentActionError(error)
        }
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

    private func applyModel(_ model: LocalRuntimeModelAsset) {
        guard let settings else {
            return
        }

        do {
            try LocalRuntimeLibraryService.applyModel(
                model,
                to: settings,
                modelContext: modelContext
            )
        } catch {
            presentActionError(error)
        }
    }

    private func startDownload(_ model: LocalRuntimeModelAsset) {
        Task {
            do {
                try await LocalRuntimeLibraryService.downloadModel(model, modelContext: modelContext)
            } catch {
                await MainActor.run {
                    presentActionError(error)
                }
            }
        }
    }

    private func pauseDownload(_ model: LocalRuntimeModelAsset) {
        Task {
            await LocalRuntimeLibraryService.pauseDownload(model, modelContext: modelContext)
        }
    }

    private func resumeDownload(_ model: LocalRuntimeModelAsset) {
        Task {
            do {
                try await LocalRuntimeLibraryService.resumeDownload(model, modelContext: modelContext)
            } catch {
                await MainActor.run {
                    presentActionError(error)
                }
            }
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

            guard busyModelIDs.contains(asset.id) == false else {
                return
            }

            let executableHint = settings?.externalLocalEndpoint
            busyModelIDs.insert(asset.id)
            Task {
                defer {
                    Task { @MainActor in
                        busyModelIDs.remove(asset.id)
                    }
                }

                do {
                    if asset.isInstalled == false {
                        if (asset.localFilePath ?? "").isEmpty {
                            try await LocalRuntimeLibraryService.downloadModel(asset, modelContext: modelContext)
                            try await waitForDownloadCompletion(of: asset)
                        }
                        try await LocalRuntimeLibraryService.installModel(
                            asset,
                            executablePathHint: executableHint,
                            modelContext: modelContext
                        )
                    }

                    await MainActor.run {
                        applyModel(asset)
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

    private func waitForDownloadCompletion(of model: LocalRuntimeModelAsset) async throws {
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
                throw NSError(
                    domain: "LocalRuntimeDownload",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: AppLocalization.string("The model download was paused before it completed.", default: "The model download was paused before it completed.")]
                )
            }
            try await Task.sleep(for: .milliseconds(300))
        }
    }
    private func installModel(_ model: LocalRuntimeModelAsset) {
        guard busyModelIDs.contains(model.id) == false else {
            return
        }

        let executableHint = settings?.externalLocalEndpoint
        busyModelIDs.insert(model.id)
        Task {
            defer {
                Task { @MainActor in
                    busyModelIDs.remove(model.id)
                }
            }

            do {
                try await LocalRuntimeLibraryService.installModel(
                    model,
                    executablePathHint: executableHint,
                    modelContext: modelContext
                )
                await MainActor.run {
                    applyModel(model)
                }
            } catch {
                await MainActor.run {
                    presentActionError(error)
                }
            }
        }
    }

    private func uninstallModel(_ model: LocalRuntimeModelAsset) {
        defer { pendingModelUninstall = nil }
        let executableHint = settings?.externalLocalEndpoint
        busyModelIDs.insert(model.id)
        Task {
            defer {
                Task { @MainActor in
                    busyModelIDs.remove(model.id)
                }
            }

            do {
                try await LocalRuntimeLibraryService.uninstallModel(
                    model,
                    executablePathHint: executableHint,
                    modelContext: modelContext
                )
            } catch {
                await MainActor.run {
                    presentActionError(error)
                }
            }
        }
    }

    private func removeModel(_ model: LocalRuntimeModelAsset) {
        defer { pendingModelRemoval = nil }
        let executableHint = settings?.externalLocalEndpoint
        busyModelIDs.insert(model.id)
        Task {
            defer {
                Task { @MainActor in
                    busyModelIDs.remove(model.id)
                }
            }

            do {
                try await LocalRuntimeLibraryService.removeModel(
                    model,
                    executablePathHint: executableHint,
                    modelContext: modelContext
                )
            } catch {
                await MainActor.run {
                    presentActionError(error)
                }
            }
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
