import SwiftUI
import SwiftData

struct InstalledSkillDetailPage: View {
    let packageIdentifier: String
    let workshopBaseURL: String

    @Environment(\.modelContext) private var modelContext
    @Query private var packages: [WorkshopSkillPackage]

    private let service = WorkshopSkillService()

    var body: some View {
        Group {
            if let package {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        WorkshopDetailHeroCard(
                            theme: skillTheme,
                            title: navigationTitle,
                            subtitle: AppLocalization.string("Installed Skill", default: "Installed Skill"),
                            description: package.summaryText,
                            statusStyle: WorkshopStoreStatusStyle.installState(installState(for: package)),
                            metadata: metadata(for: package)
                        )

                        overviewCard(for: package)
                        actionsCard(for: package)

                        WorkshopEditorCard(
                            title: AppLocalization.string("Edit Skill", default: "Edit Skill"),
                            subtitle: AppLocalization.string("Changes here update the installed skill immediately.", default: "Changes here update the installed skill immediately."),
                            text: skillBinding(for: package),
                            footer: AppLocalization.string("Reinstall default restores the last downloaded or imported version.", default: "Reinstall default restores the last downloaded or imported version.")
                        ) {
                            WorkshopActionButton(
                                title: AppLocalization.string("Reinstall Default", default: "Reinstall Default"),
                                systemImage: "arrow.counterclockwise",
                                prominent: false
                            ) {
                                try? service.reinstallDefault(package: package, modelContext: modelContext)
                            }

                            if package.installSource == .workshop {
                                NavigationLink {
                                    SkillWorkshopDetailPage(packageName: package.name, baseURL: workshopBaseURL)
                                } label: {
                                    Label(AppLocalization.string("View Workshop Listing", default: "View Workshop Listing"), systemImage: "arrow.right.circle")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 920, alignment: .leading)
                }
                .background(workshopBackgroundGradient(colors: skillTheme.backgroundGradient).ignoresSafeArea())
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Skill Unavailable", default: "Skill Unavailable"),
                    systemImage: "sparkles",
                    description: Text(AppLocalization.string("The selected skill could not be found.", default: "The selected skill could not be found."))
                )
            }
        }
        .navigationTitle(navigationTitle)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var package: WorkshopSkillPackage? {
        packages.first { $0.packageIdentifier == packageIdentifier }
    }

    private var navigationTitle: String {
        guard let package else { return "" }
        return package.nickname.isEmpty ? package.name : package.nickname
    }

    private var skillTheme: WorkshopStoreTheme {
        WorkshopStoreTheme(
            heroGradient: [
                Color(red: 0.12, green: 0.17, blue: 0.38),
                Color(red: 0.15, green: 0.46, blue: 0.90),
                Color(red: 0.20, green: 0.73, blue: 0.72)
            ],
            featureGradient: [],
            backgroundGradient: [
                Color.blue.opacity(0.14),
                Color.orange.opacity(0.10),
                Color.clear
            ],
            glyphGradient: [Color.orange.opacity(0.92), Color.pink.opacity(0.92)],
            heroSymbol: "sparkles",
            featuredSymbol: "sparkles.rectangle.stack.fill"
        )
    }

    private func installState(for package: WorkshopSkillPackage) -> SkillWorkshopInstallState {
        package.hasEdits ? .edited : .installed
    }

    private func metadata(for package: WorkshopSkillPackage) -> [String] {
        [package.installSource.displayName, package.author, package.version]
            .filter { $0.isEmpty == false }
    }

    private func overviewCard(for package: WorkshopSkillPackage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppLocalization.string("Overview", default: "Overview"))
                .font(.title3.weight(.bold))

            VStack(alignment: .leading, spacing: 10) {
                detailRow(title: AppLocalization.string("Source", default: "Source"), value: package.installSource.displayName)
                if package.author.isEmpty == false {
                    detailRow(title: AppLocalization.string("Author", default: "Author"), value: package.author)
                }
                if package.version.isEmpty == false {
                    detailRow(title: AppLocalization.string("Version", default: "Version"), value: package.version)
                }
                if package.hasEdits {
                    detailRow(title: AppLocalization.string("Status", default: "Status"), value: AppLocalization.string("Edited locally", default: "Edited locally"))
                }
            }
        }
        .padding(22)
        .background(WorkshopCardBackground())
    }

    private func actionsCard(for package: WorkshopSkillPackage) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(AppLocalization.string("Actions", default: "Actions"))
                .font(.title3.weight(.bold))

            Toggle(AppLocalization.string("Enabled", default: "Enabled"), isOn: enabledBinding(for: package))
                .toggleStyle(.switch)

            Text(AppLocalization.format("Downloaded on %@", default: "Downloaded on %@", package.downloadedAt.formatted(date: .abbreviated, time: .shortened)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(22)
        .background(WorkshopCardBackground())
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .foregroundStyle(.primary)
        }
    }

    private func enabledBinding(for package: WorkshopSkillPackage) -> Binding<Bool> {
        Binding(
            get: { package.enabled },
            set: { newValue in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    package.enabled = newValue
                    package.updatedAt = .now
                }
                try? modelContext.save()
            }
        )
    }

    private func skillBinding(for package: WorkshopSkillPackage) -> Binding<String> {
        Binding(
            get: { package.skillText },
            set: { newValue in
                package.skillText = newValue
                package.updatedAt = .now
                try? modelContext.save()
            }
        )
    }
}

#if os(macOS)
struct InstalledSkillDetailWindowView: View {
    let packageIdentifier: String

    @Query private var records: [ModelServiceSettings]

    var body: some View {
        NavigationStack {
            InstalledSkillDetailPage(
                packageIdentifier: packageIdentifier,
                workshopBaseURL: workshopBaseURL
            )
        }
    }

    private var workshopBaseURL: String {
        let settings = records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
        return WorkshopSkillService().normalizedBaseURL(settings?.workshopBaseURL ?? "")
    }
}
#endif

struct InstalledPromptDetailPage: View {
    let kind: WorkshopPromptKind
    let packageIdentifier: String
    let workshopBaseURL: String

    @Environment(\.modelContext) private var modelContext
    @Query private var settingsRecords: [ModelServiceSettings]
    @Query private var packages: [WorkshopPromptPackage]

    private let service = WorkshopPromptService()

    var body: some View {
        Group {
            if let package {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        WorkshopDetailHeroCard(
                            theme: promptTheme,
                            title: navigationTitle,
                            subtitle: kind.singularDisplayName,
                            description: package.summaryText,
                            statusStyle: WorkshopStoreStatusStyle.installState(installState(for: package)),
                            metadata: metadata(for: package)
                        )

                        overviewCard(for: package)
                        actionsCard(for: package)

                        WorkshopEditorCard(
                            title: kind.currentPromptTitle,
                            subtitle: AppLocalization.string("Changes here update the installed prompt immediately.", default: "Changes here update the installed prompt immediately."),
                            text: promptBinding(for: package),
                            footer: AppLocalization.string("Reinstall default restores the last downloaded or imported version.", default: "Reinstall default restores the last downloaded or imported version.")
                        ) {
                            WorkshopActionButton(
                                title: AppLocalization.string("Reinstall Default", default: "Reinstall Default"),
                                systemImage: "arrow.counterclockwise",
                                prominent: false
                            ) {
                                try? service.reinstallDefault(package: package, modelContext: modelContext)
                            }

                            if package.installSource == .workshop {
                                NavigationLink {
                                    WorkshopPromptDetailPage(kind: kind, packageName: package.name, baseURL: workshopBaseURL)
                                } label: {
                                    Label(AppLocalization.string("View Workshop Listing", default: "View Workshop Listing"), systemImage: "arrow.right.circle")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                            }
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 920, alignment: .leading)
                }
                .background(workshopBackgroundGradient(colors: promptTheme.backgroundGradient).ignoresSafeArea())
            } else {
                ContentUnavailableView(
                    AppLocalization.format("%@ Unavailable", default: "%@ Unavailable", kind.singularDisplayName),
                    systemImage: "text.bubble",
                    description: Text(AppLocalization.string("The selected prompt could not be found.", default: "The selected prompt could not be found."))
                )
            }
        }
        .navigationTitle(navigationTitle)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var package: WorkshopPromptPackage? {
        packages.first { $0.packageIdentifier == packageIdentifier }
    }

    private var navigationTitle: String {
        guard let package else { return "" }
        return package.nickname.isEmpty ? package.name : package.nickname
    }

    private var settings: ModelServiceSettings? {
        settingsRecords.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? settingsRecords.first
    }

    private var promptTheme: WorkshopStoreTheme {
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
            featuredSymbol: "doc.text.image.fill"
        )
    }

    private func installState(for package: WorkshopPromptPackage) -> PromptWorkshopInstallState {
        package.hasEdits ? .edited : .installed
    }

    private func metadata(for package: WorkshopPromptPackage) -> [String] {
        [package.installSource.displayName, package.author, package.version]
            .filter { $0.isEmpty == false }
    }

    private func overviewCard(for package: WorkshopPromptPackage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppLocalization.string("Overview", default: "Overview"))
                .font(.title3.weight(.bold))

            VStack(alignment: .leading, spacing: 10) {
                detailRow(title: AppLocalization.string("Source", default: "Source"), value: package.installSource.displayName)
                if package.author.isEmpty == false {
                    detailRow(title: AppLocalization.string("Author", default: "Author"), value: package.author)
                }
                if package.version.isEmpty == false {
                    detailRow(title: AppLocalization.string("Version", default: "Version"), value: package.version)
                }
                if package.hasEdits {
                    detailRow(title: AppLocalization.string("Status", default: "Status"), value: AppLocalization.string("Edited locally", default: "Edited locally"))
                }
            }
        }
        .padding(22)
        .background(WorkshopCardBackground())
    }

    private func actionsCard(for package: WorkshopPromptPackage) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(AppLocalization.string("Actions", default: "Actions"))
                .font(.title3.weight(.bold))

            if let settings {
                WorkshopActionButton(
                    title: AppLocalization.string("Use This Prompt", default: "Use This Prompt"),
                    systemImage: "checkmark.circle.fill",
                    prominent: true
                ) {
                    apply(package: package, to: settings)
                }
            }

            Text(AppLocalization.format("Downloaded on %@", default: "Downloaded on %@", package.downloadedAt.formatted(date: .abbreviated, time: .shortened)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(22)
        .background(WorkshopCardBackground())
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .foregroundStyle(.primary)
        }
    }

    private func promptBinding(for package: WorkshopPromptPackage) -> Binding<String> {
        Binding(
            get: { package.promptText },
            set: { newValue in
                package.promptText = newValue
                package.updatedAt = .now
                syncSelectedPromptIfNeeded(package)
                try? modelContext.save()
            }
        )
    }

    private func apply(package: WorkshopPromptPackage, to settings: ModelServiceSettings) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            PromptPackageSelectionSupport.setSelectedPackageIdentifier(package.packageIdentifier, kind: kind, settings: settings)
            PromptPackageSelectionSupport.assignPromptText(package.promptText, kind: kind, settings: settings)
            settings.updatedAt = .now
        }
        try? modelContext.save()
    }

    private func syncSelectedPromptIfNeeded(_ package: WorkshopPromptPackage) {
        guard let settings,
              PromptPackageSelectionSupport.selectedPackageIdentifier(kind: kind, settings: settings) == package.packageIdentifier else {
            return
        }

        PromptPackageSelectionSupport.assignPromptText(package.promptText, kind: kind, settings: settings)
        settings.updatedAt = .now
    }
}
