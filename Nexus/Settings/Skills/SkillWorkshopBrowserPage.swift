import SwiftUI
import SwiftData

struct SkillWorkshopBrowserPage: View {
    let baseURL: String

    @Query private var packages: [WorkshopSkillPackage]
    @State private var searchText = ""
    @State private var sortOrder: WorkshopSkillSortOrder = .alphabeticalAscending
    @State private var items: [WorkshopSkillListItem] = []
    @State private var isLoading = false
    @State private var loadError: String?

    private let service = WorkshopSkillService()

    var body: some View {
        WorkshopStorefrontPage(
            theme: theme,
            title: AppLocalization.string("Skill Workshop", default: "Skill Workshop"),
            subtitle: AppLocalization.string("A curated collection of skills for Nexus.", default: "A curated collection of skills for Nexus."),
            caption: AppLocalization.string("Find new skills to download here.", default: "Find new skills to download here."),
            heroBadges: heroBadges,
            errorMessage: loadError,
            isLoading: isLoading,
            isEmpty: filteredItems.isEmpty,
            emptyTitle: items.isEmpty
                ? AppLocalization.string("No skills found.", default: "No skills found.")
                : AppLocalization.string("No skills match your search.", default: "No skills match your search."),
            emptySystemImage: "magnifyingglass",
            featuredCard: featuredItem.map(featuredSkillCard)
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text(AppLocalization.string("Skills", default: "Skills"))
                    .font(.title2.weight(.bold))

                ForEach(catalogItems) { item in
                    skillCatalogCard(item)
                }
            }
        }
        .navigationTitle(AppLocalization.string("Skill Workshop", default: "Skill Workshop"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .searchable(text: $searchText, placement: .automatic, prompt: AppLocalization.string("Search Skills", default: "Search Skills"))
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Menu {
                    Picker(AppLocalization.string("Sort", default: "Sort"), selection: $sortOrder) {
                        ForEach(WorkshopSkillSortOrder.allCases) { order in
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
        .task(id: baseURL) {
            await reload()
        }
    }

    private var featuredItem: WorkshopSkillListItem? {
        filteredItems.first
    }

    private var catalogItems: [WorkshopSkillListItem] {
        guard let featuredItem else {
            return filteredItems
        }
        return filteredItems.filter { $0.id != featuredItem.id }
    }

    private var filteredItems: [WorkshopSkillListItem] {
        let filtered = items.filter { item in
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            return query.isEmpty ||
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
                Color(red: 0.95, green: 0.46, blue: 0.18),
                Color(red: 0.89, green: 0.30, blue: 0.22),
                Color(red: 0.16, green: 0.45, blue: 0.88)
            ],
            featureGradient: [
                Color(red: 0.10, green: 0.15, blue: 0.34),
                Color(red: 0.16, green: 0.42, blue: 0.84),
                Color(red: 0.15, green: 0.67, blue: 0.71)
            ],
            backgroundGradient: [
                Color.orange.opacity(0.18),
                Color.blue.opacity(0.10),
                Color.clear
            ],
            glyphGradient: [Color.orange.opacity(0.92), Color.pink.opacity(0.92)],
            heroSymbol: "sparkles.rectangle.stack.fill",
            featuredSymbol: "wand.and.stars.inverse"
        )
    }

    private var heroBadges: [String] {
        var badges = [AppLocalization.string("Skills", default: "Skills")]
        if packages.isEmpty == false {
            badges.append(AppLocalization.string("Downloaded Skills", default: "Downloaded Skills"))
        }
        return badges
    }

    private func featuredSkillCard(_ item: WorkshopSkillListItem) -> some View {
        WorkshopFeaturedCard(
            theme: theme,
            eyebrow: AppLocalization.string("Featured", default: "Featured"),
            title: item.displayName,
            description: item.description,
            statusStyle: WorkshopStoreStatusStyle.installState(installState(for: item))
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
            SkillWorkshopDetailPage(packageName: item.name, baseURL: baseURL)
        }
    }

    private func skillCatalogCard(_ item: WorkshopSkillListItem) -> some View {
        WorkshopCatalogCard(
            title: item.displayName,
            description: item.description,
            statusStyle: WorkshopStoreStatusStyle.installState(installState(for: item))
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
            SkillWorkshopDetailPage(packageName: item.name, baseURL: baseURL)
        }
    }

    private func installState(for item: WorkshopSkillListItem) -> SkillWorkshopInstallState {
        guard let package = packages.first(where: {
            $0.packageIdentifier == WorkshopSkillService.packageIdentifier(for: item.name)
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
        defer { isLoading = false }
        do {
            items = try await service.fetchCatalog(baseURL: baseURL)
        } catch {
            items = []
            loadError = error.localizedDescription
        }
    }
}
