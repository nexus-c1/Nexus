import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SkillSettingsPage: View {
    let wrapsInNavigationStack: Bool

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]
    @Query private var packages: [WorkshopSkillPackage]
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif
    @State private var isImportingPackage = false
    @State private var isPresentingGitHubInstall = false
    @State private var githubRepositoryURL = ""
    @State private var isInstallingFromGitHub = false
    @State private var workshopRoute: SkillWorkshopRoute?
    @State private var importError: String?

    var body: some View {
        Group {
            if wrapsInNavigationStack {
                NavigationStack {
                    navigablePageContent
                }
            } else {
                navigablePageContent
            }
        }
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
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private var downloadedPackages: [WorkshopSkillPackage] {
        packages.sorted { lhs, rhs in
            let left = lhs.nickname.isEmpty ? lhs.name : lhs.nickname
            let right = rhs.nickname.isEmpty ? rhs.name : rhs.nickname
            return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
        }
    }

    private var navigablePageContent: some View {
        pageContent
            .navigationDestination(item: $workshopRoute) { route in
                if let settings {
                    SkillWorkshopDetailPage(
                        packageName: route.packageName,
                        baseURL: resolvedWorkshopBaseURL(from: settings)
                    )
                }
            }
    }

    private var pageContent: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("General", default: "General")) {
                        Toggle(AppLocalization.string("Enable Skills", default: "Enable Skills"), isOn: skillsEnabledBinding(for: settings))
                        Text(AppLocalization.string("Skills are separate from Tools. Nexus can load an enabled skill when it helps with a request.", default: "Skills are separate from Tools. Nexus can load an enabled skill when it helps with a request."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Section {
                        if downloadedPackages.isEmpty {
                            Text(AppLocalization.string("No skills downloaded yet.", default: "No skills downloaded yet."))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(downloadedPackages) { package in
                                skillRowButton(package: package, settings: settings)
                                    .contextMenu {
                                        Button(package.enabled
                                            ? AppLocalization.string("Disable", default: "Disable")
                                            : AppLocalization.string("Enable", default: "Enable")) {
                                            package.enabled.toggle()
                                            package.updatedAt = .now
                                            try? modelContext.save()
                                        }
                                        if package.installSource == .workshop {
                                            Button(AppLocalization.string("View Workshop Listing", default: "View Workshop Listing")) {
                                                workshopRoute = SkillWorkshopRoute(packageName: package.name)
                                            }
                                        }
                                        Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                                            delete(package: package)
                                        }
                                    }
#if !os(macOS)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                                            delete(package: package)
                                        }
                                    }
#endif
                            }
                        }
                    } header: {
                        Text(AppLocalization.string("Downloaded Skills", default: "Downloaded Skills"))
                    } footer: {
                        Text(AppLocalization.string("Only enabled skills are available to Nexus during chat.", default: "Only enabled skills are available to Nexus during chat."))
                    }

                    Section {
#if os(macOS)
                        Button(AppLocalization.string("Open Workshop", default: "Open Workshop")) {
                            openWindow(id: "skill-workshop")
                        }
                        .buttonStyle(.bordered)
#else
                        NavigationLink {
                            SkillWorkshopBrowserPage(baseURL: resolvedWorkshopBaseURL(from: settings))
                        } label: {
                            Text(AppLocalization.string("Browse Workshop", default: "Browse Workshop"))
                        }
#endif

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
                        Text(AppLocalization.string("Download skills from Workshop, import a local ZIP package, or install directly from a GitHub repository.", default: "Download skills from Workshop, import a local ZIP package, or install directly from a GitHub repository."))
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Skills Unavailable", default: "Skills Unavailable"),
                    systemImage: "sparkles",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Skills", default: "Skills"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private func resolvedWorkshopBaseURL(from settings: ModelServiceSettings) -> String {
        WorkshopSkillService().normalizedBaseURL(settings.workshopBaseURL ?? "")
    }

    private func skillsEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.skillsEnabled ?? true },
            set: { newValue in
                settings.skillsEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func delete(package: WorkshopSkillPackage) {
        modelContext.delete(package)
        try? modelContext.save()
    }

    private func handlePackageImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                _ = try WorkshopSkillService().importPackage(from: url, modelContext: modelContext)
            } catch {
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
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
                    Text(AppLocalization.string("Paste a GitHub repository URL. Nexus will download the repository ZIP, extract the package, and install it.", default: "Paste a GitHub repository URL. Nexus will download the repository ZIP, extract the package, and install it."))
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

    @ViewBuilder
    private func skillRowButton(package: WorkshopSkillPackage, settings: ModelServiceSettings) -> some View {
#if os(macOS)
        Button {
            openWindow(id: "installed-skill-detail", value: package.packageIdentifier)
        } label: {
            skillRow(package: package, settings: settings)
        }
        .buttonStyle(.plain)
#else
        NavigationLink {
            InstalledSkillDetailPage(
                packageIdentifier: package.packageIdentifier,
                workshopBaseURL: resolvedWorkshopBaseURL(from: settings)
            )
        } label: {
            skillRow(package: package, settings: settings)
        }
        .buttonStyle(.plain)
#endif
    }

    @ViewBuilder
    private func skillRow(package: WorkshopSkillPackage, settings: ModelServiceSettings) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(package.nickname.isEmpty ? package.name : package.nickname)
                        .font(.body.weight(.semibold))
                    if package.enabled && (settings.skillsEnabled ?? true) {
                        Text(AppLocalization.string("On", default: "On"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(0.16)))
                            .foregroundStyle(.green)
                    } else if package.enabled {
                        Text(AppLocalization.string("Paused", default: "Paused"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.16)))
                            .foregroundStyle(.orange)
                    }
                }

                if package.summaryText.isEmpty == false {
                    Text(package.summaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Text(skillMetaLine(for: package))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 12)

            Image(systemName: package.enabled && (settings.skillsEnabled ?? true) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(package.enabled && (settings.skillsEnabled ?? true) ? Color.green : Color.secondary)
        }
        .padding(.vertical, 4)
    }

    private func skillMetaLine(for package: WorkshopSkillPackage) -> String {
        [
            package.author,
            package.version.isEmpty ? "" : AppLocalization.format("Version %@", default: "Version %@", package.version),
            package.hasEdits ? AppLocalization.string("Edited", default: "Edited") : ""
        ]
            .filter { $0.isEmpty == false }
            .joined(separator: " · ")
    }

    @MainActor
    private func installFromGitHub() async {
        isInstallingFromGitHub = true
        defer { isInstallingFromGitHub = false }

        do {
            _ = try await WorkshopSkillService().installFromGitHub(
                repositoryURL: githubRepositoryURL,
                modelContext: modelContext
            )
            isPresentingGitHubInstall = false
        } catch {
            importError = error.localizedDescription
        }
    }
}
