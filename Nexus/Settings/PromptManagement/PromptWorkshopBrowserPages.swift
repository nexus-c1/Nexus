import SwiftUI
import SwiftData

struct PromptEditorPage: View {
    let kind: WorkshopPromptKind

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        WorkshopDetailHeroCard(
                            theme: promptEditorTheme,
                            title: editorTitle(for: settings),
                            subtitle: kind.singularDisplayName,
                            description: promptFooterText,
                            statusStyle: WorkshopStoreStatusStyle.installState(editorStatus(for: settings)),
                            metadata: editorMetadata(for: settings)
                        )

                        editorOverviewCard(for: settings)

                        WorkshopEditorCard(
                            title: kind.currentPromptTitle,
                            subtitle: AppLocalization.string("Use the same workshop-style editor here instead of the plain settings form.", default: "Use the same workshop-style editor here instead of the plain settings form."),
                            text: promptBinding(for: settings),
                            footer: promptFooterText
                        ) {
                            WorkshopActionButton(
                                title: AppLocalization.string("Restore Default Prompt", default: "Restore Default Prompt"),
                                systemImage: "arrow.counterclockwise",
                                prominent: false
                            ) {
                                clearPromptSelection(for: settings)
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 920, alignment: .leading)
                }
                .background(workshopBackgroundGradient(colors: promptEditorTheme.backgroundGradient).ignoresSafeArea())
            } else {
                ContentUnavailableView(
                    AppLocalization.format("%@ Unavailable", default: "%@ Unavailable", kind.singularDisplayName),
                    systemImage: "text.bubble",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Edit Prompt", default: "Edit Prompt"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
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

    private var promptEditorTheme: WorkshopStoreTheme {
        WorkshopStoreTheme(
            heroGradient: [
                Color(red: 0.11, green: 0.17, blue: 0.43),
                Color(red: 0.16, green: 0.44, blue: 0.90),
                Color(red: 0.86, green: 0.35, blue: 0.20)
            ],
            featureGradient: [],
            backgroundGradient: [
                Color.orange.opacity(0.12),
                Color.blue.opacity(0.12),
                Color.clear
            ],
            glyphGradient: [Color.blue.opacity(0.92), Color.orange.opacity(0.92)],
            heroSymbol: "text.bubble",
            featuredSymbol: "pencil.and.list.clipboard"
        )
    }

    private func editorTitle(for settings: ModelServiceSettings) -> String {
        switch editorStatus(for: settings) {
        case .notInstalled:
            return AppLocalization.string("Default Prompt", default: "Default Prompt")
        case .installed:
            return AppLocalization.string("Custom Prompt", default: "Custom Prompt")
        case .edited:
            return AppLocalization.string("Edited Prompt", default: "Edited Prompt")
        case .updateAvailable:
            return AppLocalization.string("Prompt Ready", default: "Prompt Ready")
        }
    }

    private func editorStatus(for settings: ModelServiceSettings) -> PromptWorkshopInstallState {
        currentPromptIsCustom(for: settings) ? .edited : .notInstalled
    }

    private func editorMetadata(for settings: ModelServiceSettings) -> [String] {
        var items = [kind.displayName]
        if currentPromptIsCustom(for: settings) {
            items.append(AppLocalization.string("Custom", default: "Custom"))
        } else {
            items.append(AppLocalization.string("Default", default: "Default"))
        }
        if let selectedPackage = selectedPackageIdentifier(for: settings), selectedPackage.isEmpty == false {
            items.append(AppLocalization.string("Workshop Linked", default: "Workshop Linked"))
        }
        return items
    }

    private func editorOverviewCard(for settings: ModelServiceSettings) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppLocalization.string("Overview", default: "Overview"))
                .font(.title3.weight(.bold))

            VStack(alignment: .leading, spacing: 10) {
                promptOverviewRow(
                    title: AppLocalization.string("Current Source", default: "Current Source"),
                    value: currentPromptSourceLabel(for: settings)
                )
                promptOverviewRow(
                    title: AppLocalization.string("Status", default: "Status"),
                    value: currentPromptIsCustom(for: settings)
                        ? AppLocalization.string("Edited locally", default: "Edited locally")
                        : AppLocalization.string("Using built-in default", default: "Using built-in default")
                )
            }
        }
        .padding(22)
        .background(WorkshopCardBackground())
    }

    private func promptOverviewRow(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .foregroundStyle(.primary)
        }
    }

    private func promptBinding(for settings: ModelServiceSettings) -> Binding<String> {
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
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            switch kind {
            case .systemPrompt:
                settings.customSystemPrompt = prompt
            case .chatNamingPrompt:
                settings.customChatNamingPrompt = prompt
            case .nodeNamingPrompt:
                settings.customNodeNamingPrompt = prompt
            }
        }
        save(settings: settings)
    }

    private func clearPromptSelection(for settings: ModelServiceSettings) {
        switch kind {
        case .systemPrompt:
            settings.selectedSystemPromptPackageIdentifier = nil
        case .chatNamingPrompt:
            settings.selectedChatNamingPromptPackageIdentifier = nil
        case .nodeNamingPrompt:
            settings.selectedNodeNamingPromptPackageIdentifier = nil
        }
        setActivePromptText(nil, for: settings)
    }

    private func save(settings: ModelServiceSettings) {
        settings.updatedAt = .now
        try? modelContext.save()
    }

    private func selectedPackageIdentifier(for settings: ModelServiceSettings) -> String? {
        PromptPackageSelectionSupport.selectedPackageIdentifier(kind: kind, settings: settings)
    }

    private func currentPromptSourceLabel(for settings: ModelServiceSettings) -> String {
        if selectedPackageIdentifier(for: settings) != nil {
            return AppLocalization.string("Workshop Package", default: "Workshop Package")
        }
        if currentPromptIsCustom(for: settings) {
            return AppLocalization.string("Custom Prompt", default: "Custom Prompt")
        }
        return AppLocalization.string("Default Prompt", default: "Default Prompt")
    }

    private func currentPromptIsCustom(for settings: ModelServiceSettings) -> Bool {
        activePromptText(for: settings).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}

struct WorkshopPromptBrowserPage: View {
    let kind: WorkshopPromptKind
    let baseURL: String

    @Query private var packages: [WorkshopPromptPackage]
    @State private var searchText = ""
    @State private var sortOrder: WorkshopPromptSortOrder = .alphabeticalAscending
    @State private var items: [WorkshopPromptListItem] = []
    @State private var isLoading = false
    @State private var loadError: String?

    private let service = WorkshopPromptService()

    var body: some View {
        WorkshopStorefrontPage(
            theme: theme,
            title: AppLocalization.string("Workshop Browser", default: "Workshop Browser"),
            subtitle: AppLocalization.string("A curated collection of prompts for Nexus.", default: "A curated collection of prompts for Nexus."),
            caption: AppLocalization.string("Find prompts to download here.", default: "Find prompts to download here."),
            heroBadges: heroBadges,
            errorMessage: loadError,
            isLoading: isLoading,
            isEmpty: filteredItems.isEmpty,
            emptyTitle: items.isEmpty
                ? AppLocalization.string("No workshop prompts found.", default: "No workshop prompts found.")
                : AppLocalization.string("No prompts match your search.", default: "No prompts match your search."),
            emptySystemImage: "text.page.slash",
            featuredCard: featuredItem.map(featuredPromptCard)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text(kind.displayName)
                    .font(.title2.weight(.bold))

                ForEach(catalogItems) { item in
                    promptCatalogCard(item)
                }
            }
        }
        .navigationTitle(AppLocalization.string("Workshop Browser", default: "Workshop Browser"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .searchable(text: $searchText, placement: .automatic, prompt: AppLocalization.format("Search %@", default: "Search %@", kind.displayName))
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Menu {
                    Picker(AppLocalization.string("Sort", default: "Sort"), selection: $sortOrder) {
                        ForEach(WorkshopPromptSortOrder.allCases) { order in
                            Text(order.displayName).tag(order)
                        }
                    }
                } label: {
                    Label(AppLocalization.string("Sort", default: "Sort"), systemImage: "arrow.up.arrow.down")
                }

                Button {
                    Task {
                        await reload()
                    }
                } label: {
                    Label(AppLocalization.string("Refresh", default: "Refresh"), systemImage: "arrow.clockwise")
                }
            }
        }
        .refreshable {
            await reload()
        }
        .task(id: baseURL + kind.rawValue) {
            await reload()
        }
    }

    private var featuredItem: WorkshopPromptListItem? {
        filteredItems.first
    }

    private var catalogItems: [WorkshopPromptListItem] {
        guard let featuredItem else {
            return filteredItems
        }
        return filteredItems.filter { $0.id != featuredItem.id }
    }

    private var filteredItems: [WorkshopPromptListItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { item in
            query.isEmpty ||
            item.displayName.localizedCaseInsensitiveContains(query) ||
            item.name.localizedCaseInsensitiveContains(query) ||
            item.description.localizedCaseInsensitiveContains(query) ||
            item.author.localizedCaseInsensitiveContains(query)
        }

        return filtered.sorted { lhs, rhs in
            let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if sortOrder == .alphabeticalAscending {
                return comparison == .orderedAscending
            }
            return comparison == .orderedDescending
        }
    }

    private var theme: WorkshopStoreTheme {
        WorkshopStoreTheme(
            heroGradient: [
                Color(red: 0.18, green: 0.25, blue: 0.60),
                Color(red: 0.16, green: 0.50, blue: 0.89),
                Color(red: 0.90, green: 0.38, blue: 0.24)
            ],
            featureGradient: [
                Color(red: 0.10, green: 0.16, blue: 0.42),
                Color(red: 0.15, green: 0.42, blue: 0.86),
                Color(red: 0.84, green: 0.33, blue: 0.21)
            ],
            backgroundGradient: [
                Color.blue.opacity(0.14),
                Color.orange.opacity(0.12),
                Color.clear
            ],
            glyphGradient: [Color.blue.opacity(0.92), Color.orange.opacity(0.92)],
            heroSymbol: "text.page.badge.magnifyingglass",
            featuredSymbol: "text.badge.star"
        )
    }

    private var heroBadges: [String] {
        var badges = [kind.displayName]
        if packages.contains(where: { $0.kind == kind }) {
            badges.append(AppLocalization.string("Downloaded Prompts", default: "Downloaded Prompts"))
        }
        return badges
    }

    private func featuredPromptCard(_ item: WorkshopPromptListItem) -> some View {
        WorkshopFeaturedCard(
            theme: theme,
            eyebrow: AppLocalization.string("Featured", default: "Featured"),
            title: item.displayName,
            description: item.description,
            statusStyle: WorkshopStoreStatusStyle.installState(promptInstallState(for: item))
        ) {
            if item.author.isEmpty == false {
                WorkshopMetadataPill(text: item.author, prominent: true)
            }
            if let version = item.version, version.isEmpty == false {
                WorkshopMetadataPill(
                    text: AppLocalization.format("Version %@", default: "Version %@", version),
                    prominent: true
                )
            }
        } destination: {
            WorkshopPromptDetailPage(kind: kind, packageName: item.name, baseURL: baseURL)
        }
    }

    private func promptCatalogCard(_ item: WorkshopPromptListItem) -> some View {
        WorkshopCatalogCard(
            title: item.displayName,
            description: item.description,
            statusStyle: WorkshopStoreStatusStyle.installState(promptInstallState(for: item))
        ) {
            if item.author.isEmpty == false {
                Text(item.author)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            if let version = item.version, version.isEmpty == false {
                Text(AppLocalization.format("Version %@", default: "Version %@", version))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } destination: {
            WorkshopPromptDetailPage(kind: kind, packageName: item.name, baseURL: baseURL)
        }
    }

    private func promptInstallState(for item: WorkshopPromptListItem) -> PromptWorkshopInstallState {
        guard let package = packages.first(where: {
            $0.kind == kind &&
            $0.packageIdentifier == WorkshopPromptService.packageIdentifier(for: kind, name: item.name)
        }) else {
            return .notInstalled
        }

        if package.hasEdits {
            return .edited
        }

        let catalogVersion = (item.version ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if catalogVersion.isEmpty == false && package.version.isEmpty == false && package.version != catalogVersion {
            return .updateAvailable
        }
        return .installed
    }

    private func reload() async {
        isLoading = true
        loadError = nil
        do {
            items = try await service.fetchCatalog(kind: kind, baseURL: baseURL)
            isLoading = false
        } catch {
            items = []
            loadError = error.localizedDescription
            isLoading = false
        }
    }
}
