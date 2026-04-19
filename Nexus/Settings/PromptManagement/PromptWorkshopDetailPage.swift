import SwiftUI
import SwiftData

struct WorkshopPromptDetailPage: View {
    let kind: WorkshopPromptKind
    let packageName: String
    let baseURL: String

    @Environment(\.modelContext) private var modelContext
    @Query private var packages: [WorkshopPromptPackage]

    @State private var detail: WorkshopPromptDetail?
    @State private var isLoading = false
    @State private var isDownloading = false
    @State private var loadError: String?

    private let service = WorkshopPromptService()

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
                        Text(AppLocalization.string("Loading package…", default: "Loading package…"))
                            .font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    ContentUnavailableView(
                        AppLocalization.string("Workshop Package Unavailable", default: "Workshop Package Unavailable"),
                        systemImage: "shippingbox",
                        description: Text(loadError ?? AppLocalization.string("The workshop package could not be loaded.", default: "The workshop package could not be loaded."))
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                }
            }
        }
        .background(promptDetailBackground.ignoresSafeArea())
        .navigationTitle(detail?.listItem.displayName ?? packageName)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task(id: baseURL + packageName + kind.rawValue) {
            await load()
        }
    }

    private var promptDetailBackground: some View {
        LinearGradient(
            colors: [
                Color.orange.opacity(0.12),
                Color.blue.opacity(0.12),
                Color.clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var existingPackage: WorkshopPromptPackage? {
        packages.first {
            $0.packageIdentifier == WorkshopPromptService.packageIdentifier(for: kind, name: packageName)
        }
    }

    private var installState: PromptWorkshopInstallState {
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

    private func detailHeroCard(_ detail: WorkshopPromptDetail) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.17, blue: 0.43),
                            Color(red: 0.16, green: 0.44, blue: 0.90),
                            Color(red: 0.86, green: 0.35, blue: 0.20)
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
                        Image(systemName: "doc.text.image.fill")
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

                Text(detail.info.shortDescription.isEmpty ? kind.singularDisplayName : detail.info.shortDescription)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.88))

                HStack(spacing: 10) {
                    if detail.info.author.isEmpty == false {
                        promptDetailPill(text: detail.info.author)
                    }
                    if detail.info.version.isEmpty == false {
                        promptDetailPill(text: AppLocalization.format("Version %@", default: "Version %@", detail.info.version))
                    }
                    if let suggestedTemperature = detail.info.suggestedTemperature {
                        promptDetailPill(
                            text: "\(AppLocalization.string("Suggested Temperature", default: "Suggested Temperature")) \(suggestedTemperature.formatted(.number.precision(.fractionLength(1))))"
                        )
                    }
                }
            }
            .padding(28)
        }
        .frame(minHeight: 240)
    }

    private func actionCard(_ detail: WorkshopPromptDetail) -> some View {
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

                Text(
                    AppLocalization.format(
                        "Downloaded on %@",
                        default: "Downloaded on %@",
                        existingPackage.downloadedAt.formatted(date: .abbreviated, time: .shortened)
                    )
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .background(promptDetailCardBackground)
    }

    private func descriptionCard(_ detail: WorkshopPromptDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppLocalization.string("Description", default: "Description"))
                .font(.title3.weight(.bold))
            Text(detail.info.shortDescription)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .padding(22)
        .background(promptDetailCardBackground)
    }

    private func previewCard(_ detail: WorkshopPromptDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AppLocalization.string("Preview", default: "Preview"))
                .font(.title3.weight(.bold))
            RenderedMarkdownText(sourceText: detail.promptText, alignment: .leading)
                .padding(.vertical, 4)
        }
        .padding(22)
        .background(promptDetailCardBackground)
    }

    private func promptDetailPill(text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.white.opacity(0.14), in: Capsule())
    }

    @ViewBuilder
    private func installStatusBadge(for package: WorkshopPromptPackage) -> some View {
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

    private var promptDetailCardBackground: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(.thinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(0.24), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 16, y: 8)
    }

    private func load() async {
        isLoading = true
        loadError = nil
        do {
            detail = try await service.fetchDetail(kind: kind, name: packageName, baseURL: baseURL)
            isLoading = false
        } catch {
            detail = nil
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    @MainActor
    private func download() async {
        loadError = nil
        isDownloading = true
        do {
            if let detail {
                _ = try service.persist(detail: detail, modelContext: modelContext)
            } else {
                _ = try await service.download(kind: kind, name: packageName, baseURL: baseURL, modelContext: modelContext)
            }
        } catch {
            loadError = error.localizedDescription
        }
        isDownloading = false
    }
}

enum PromptWorkshopInstallState {
    case notInstalled
    case installed
    case edited
    case updateAvailable

    var label: String {
        switch self {
        case .notInstalled:
            return AppLocalization.string("Get", default: "Get")
        case .installed:
            return AppLocalization.string("Installed", default: "Installed")
        case .edited:
            return AppLocalization.string("Edited", default: "Edited")
        case .updateAvailable:
            return AppLocalization.string("Update Available", default: "Update Available")
        }
    }
}
