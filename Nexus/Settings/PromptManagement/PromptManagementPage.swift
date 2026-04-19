import SwiftUI
import SwiftData
import UniformTypeIdentifiers

enum WorkshopPromptSortOrder: String, CaseIterable, Identifiable {
    case alphabeticalAscending
    case alphabeticalDescending

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .alphabeticalAscending:
            AppLocalization.string("A to Z", default: "A to Z")
        case .alphabeticalDescending:
            AppLocalization.string("Z to A", default: "Z to A")
        }
    }
}

enum PromptManagementDisplayMode {
    case full
    case libraryOnly
}

struct PromptManagementPage: View {
    let kind: WorkshopPromptKind
    let availableModels: [String]
    let displayMode: PromptManagementDisplayMode

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]
    @Query private var packages: [WorkshopPromptPackage]
    @State private var isImportingPackage = false
    @State private var isPresentingGitHubInstall = false
    @State private var githubRepositoryURL = ""
    @State private var isInstallingFromGitHub = false
    @State private var workshopRoute: PromptWorkshopRoute?
    @State private var importError: String?

    var body: some View {
        navigablePageContent
        .fileImporter(
            isPresented: $isImportingPackage,
            allowedContentTypes: [.zip]
        ) { result in
            handlePackageImport(result)
        }
        .sheet(isPresented: $isPresentingGitHubInstall) {
            githubInstallSheet
        }
        .alert(
            AppLocalization.string("Import Failed", default: "Import Failed"),
            isPresented: Binding(
                get: { importError != nil },
                set: { isPresented in
                    if isPresented == false {
                        importError = nil
                    }
                }
            )
        ) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {
                importError = nil
            }
        } message: {
            Text(importError ?? "")
        }
        .navigationTitle(kind.displayName)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private var downloadedPackages: [WorkshopPromptPackage] {
        packages
            .filter { $0.kind == kind }
            .sorted { lhs, rhs in
                let left = lhs.nickname.isEmpty ? lhs.name : lhs.nickname
                let right = rhs.nickname.isEmpty ? rhs.name : rhs.nickname
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }
    }

    private var navigablePageContent: some View {
        Group {
            if let settings {
                List {
                    if displayMode == .full {
                        managementSection(settings: settings)
                    }

                    if displayMode == .full, kind == .chatNamingPrompt {
                        chatNamingBehaviorSection(settings: settings)
                        chatNamingAutomationSection(settings: settings)
                        chatNamingModelSection(settings: settings)
                        chatNamingTemperatureSection(settings: settings)
                    }

                    if displayMode == .full, kind == .nodeNamingPrompt {
                        nodeNamingGeneralSection(settings: settings)
                        if nodeNamingEnabledBinding(for: settings).wrappedValue {
                            nodeNamingModelSection(settings: settings)
                            nodeNamingTemperatureSection(settings: settings)
                        }
                    }

                    downloadedSection(settings: settings)
                    workshopSection(settings: settings)
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.format("%@ Unavailable", default: "%@ Unavailable", kind.singularDisplayName),
                    systemImage: "text.bubble",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationDestination(item: $workshopRoute) { route in
            if let resolvedKind = route.kind, let settings {
                WorkshopPromptDetailPage(
                    kind: resolvedKind,
                    packageName: route.packageName,
                    baseURL: resolvedWorkshopBaseURL(from: settings)
                )
            }
        }
    }

    @ViewBuilder
    private func managementSection(settings: ModelServiceSettings) -> some View {
        Section {
            LabeledContent(AppLocalization.string("Currently Using", default: "Currently Using"), value: currentPromptSourceLabel(for: settings))

            if kind != .systemPrompt {
                LabeledContent(AppLocalization.string("Temperature", default: "Temperature"), value: currentTemperatureText(for: settings))
            }

            NavigationLink {
                PromptEditorPage(kind: kind)
            } label: {
                Text(AppLocalization.string("Edit Prompt", default: "Edit Prompt"))
            }

            if currentPromptIsCustom(for: settings) {
                Button(AppLocalization.string("Use Default Prompt", default: "Use Default Prompt")) {
                    clearPromptSelection(for: settings)
                }
            }
        } header: {
            Text(AppLocalization.string("Management", default: "Management"))
        } footer: {
            Text(AppLocalization.string("Edit the current prompt here, or choose one you downloaded from Workshop.", default: "Edit the current prompt here, or choose one you downloaded from Workshop."))
        }
    }

    @ViewBuilder
    private func chatNamingBehaviorSection(settings: ModelServiceSettings) -> some View {
        Section {
            Picker(AppLocalization.string("Naming Style", default: "Naming Style"), selection: chatNamingModeBinding(for: settings)) {
                ForEach(ChatNamingMode.allCases, id: \.rawValue) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            Text(chatNamingModeBinding(for: settings).wrappedValue.description)
                .font(.caption)
                .foregroundStyle(.secondary)

        } header: {
            Text(AppLocalization.string("Chat Naming", default: "Chat Naming"))
        } footer: {
            Text(AppLocalization.string("Choose when Nexus generates a title for a conversation.", default: "Choose when Nexus generates a title for a conversation."))
        }
    }

    @ViewBuilder
    private func chatNamingAutomationSection(settings: ModelServiceSettings) -> some View {
        Section {
            Toggle(AppLocalization.string("Suggest Better Titles Periodically", default: "Suggest Better Titles Periodically"), isOn: periodicChatNamingEnabledBinding(for: settings))

            if periodicChatNamingEnabledBinding(for: settings).wrappedValue {
                Stepper(value: periodicChatNamingIntervalBinding(for: settings), in: 2...20) {
                    Text(
                        AppLocalization.format(
                            "Review Interval: %lld rounds",
                            default: "Review Interval: %lld rounds",
                            periodicChatNamingIntervalBinding(for: settings).wrappedValue
                        )
                    )
                }

                Toggle(AppLocalization.string("Auto-Approve Suggested Titles", default: "Auto-Approve Suggested Titles"), isOn: autoApprovePeriodicChatRenameBinding(for: settings))

                Toggle(
                    AppLocalization.string("Reset Review Counter After Tool Rename", default: "Reset Review Counter After Tool Rename"),
                    isOn: resetAutoRenameCountOnToolRenameBinding(for: settings)
                )
            }
        } header: {
            Text(AppLocalization.string("Title Suggestions", default: "Title Suggestions"))
        } footer: {
            if periodicChatNamingEnabledBinding(for: settings).wrappedValue {
                Text(AppLocalization.string("After each interval, Nexus can suggest a refreshed title. Auto-approve applies the suggested title without showing the review sheet.", default: "After each interval, Nexus can suggest a refreshed title. Auto-approve applies the suggested title without showing the review sheet."))
            } else {
                Text(AppLocalization.string("Enable periodic suggestions to review or automatically accept refreshed chat titles.", default: "Enable periodic suggestions to review or automatically accept refreshed chat titles."))
            }
        }
    }

    @ViewBuilder
    private func chatNamingModelSection(settings: ModelServiceSettings) -> some View {
        Section {
            if settings.activeSource == .openAICompatibleHTTP, availableModels.isEmpty == false {
                Picker(AppLocalization.string("Title Model", default: "Title Model"), selection: optionalStringBinding(for: settings, keyPath: \.chatNamingModelIdentifier)) {
                    Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                    ForEach(availableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            } else {
                TextField(AppLocalization.string("Title Model Identifier", default: "Title Model Identifier"), text: optionalStringBinding(for: settings, keyPath: \.chatNamingModelIdentifier))
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
            }
        } header: {
            Text(AppLocalization.string("Chat Naming Model", default: "Chat Naming Model"))
        } footer: {
            Text(AppLocalization.string("Leave the title model blank to reuse the active chat model. Pick a smaller model if you want faster, cheaper renaming.", default: "Leave the title model blank to reuse the active chat model. Pick a smaller model if you want faster, cheaper renaming."))
        }
    }

    @ViewBuilder
    private func chatNamingTemperatureSection(settings: ModelServiceSettings) -> some View {
        Section {
            SettingsTemperatureRow(
                title: AppLocalization.string("Title Temperature", default: "Title Temperature"),
                value: temperatureBinding(for: settings, keyPath: \.chatTitleTemperature, default: 0.3)
            )
        } header: {
            Text(AppLocalization.string("Chat Naming Temperature", default: "Chat Naming Temperature"))
        } footer: {
            Text(AppLocalization.string("Controls chat title generation and periodic title review.", default: "Controls chat title generation and periodic title review."))
        }
    }

    @ViewBuilder
    private func nodeNamingGeneralSection(settings: ModelServiceSettings) -> some View {
        Section {
            Toggle(AppLocalization.string("Node Naming", default: "Node Naming"), isOn: nodeNamingEnabledBinding(for: settings))
        } header: {
            Text(AppLocalization.string("Node Naming", default: "Node Naming"))
        } footer: {
            Text(AppLocalization.string("Generate short map labels for each user and assistant node. This changes only the graph preview text, not the actual transcript.", default: "Generate short map labels for each user and assistant node. This changes only the graph preview text, not the actual transcript."))
        }
    }

    @ViewBuilder
    private func nodeNamingModelSection(settings: ModelServiceSettings) -> some View {
        Section {
            if settings.activeSource == .openAICompatibleHTTP, availableModels.isEmpty == false {
                Picker(AppLocalization.string("Node Naming Model", default: "Node Naming Model"), selection: optionalStringBinding(for: settings, keyPath: \.nodeNamingModelIdentifier)) {
                    Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                    ForEach(availableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            } else {
                TextField(AppLocalization.string("Node Naming Model Identifier", default: "Node Naming Model Identifier"), text: optionalStringBinding(for: settings, keyPath: \.nodeNamingModelIdentifier))
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
            }
        } header: {
            Text(AppLocalization.string("Node Name Settings", default: "Node Name Settings"))
        } footer: {
            Text(AppLocalization.string("Leave the node naming model blank to reuse the active chat model.", default: "Leave the node naming model blank to reuse the active chat model."))
        }
    }

    @ViewBuilder
    private func nodeNamingTemperatureSection(settings: ModelServiceSettings) -> some View {
        Section {
            SettingsTemperatureRow(
                title: AppLocalization.string("Node Title Temperature", default: "Node Title Temperature"),
                value: temperatureBinding(for: settings, keyPath: \.nodeTitleTemperature, default: 0.3)
            )
        } header: {
            Text(AppLocalization.string("Node Naming Temperature", default: "Node Naming Temperature"))
        } footer: {
            Text(AppLocalization.string("Controls node title generation for the conversation graph.", default: "Controls node title generation for the conversation graph."))
        }
    }

    @ViewBuilder
    private func downloadedSection(settings: ModelServiceSettings) -> some View {
        Section {
            if downloadedPackages.isEmpty {
                Text(AppLocalization.string("No prompts downloaded yet.", default: "No prompts downloaded yet."))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(downloadedPackages) { package in
                    NavigationLink {
                        InstalledPromptDetailPage(
                            kind: kind,
                            packageIdentifier: package.packageIdentifier,
                            workshopBaseURL: resolvedWorkshopBaseURL(from: settings)
                        )
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(package.nickname.isEmpty ? package.name : package.nickname)
                                    .foregroundStyle(.primary)
                                Text(package.summaryText.isEmpty ? package.author : package.summaryText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if package.author.isEmpty == false || package.version.isEmpty == false || package.hasEdits {
                                    Text(
                                        [
                                            package.author,
                                            package.version,
                                            package.hasEdits ? AppLocalization.string("Edited", default: "Edited") : ""
                                        ]
                                            .filter { $0.isEmpty == false }
                                            .joined(separator: " · ")
                                    )
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Spacer()

                            if selectedPackageIdentifier(for: settings) == package.packageIdentifier {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(AppLocalization.string("Use This Prompt", default: "Use This Prompt")) {
                            apply(package: package, to: settings)
                        }
                        if package.installSource == .workshop {
                            Button(AppLocalization.string("View Workshop Listing", default: "View Workshop Listing")) {
                                workshopRoute = PromptWorkshopRoute(kindRawValue: kind.rawValue, packageName: package.name)
                            }
                        }
                        Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                            delete(package: package)
                        }
                    }
                }
                .onDelete(perform: deletePackages)
            }
        } header: {
            Text(AppLocalization.format("Downloaded %@", default: "Downloaded %@", kind.displayName))
        } footer: {
            Text(AppLocalization.string("Open a downloaded prompt to review it, edit it, or make it the active prompt for this category.", default: "Open a downloaded prompt to review it, edit it, or make it the active prompt for this category."))
        }
    }

    @ViewBuilder
    private func workshopSection(settings: ModelServiceSettings) -> some View {
        Section {
            NavigationLink {
                WorkshopPromptBrowserPage(kind: kind, baseURL: resolvedWorkshopBaseURL(from: settings))
            } label: {
                Text(AppLocalization.string("Browse Workshop", default: "Browse Workshop"))
            }

            Button(AppLocalization.string("Import ZIP", default: "Import ZIP")) {
                isImportingPackage = true
            }

            Button(AppLocalization.string("Install from GitHub", default: "Install from GitHub")) {
                githubRepositoryURL = ""
                isPresentingGitHubInstall = true
            }
        } header: {
            Text(AppLocalization.string("Workshop & Import", default: "Workshop & Import"))
        } footer: {
            Text(AppLocalization.string("Download prompts from Workshop, import a local ZIP package, or install directly from a GitHub repository.", default: "Download prompts from Workshop, import a local ZIP package, or install directly from a GitHub repository."))
        }
    }

    @ViewBuilder
    private var githubInstallSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        AppLocalization.string("Repository URL", default: "Repository URL"),
                        text: $githubRepositoryURL
                    )
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
                } header: {
                    Text(AppLocalization.string("GitHub Repository", default: "GitHub Repository"))
                } footer: {
                    Text(AppLocalization.string("Paste a GitHub repository URL. Nexus will download the repository ZIP, extract the package, and install it for this prompt type.", default: "Paste a GitHub repository URL. Nexus will download the repository ZIP, extract the package, and install it for this prompt type."))
                }
            }
            .navigationTitle(AppLocalization.string("Install from GitHub", default: "Install from GitHub"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.string("Cancel", default: "Cancel")) {
                        isPresentingGitHubInstall = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLocalization.string("Install", default: "Install")) {
                        Task {
                            await installFromGitHub()
                        }
                    }
                    .disabled(githubRepositoryURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isInstallingFromGitHub)
                }
            }
            .overlay {
                if isInstallingFromGitHub {
                    ProgressView()
                        .controlSize(.large)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var promptFooterText: String {
        switch kind {
        case .systemPrompt:
            AppLocalization.string("Leave this blank to use the default Nexus system prompt.", default: "Leave this blank to use the default Nexus system prompt.")
        case .chatNamingPrompt:
            AppLocalization.string("Leave this blank to use Nexus's default chat naming prompt.", default: "Leave this blank to use Nexus's default chat naming prompt.")
        case .nodeNamingPrompt:
            AppLocalization.string("Leave this blank to use Nexus's default node naming prompt.", default: "Leave this blank to use Nexus's default node naming prompt.")
        }
    }

    private func resolvedWorkshopBaseURL(from settings: ModelServiceSettings) -> String {
        WorkshopPromptService().normalizedBaseURL(settings.workshopBaseURL ?? "")
    }

    private func activePromptBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                let stored = activePromptText(for: settings).trimmingCharacters(in: .whitespacesAndNewlines)
                return stored.isEmpty ? kind.defaultPromptText : activePromptText(for: settings)
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let defaultTrimmed = kind.defaultPromptText.trimmingCharacters(in: .whitespacesAndNewlines)
                setActivePromptText(trimmed.isEmpty || trimmed == defaultTrimmed ? nil : newValue, for: settings)
            }
        )
    }

    private func activePromptText(for settings: ModelServiceSettings) -> String {
        switch kind {
        case .systemPrompt:
            settings.customSystemPrompt ?? ""
        case .chatNamingPrompt:
            settings.customChatNamingPrompt ?? ""
        case .nodeNamingPrompt:
            settings.customNodeNamingPrompt ?? ""
        }
    }

    private func setActivePromptText(_ prompt: String?, for settings: ModelServiceSettings) {
        PromptPackageSelectionSupport.assignPromptText(prompt, kind: kind, settings: settings)
        save(settings: settings)
    }

    private func selectedPackageIdentifier(for settings: ModelServiceSettings) -> String? {
        PromptPackageSelectionSupport.selectedPackageIdentifier(kind: kind, settings: settings)
    }

    private func setSelectedPackageIdentifier(_ identifier: String?, for settings: ModelServiceSettings) {
        PromptPackageSelectionSupport.setSelectedPackageIdentifier(identifier, kind: kind, settings: settings)
    }

    private func apply(package: WorkshopPromptPackage, to settings: ModelServiceSettings) {
        setSelectedPackageIdentifier(package.packageIdentifier, for: settings)
        setActivePromptText(package.promptText, for: settings)
    }

    private func clearPromptSelection(for settings: ModelServiceSettings) {
        setSelectedPackageIdentifier(nil, for: settings)
        setActivePromptText(nil, for: settings)
    }

    private func selectedPackage(for settings: ModelServiceSettings) -> WorkshopPromptPackage? {
        guard let identifier = selectedPackageIdentifier(for: settings) else {
            return nil
        }
        return downloadedPackages.first { $0.packageIdentifier == identifier }
    }

    private func currentPromptSourceLabel(for settings: ModelServiceSettings) -> String {
        if let package = selectedPackage(for: settings) {
            return package.nickname.isEmpty ? package.name : package.nickname
        }
        if currentPromptIsCustom(for: settings) {
            return AppLocalization.string("Custom Prompt", default: "Custom Prompt")
        }
        return AppLocalization.string("Default Prompt", default: "Default Prompt")
    }

    private func currentPromptIsCustom(for settings: ModelServiceSettings) -> Bool {
        let activePrompt = activePromptText(for: settings).trimmingCharacters(in: .whitespacesAndNewlines)
        return activePrompt.isEmpty == false
    }

    private func currentTemperatureText(for settings: ModelServiceSettings) -> String {
        switch kind {
        case .systemPrompt:
            return AppLocalization.string("Inherited", default: "Inherited")
        case .chatNamingPrompt:
            return (settings.chatTitleTemperature ?? 0.3).formatted(.number.precision(.fractionLength(1)))
        case .nodeNamingPrompt:
            return (settings.nodeTitleTemperature ?? 0.3).formatted(.number.precision(.fractionLength(1)))
        }
    }

    private func deletePackages(at offsets: IndexSet) {
        let targets = offsets.compactMap { index in
            downloadedPackages.indices.contains(index) ? downloadedPackages[index] : nil
        }

        guard targets.isEmpty == false else {
            return
        }

        let selectedIdentifiers = Set(targets.map(\.packageIdentifier))
        if let settings, let currentSelection = selectedPackageIdentifier(for: settings), selectedIdentifiers.contains(currentSelection) {
            setSelectedPackageIdentifier(nil, for: settings)
            setActivePromptText(nil, for: settings)
        }

        for package in targets {
            modelContext.delete(package)
        }

        try? modelContext.save()
    }

    private func delete(package: WorkshopPromptPackage) {
        if let settings, selectedPackageIdentifier(for: settings) == package.packageIdentifier {
            setSelectedPackageIdentifier(nil, for: settings)
            setActivePromptText(nil, for: settings)
        }
        modelContext.delete(package)
        try? modelContext.save()
    }

    private func handlePackageImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                _ = try WorkshopPromptService().importPackage(kind: kind, from: url, modelContext: modelContext)
            } catch {
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    private func save(settings: ModelServiceSettings) {
        settings.updatedAt = .now
        try? modelContext.save()
    }

    @MainActor
    private func installFromGitHub() async {
        isInstallingFromGitHub = true
        defer { isInstallingFromGitHub = false }

        do {
            _ = try await WorkshopPromptService().installFromGitHub(
                kind: kind,
                repositoryURL: githubRepositoryURL,
                modelContext: modelContext
            )
            isPresentingGitHubInstall = false
        } catch {
            importError = error.localizedDescription
        }
    }

    private func optionalStringBinding(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>
    ) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                settings[keyPath: keyPath] = trimmed.isEmpty ? nil : trimmed
                save(settings: settings)
            }
        )
    }

    private func chatNamingModeBinding(for settings: ModelServiceSettings) -> Binding<ChatNamingMode> {
        Binding(
            get: { ChatNamingMode(rawValue: settings.chatNamingModeRawValue ?? "") ?? .afterFirstMessage },
            set: { newValue in
                settings.chatNamingModeRawValue = newValue.rawValue
                save(settings: settings)
            }
        )
    }

    private func periodicChatNamingEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.periodicChatNamingEnabled ?? false },
            set: { newValue in
                settings.periodicChatNamingEnabled = newValue
                if newValue, (settings.periodicChatNamingInterval ?? 0) < 2 {
                    settings.periodicChatNamingInterval = 5
                }
                save(settings: settings)
            }
        )
    }

    private func periodicChatNamingIntervalBinding(for settings: ModelServiceSettings) -> Binding<Int> {
        Binding(
            get: { max(settings.periodicChatNamingInterval ?? 5, 2) },
            set: { newValue in
                settings.periodicChatNamingInterval = max(newValue, 2)
                save(settings: settings)
            }
        )
    }

    private func resetAutoRenameCountOnToolRenameBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.resetAutoRenameCountOnToolRename ?? false },
            set: { newValue in
                settings.resetAutoRenameCountOnToolRename = newValue
                save(settings: settings)
            }
        )
    }

    private func autoApprovePeriodicChatRenameBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.autoApprovePeriodicChatRename ?? false },
            set: { newValue in
                settings.autoApprovePeriodicChatRename = newValue
                save(settings: settings)
            }
        )
    }

    private func nodeNamingEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.nodeNamingEnabled ?? false },
            set: { newValue in
                settings.nodeNamingEnabled = newValue
                save(settings: settings)
            }
        )
    }

    private func temperatureBinding(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Double?>,
        default defaultValue: Double
    ) -> Binding<Double> {
        Binding(
            get: { min(max(settings[keyPath: keyPath] ?? defaultValue, 0), 2) },
            set: { newValue in
                settings[keyPath: keyPath] = min(max((newValue * 10).rounded() / 10, 0), 2)
                save(settings: settings)
            }
        )
    }
}
