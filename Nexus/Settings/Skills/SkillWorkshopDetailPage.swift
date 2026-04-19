import SwiftUI
import SwiftData

struct SkillWorkshopDetailPage: View {
    let packageName: String
    let baseURL: String

    @Environment(\.modelContext) private var modelContext
    @Query private var packages: [WorkshopSkillPackage]

    @State private var detail: WorkshopSkillDetail?
    @State private var isLoading = false
    @State private var isDownloading = false
    @State private var loadError: String?

    private let service = WorkshopSkillService()

    var body: some View {
        ScrollView {
            Group {
                if let detail {
                    VStack(alignment: .leading, spacing: 24) {
                        detailHeroCard(detail)
                        actionCard(detail)
                        if detail.info.shortDescription.isEmpty == false {
                            descriptionCard(detail)
                        }
                        previewCard(detail)
                    }
                    .padding(20)
                    .frame(maxWidth: 920, alignment: .leading)
                } else if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                            .controlSize(.large)
                        Text(AppLocalization.string("Loading skill…", default: "Loading skill…"))
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    ContentUnavailableView(
                        AppLocalization.string("Skill Unavailable", default: "Skill Unavailable"),
                        systemImage: "sparkles",
                        description: Text(loadError ?? AppLocalization.string("The skill could not be loaded.", default: "The skill could not be loaded."))
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            }
        }
        .background(detailBackground.ignoresSafeArea())
        .navigationTitle(detail?.listItem.displayName ?? packageName)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task(id: baseURL + packageName) {
            await load()
        }
    }

    private var detailBackground: some View {
        LinearGradient(
            colors: [
                Color.blue.opacity(0.14),
                Color.orange.opacity(0.10),
                Color.clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var existingPackage: WorkshopSkillPackage? {
        packages.first {
            $0.packageIdentifier == WorkshopSkillService.packageIdentifier(for: packageName)
        }
    }

    private var installState: SkillWorkshopInstallState {
        guard let existingPackage else {
            return .notInstalled
        }

        if existingPackage.hasEdits {
            return .edited
        }

        let latestVersion = detail?.info.version.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if latestVersion.isEmpty == false && existingPackage.version.isEmpty == false && existingPackage.version != latestVersion {
            return .updateAvailable
        }
        return .installed
    }

    private func detailHeroCard(_ detail: WorkshopSkillDetail) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.12, green: 0.17, blue: 0.38),
                            Color(red: 0.15, green: 0.46, blue: 0.90),
                            Color(red: 0.20, green: 0.73, blue: 0.72)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.black.opacity(0.14), radius: 24, y: 16)

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(.white.opacity(0.15))
                        Image(systemName: "sparkles.rectangle.stack.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 72, height: 72)

                    Spacer(minLength: 16)

                    Text(installState.label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.white.opacity(0.16), in: Capsule())
                }

                Text(detail.listItem.displayName)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)

                Text(detail.info.shortDescription.isEmpty ? AppLocalization.string("Skills", default: "Skills") : detail.info.shortDescription)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.88))

                HStack(spacing: 10) {
                    if detail.info.author.isEmpty == false {
                        detailMetaPill(text: detail.info.author)
                    }
                    if detail.info.version.isEmpty == false {
                        detailMetaPill(text: AppLocalization.format("Version %@", default: "Version %@", detail.info.version))
                    }
                }
            }
            .padding(28)
        }
        .frame(minHeight: 240)
    }

    private func actionCard(_ detail: WorkshopSkillDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(AppLocalization.string("Download", default: "Download"))
                    .font(.title3.weight(.bold))
                Spacer()
                if let existingPackage {
                    installStatusBadge(for: existingPackage)
                }
            }

            if installState != .installed && installState != .edited {
                Button(installState == .notInstalled
                    ? AppLocalization.string("Get", default: "Get")
                    : AppLocalization.string("Update", default: "Update")) {
                    Task {
                        await download()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isDownloading)
            }

            if let existingPackage {
                if existingPackage.hasEdits {
                    Button(AppLocalization.string("Reinstall Default", default: "Reinstall Default")) {
                        try? service.reinstallDefault(package: existingPackage, modelContext: modelContext)
                    }
                    .buttonStyle(.bordered)

                    Text(AppLocalization.string("This installed copy was edited locally. Reinstall default rewrites it back to the last downloaded or imported version.", default: "This installed copy was edited locally. Reinstall default rewrites it back to the last downloaded or imported version."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle(AppLocalization.string("Enabled", default: "Enabled"), isOn: enabledBinding(for: existingPackage))
                Text(AppLocalization.format("Downloaded on %@", default: "Downloaded on %@", existingPackage.downloadedAt.formatted(date: .abbreviated, time: .shortened)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .background(detailCardBackground)
    }

    private func descriptionCard(_ detail: WorkshopSkillDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppLocalization.string("Description", default: "Description"))
                .font(.title3.weight(.bold))
            Text(detail.info.shortDescription)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .padding(22)
        .background(detailCardBackground)
    }

    private func previewCard(_ detail: WorkshopSkillDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppLocalization.string("Preview", default: "Preview"))
                .font(.title3.weight(.bold))
            RenderedMarkdownText(sourceText: detail.skillText, alignment: .leading)
                .padding(.vertical, 4)
        }
        .padding(22)
        .background(detailCardBackground)
    }

    private func detailMetaPill(text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.white.opacity(0.14), in: Capsule())
    }

    @ViewBuilder
    private func installStatusBadge(for package: WorkshopSkillPackage) -> some View {
        switch installState {
        case .installed:
            statusBadge(
                title: AppLocalization.string("Installed", default: "Installed"),
                color: .green
            )
        case .edited:
            statusBadge(
                title: AppLocalization.string("Edited", default: "Edited"),
                color: .orange
            )
        case .updateAvailable:
            statusBadge(
                title: AppLocalization.string("Update Available", default: "Update Available"),
                color: .blue
            )
        case .notInstalled:
            EmptyView()
        }
    }

    private func statusBadge(title: String, color: Color) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private var detailCardBackground: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(.thinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(0.24), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 16, y: 8)
    }

    private func enabledBinding(for package: WorkshopSkillPackage) -> Binding<Bool> {
        Binding(
            get: { package.enabled },
            set: { newValue in
                package.enabled = newValue
                package.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func load() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            detail = try await service.fetchDetail(name: packageName, baseURL: baseURL)
        } catch {
            detail = nil
            loadError = error.localizedDescription
        }
    }

    @MainActor
    private func download() async {
        loadError = nil
        isDownloading = true
        defer { isDownloading = false }
        do {
            if let detail {
                _ = try service.persist(detail: detail, modelContext: modelContext)
            } else {
                _ = try await service.download(name: packageName, baseURL: baseURL, modelContext: modelContext)
            }
        } catch {
            loadError = error.localizedDescription
        }
    }
}
