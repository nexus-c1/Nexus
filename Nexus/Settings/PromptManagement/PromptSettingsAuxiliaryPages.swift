import SwiftUI
import SwiftData

struct TemperatureSettingsPage: View {
    let availableModels: [String]

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    Section {
                        if settings.activeSource == .openAICompatibleHTTP, availableModels.isEmpty == false {
                            Picker(AppLocalization.string("Response Model", default: "Response Model"), selection: responseModelBinding(for: settings)) {
                                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                                ForEach(availableModels, id: \.self) { model in
                                    Text(model).tag(model)
                                }
                            }
                        } else {
                            TextField(AppLocalization.string("Response Model Identifier", default: "Response Model Identifier"), text: responseModelBinding(for: settings))
#if !os(macOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
#endif
                        }

                        SettingsTemperatureRow(
                            title: AppLocalization.string("Normal Response Temperature", default: "Normal Response Temperature"),
                            value: temperatureBinding(for: settings, keyPath: \.normalResponseTemperature, default: 0.3)
                        )
                    } header: {
                        Text(AppLocalization.string("Response Temperature", default: "Response Temperature"))
                    } footer: {
                        Text(AppLocalization.string("Leave the response model blank to reuse the active provider model. Controls standard assistant generation, including agentic responses after tool use.", default: "Leave the response model blank to reuse the active provider model. Controls standard assistant generation, including agentic responses after tool use."))
                    }

                    Section {
                        SettingsTemperatureRow(
                            title: AppLocalization.string("Chat Title Temperature", default: "Chat Title Temperature"),
                            value: temperatureBinding(for: settings, keyPath: \.chatTitleTemperature, default: 0.3)
                        )
                    } header: {
                        Text(AppLocalization.string("Chat Title Temperature", default: "Chat Title Temperature"))
                    }

                    Section {
                        SettingsTemperatureRow(
                            title: AppLocalization.string("Node Title Temperature", default: "Node Title Temperature"),
                            value: temperatureBinding(for: settings, keyPath: \.nodeTitleTemperature, default: 0.3)
                        )
                    } header: {
                        Text(AppLocalization.string("Node Title Temperature", default: "Node Title Temperature"))
                    }

                    Section {
                        if settings.activeSource == .openAICompatibleHTTP, availableModels.isEmpty == false {
                            Picker(AppLocalization.string("Merge Model", default: "Merge Model"), selection: optionalStringBinding(for: settings, keyPath: \.mergeModelIdentifier)) {
                                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                                ForEach(availableModels, id: \.self) { model in
                                    Text(model).tag(model)
                                }
                            }
                        } else {
                            TextField(AppLocalization.string("Merge Model Identifier", default: "Merge Model Identifier"), text: optionalStringBinding(for: settings, keyPath: \.mergeModelIdentifier))
#if !os(macOS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
#endif
                        }

                        SettingsTemperatureRow(
                            title: AppLocalization.string("Merge Temperature", default: "Merge Temperature"),
                            value: temperatureBinding(for: settings, keyPath: \.mergeTemperature, default: 0.3)
                        )
                    } header: {
                        Text(AppLocalization.string("Chat Merge", default: "Chat Merge"))
                    } footer: {
                        Text(AppLocalization.string("Leave the merge model blank to reuse the active chat model.", default: "Leave the merge model blank to reuse the active chat model."))
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Temperature Settings Unavailable", default: "Temperature Settings Unavailable"),
                    systemImage: "thermometer.medium",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Temperature", default: "Temperature"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func save(settings: ModelServiceSettings) {
        settings.updatedAt = .now
        try? modelContext.save()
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

    private func responseModelBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                let trimmed = (settings.normalResponseModelIdentifier ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeModelIdentifier(for: settings)
                return trimmed.caseInsensitiveCompare(activeModel) == .orderedSame ? "" : trimmed
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeModelIdentifier(for: settings)
                settings.normalResponseModelIdentifier = trimmed.isEmpty || trimmed.caseInsensitiveCompare(activeModel) == .orderedSame
                    ? nil
                    : trimmed
                save(settings: settings)
            }
        )
    }

    private func activeModelIdentifier(for settings: ModelServiceSettings) -> String {
        switch settings.activeSource {
        case .foundationModels:
            settings.foundationModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .onDeviceModels:
            settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .localModelServer:
            settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAICompatibleHTTP:
            settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        }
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

struct WorkshopSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    Section {
                        TextField(AppLocalization.string("Workshop URL", default: "Workshop URL"), text: workshopBaseURLBinding(for: settings))
#if !os(macOS)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
#endif

                        Button(AppLocalization.string("Use Default Workshop", default: "Use Default Workshop")) {
                            settings.workshopBaseURL = nil
                            save(settings: settings)
                        }
                    } header: {
                        Text(AppLocalization.string("Workshop", default: "Workshop"))
                    } footer: {
                        Text(AppLocalization.string("Change this only if you use a different Workshop address.", default: "Change this only if you use a different Workshop address."))
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Workshop Settings Unavailable", default: "Workshop Settings Unavailable"),
                    systemImage: "shippingbox",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Workshop", default: "Workshop"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func workshopBaseURLBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: { settings.workshopBaseURL ?? WorkshopPromptService.defaultBaseURL },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                settings.workshopBaseURL = trimmed == WorkshopPromptService.defaultBaseURL ? nil : trimmed
                save(settings: settings)
            }
        )
    }

    private func save(settings: ModelServiceSettings) {
        settings.updatedAt = .now
        try? modelContext.save()
    }
}

struct DownloadedPromptPackagesPage: View {
    let kind: WorkshopPromptKind

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]
    @Query private var packages: [WorkshopPromptPackage]
    @State private var workshopRoute: PromptWorkshopRoute?

    var body: some View {
        Group {
            if let settings {
                List {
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
                                    promptRow(package: package, settings: settings)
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
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Prompt Library Unavailable", default: "Prompt Library Unavailable"),
                    systemImage: "text.badge.questionmark",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.format("Downloaded %@", default: "Downloaded %@", kind.displayName))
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

    private func selectedPackageIdentifier(for settings: ModelServiceSettings) -> String? {
        switch kind {
        case .systemPrompt:
            settings.selectedSystemPromptPackageIdentifier
        case .chatNamingPrompt:
            settings.selectedChatNamingPromptPackageIdentifier
        case .nodeNamingPrompt:
            settings.selectedNodeNamingPromptPackageIdentifier
        }
    }

    private func apply(package: WorkshopPromptPackage, to settings: ModelServiceSettings) {
        PromptPackageSelectionSupport.setSelectedPackageIdentifier(package.packageIdentifier, kind: kind, settings: settings)
        PromptPackageSelectionSupport.assignPromptText(package.promptText, kind: kind, settings: settings)
        settings.updatedAt = .now
        try? modelContext.save()
    }

    private func resolvedWorkshopBaseURL(from settings: ModelServiceSettings) -> String {
        WorkshopPromptService().normalizedBaseURL(settings.workshopBaseURL ?? "")
    }

    @ViewBuilder
    private func promptRow(package: WorkshopPromptPackage, settings: ModelServiceSettings) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(package.nickname.isEmpty ? package.name : package.nickname)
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

    private func delete(package: WorkshopPromptPackage) {
        if let settings, selectedPackageIdentifier(for: settings) == package.packageIdentifier {
            PromptPackageSelectionSupport.setSelectedPackageIdentifier(nil, kind: kind, settings: settings)
            settings.updatedAt = .now
        }
        modelContext.delete(package)
        try? modelContext.save()
    }

    private func deletePackages(at offsets: IndexSet) {
        let targets = offsets.compactMap { index in
            downloadedPackages.indices.contains(index) ? downloadedPackages[index] : nil
        }

        for package in targets {
            modelContext.delete(package)
        }

        if let settings, let selected = selectedPackageIdentifier(for: settings), targets.contains(where: { $0.packageIdentifier == selected }) {
            switch kind {
            case .systemPrompt:
                settings.selectedSystemPromptPackageIdentifier = nil
            case .chatNamingPrompt:
                settings.selectedChatNamingPromptPackageIdentifier = nil
            case .nodeNamingPrompt:
                settings.selectedNodeNamingPromptPackageIdentifier = nil
            }
            settings.updatedAt = .now
        }

        try? modelContext.save()
    }
}

struct DownloadedPromptPackagesWindowView: View {
    let kindRawValue: String

    var body: some View {
        NavigationStack {
            if let kind = WorkshopPromptKind(rawValue: kindRawValue) {
                DownloadedPromptPackagesPage(kind: kind)
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Prompt Library Unavailable", default: "Prompt Library Unavailable"),
                    systemImage: "text.badge.questionmark",
                    description: Text(AppLocalization.string("No prompt category was provided for this window.", default: "No prompt category was provided for this window."))
                )
            }
        }
    }
}

struct WorkshopPromptBrowserWindowView: View {
    let kindRawValue: String

    @Query private var records: [ModelServiceSettings]

    var body: some View {
        NavigationStack {
            if let kind = WorkshopPromptKind(rawValue: kindRawValue) {
                WorkshopPromptBrowserPage(
                    kind: kind,
                    baseURL: WorkshopPromptService().normalizedBaseURL(settings?.workshopBaseURL ?? "")
                )
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Workshop Browser Unavailable", default: "Workshop Browser Unavailable"),
                    systemImage: "shippingbox",
                    description: Text(AppLocalization.string("No prompt category was provided for this window.", default: "No prompt category was provided for this window."))
                )
            }
        }
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }
}

struct TemperatureSettingsWindowView: View {
    let availableModels: [String]

    var body: some View {
        NavigationStack {
            TemperatureSettingsPage(availableModels: availableModels)
        }
    }
}

struct SettingsTemperatureRow: View {
    let title: String
    @Binding var value: Double

    var body: some View {
#if os(macOS)
        Stepper(value: $value, in: 0...2, step: 0.1) {
            HStack {
                Text(title)
                Spacer()
                Text(value.formatted(.number.precision(.fractionLength(1))))
                    .foregroundStyle(.secondary)
            }
        }
#else
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(value.formatted(.number.precision(.fractionLength(1))))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: 0...2, step: 0.1)
        }
#endif
    }
}
