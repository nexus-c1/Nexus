import SwiftUI
import SwiftData

struct StorageSettingsPage: View {
    @Environment(\.scenePhase) private var scenePhase

    let wrapsInNavigationStack: Bool

    @Query private var conversations: [Conversation]
    @Query private var localRuntimeModels: [LocalRuntimeModelAsset]
    @Query private var workshopPromptPackages: [WorkshopPromptPackage]
    @Query private var workshopSkillPackages: [WorkshopSkillPackage]

    @State private var snapshot: AppStorageSnapshot?
    @State private var isLoading = false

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
        .task {
            await refreshSnapshot()
        }
        .task {
            await autoRefreshLoop()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else {
                return
            }
            Task {
                await refreshSnapshot()
            }
        }
    }

    private var pageContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let snapshot {
                    StorageOverviewCard(snapshot: snapshot)

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(snapshot.categories) { category in
                            StorageCategoryRow(category: category, totalBytes: snapshot.totalBytes)
                        }
                    }

                    if snapshot.localModelItems.isEmpty == false {
                        storageSection(
                            title: AppLocalization.string("Largest Local Models", default: "Largest Local Models"),
                            subtitle: AppLocalization.string(
                                "Your downloaded on-device models usually take the most space.",
                                default: "Your downloaded on-device models usually take the most space."
                            )
                        ) {
                            ForEach(snapshot.localModelItems) { item in
                                StorageDetailRow(
                                    title: item.name,
                                    subtitle: item.subtitle,
                                    sizeText: formattedBytes(item.sizeBytes)
                                )
                            }
                        }
                    }

                    if snapshot.otherItems.isEmpty == false {
                        storageSection(
                            title: AppLocalization.string("Largest Other Files", default: "Largest Other Files"),
                            subtitle: AppLocalization.string(
                                "These are the biggest remaining files stored by the app.",
                                default: "These are the biggest remaining files stored by the app."
                            )
                        ) {
                            ForEach(snapshot.otherItems) { item in
                                StorageDetailRow(
                                    title: item.name,
                                    subtitle: item.subtitle,
                                    sizeText: formattedBytes(item.sizeBytes)
                                )
                            }
                        }
                    }
                } else if isLoading {
                    ProgressView(AppLocalization.string("Inspecting Storage…", default: "Inspecting Storage…"))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 32)
                } else {
                    ContentUnavailableView(
                        AppLocalization.string("Storage Unavailable", default: "Storage Unavailable"),
                        systemImage: "internaldrive",
                        description: Text(
                            AppLocalization.string(
                                "Nexus could not inspect local storage right now.",
                                default: "Nexus could not inspect local storage right now."
                            )
                        )
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 32)
                }
            }
            .padding()
        }
        .navigationTitle(AppLocalization.string("Storage", default: "Storage"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private func refreshSnapshot() async {
        guard isLoading == false else {
            return
        }
        isLoading = true
        let runtimeDisplayNames = localRuntimeModels.reduce(into: [String: String]()) { result, model in
            let path = model.localFilePath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard path.isEmpty == false else {
                return
            }
            result[path] = model.displayName
        }
        let result = AppStorageInspector.makeSnapshot(
            conversationCount: conversations.count,
            installedModelCount: localRuntimeModels.filter(\.isInstalled).count,
            promptPackageCount: workshopPromptPackages.count,
            skillPackageCount: workshopSkillPackages.count,
            runtimeModelDisplayNamesByPath: runtimeDisplayNames
        )
        await MainActor.run {
            snapshot = result
            isLoading = false
        }
    }

    private func autoRefreshLoop() async {
        while Task.isCancelled == false {
            try? await Task.sleep(for: .seconds(20))
            guard Task.isCancelled == false else {
                return
            }
            await refreshSnapshot()
        }
    }

    private func storageSection<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func formattedBytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}

private struct StorageOverviewCard: View {
    let snapshot: AppStorageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(AppLocalization.string("Nexus Storage", default: "Nexus Storage"))
                    .font(.title3.weight(.bold))
                Spacer()
                Text(
                    AppLocalization.format(
                        "%@ used",
                        default: "%@ used",
                        ByteCountFormatter.string(fromByteCount: snapshot.totalBytes, countStyle: .file)
                    )
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            StorageUsageBar(categories: snapshot.categories, totalBytes: snapshot.totalBytes)
                .frame(height: 22)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 140), spacing: 10, alignment: .leading)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(snapshot.categories.filter { $0.sizeBytes > 0 }) { category in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(category.color)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.title)
                                .font(.caption.weight(.semibold))
                            Text(ByteCountFormatter.string(fromByteCount: category.sizeBytes, countStyle: .file))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.secondary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct StorageUsageBar: View {
    let categories: [AppStorageCategory]
    let totalBytes: Int64

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let segments = segmentWidths(totalWidth: width)
            HStack(spacing: 2) {
                ForEach(Array(zip(categories.filter { $0.sizeBytes > 0 }, segments)), id: \.0.id) { category, segmentWidth in
                    Rectangle()
                        .fill(category.color)
                        .frame(width: segmentWidth)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
            )
        }
    }

    private func segmentWidth(for bytes: Int64, totalWidth: CGFloat) -> CGFloat {
        guard totalBytes > 0 else {
            return 0
        }
        return max((CGFloat(bytes) / CGFloat(totalBytes)) * totalWidth, 6)
    }

    private func segmentWidths(totalWidth: CGFloat) -> [CGFloat] {
        let visibleCategories = categories.filter { $0.sizeBytes > 0 }
        guard visibleCategories.isEmpty == false, totalWidth > 0 else {
            return []
        }

        let spacing = CGFloat(max(visibleCategories.count - 1, 0) * 2)
        let usableWidth = max(totalWidth - spacing, 0)
        let rawWidths = visibleCategories.map { segmentWidth(for: $0.sizeBytes, totalWidth: usableWidth) }
        let rawTotal = rawWidths.reduce(0, +)

        guard rawTotal > usableWidth, rawTotal > 0 else {
            return rawWidths
        }

        let scale = usableWidth / rawTotal
        return rawWidths.map { $0 * scale }
    }
}

private struct StorageCategoryRow: View {
    let category: AppStorageCategory
    let totalBytes: Int64

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(category.color)
                .frame(width: 12, height: 44)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(category.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: category.sizeBytes, countStyle: .file))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Text(category.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if totalBytes > 0 {
                    Text(
                        AppLocalization.format(
                            "%d%% of app storage",
                            default: "%d%% of app storage",
                            Int(((Double(category.sizeBytes) / Double(totalBytes)) * 100).rounded())
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.secondary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct StorageDetailRow: View {
    let title: String
    let subtitle: String
    let sizeText: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Text(sizeText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Divider()
                .padding(.leading, 16)
        }
    }
}

private struct AppStorageSnapshot {
    let categories: [AppStorageCategory]
    let localModelItems: [AppStorageDetailItem]
    let otherItems: [AppStorageDetailItem]
    let totalBytes: Int64
}

private struct AppStorageCategory: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let sizeBytes: Int64
    let color: Color
}

private struct AppStorageDetailItem: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let sizeBytes: Int64
}

private enum AppStorageInspector {
    static func makeSnapshot(
        conversationCount: Int,
        installedModelCount: Int,
        promptPackageCount: Int,
        skillPackageCount: Int,
        runtimeModelDisplayNamesByPath: [String: String]
    ) -> AppStorageSnapshot {
        let fileManager = FileManager.default
        let appSupportURL = try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let cachesURL = try? fileManager.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let documentsURL = try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let temporaryURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let bundleDirectoryURL = appSupportURL?.appending(path: Bundle.main.bundleIdentifier ?? "Nexus", directoryHint: .isDirectory)
        let localRuntimeURL = bundleDirectoryURL?.appending(path: "LocalRuntime", directoryHint: .isDirectory)
        let localRuntimeModelsURL = localRuntimeURL?.appending(path: "Models", directoryHint: .isDirectory)
        let localRuntimeDownloadStateURL = localRuntimeURL?.appending(path: "DownloadState", directoryHint: .isDirectory)
        let localRuntimeStagedURL = localRuntimeURL?.appending(path: "StagedDownloads", directoryHint: .isDirectory)

        let swiftDataBytes = sizeForMatchingFiles(in: appSupportURL) { candidate in
            candidate.lastPathComponent.hasPrefix("default.store")
        }
        let appSupportTotal = recursiveSize(of: appSupportURL)
        let bundleDirectoryTotal = recursiveSize(of: bundleDirectoryURL)
        let localRuntimeTotal = recursiveSize(of: localRuntimeURL)
        let localModelBytes = recursiveSize(of: localRuntimeModelsURL)
        let downloadStateBytes = recursiveSize(of: localRuntimeDownloadStateURL) + recursiveSize(of: localRuntimeStagedURL)
        let cacheBytes = recursiveSize(of: cachesURL)
        let temporaryBytes = recursiveSize(of: temporaryURL)
        let documentsBytes = recursiveSize(of: documentsURL)
        let chatsAndDataBytes = swiftDataBytes
        let downloadsAndTempBytes = downloadStateBytes + temporaryBytes
        let bundleNonRuntimeBytes = max(bundleDirectoryTotal - localRuntimeTotal, 0)
        let appSupportNonBundleBytes = max(appSupportTotal - swiftDataBytes - bundleDirectoryTotal, 0)
        let otherAppDataBytes = appSupportNonBundleBytes + bundleNonRuntimeBytes

        let categories = [
            AppStorageCategory(
                id: "chats",
                title: AppLocalization.string("Chat History", default: "Chat History"),
                subtitle: AppLocalization.format(
                    "%d conversation(s), settings, prompt packages, and skill packages.",
                    default: "%d conversation(s), settings, prompt packages, and skill packages.",
                    conversationCount
                ),
                sizeBytes: chatsAndDataBytes,
                color: .blue
            ),
            AppStorageCategory(
                id: "models",
                title: AppLocalization.string("Local Models", default: "Local Models"),
                subtitle: AppLocalization.format(
                    "%d installed model(s) stored for On-Device Models.",
                    default: "%d installed model(s) stored for On-Device Models.",
                    installedModelCount
                ),
                sizeBytes: localModelBytes,
                color: .green
            ),
            AppStorageCategory(
                id: "downloads",
                title: AppLocalization.string("Downloads & Temporary Files", default: "Downloads & Temporary Files"),
                subtitle: AppLocalization.string(
                    "Background downloads, resumable transfers, and temporary working files.",
                    default: "Background downloads, resumable transfers, and temporary working files."
                ),
                sizeBytes: downloadsAndTempBytes,
                color: .orange
            ),
            AppStorageCategory(
                id: "cache",
                title: AppLocalization.string("Cache", default: "Cache"),
                subtitle: AppLocalization.string(
                    "Reusable app cache data that may be rebuilt later.",
                    default: "Reusable app cache data that may be rebuilt later."
                ),
                sizeBytes: cacheBytes,
                color: .yellow
            ),
            AppStorageCategory(
                id: "documents",
                title: AppLocalization.string("Files & Exports", default: "Files & Exports"),
                subtitle: AppLocalization.string(
                    "Documents or exported files kept inside the app sandbox.",
                    default: "Documents or exported files kept inside the app sandbox."
                ),
                sizeBytes: documentsBytes,
                color: .purple
            ),
            AppStorageCategory(
                id: "other",
                title: AppLocalization.string("Other App Data", default: "Other App Data"),
                subtitle: AppLocalization.format(
                    "%d prompt package(s) and %d skill package(s), plus additional app support files.",
                    default: "%d prompt package(s) and %d skill package(s), plus additional app support files.",
                    promptPackageCount,
                    skillPackageCount
                ),
                sizeBytes: otherAppDataBytes,
                color: .gray
            )
        ]

        let localModelItems = topFiles(in: localRuntimeModelsURL, limit: 5).map { file in
            AppStorageDetailItem(
                id: file.path,
                name: runtimeModelDisplayNamesByPath[file.path] ?? file.name,
                subtitle: AppLocalization.string("Installed local model", default: "Installed local model"),
                sizeBytes: file.sizeBytes
            )
        }

        let otherRoots = [appSupportURL, cachesURL, documentsURL, temporaryURL]
        let otherItems = topFiles(in: otherRoots, limit: 6)
            .filter { file in
                localRuntimeModelsURL.map { isDescendant(file.path, of: $0) } != true
                    && localRuntimeDownloadStateURL.map { isDescendant(file.path, of: $0) } != true
                    && localRuntimeStagedURL.map { isDescendant(file.path, of: $0) } != true
            }
            .map { file in
                AppStorageDetailItem(
                    id: file.path,
                    name: friendlyName(for: file.path),
                    subtitle: friendlySubtitle(for: file.path),
                    sizeBytes: file.sizeBytes
                )
            }

        return AppStorageSnapshot(
            categories: categories.filter { $0.sizeBytes > 0 },
            localModelItems: localModelItems,
            otherItems: otherItems,
            totalBytes: chatsAndDataBytes + localModelBytes + downloadsAndTempBytes + cacheBytes + documentsBytes + otherAppDataBytes
        )
    }

    private static func friendlyName(for path: String) -> String {
        let fileName = URL(fileURLWithPath: path).lastPathComponent
        if fileName.hasPrefix("default.store") {
            return AppLocalization.string("Chat history database", default: "Chat history database")
        }
        if fileName.hasPrefix("CFNetworkDownload") {
            return AppLocalization.string("Temporary download file", default: "Temporary download file")
        }
        return fileName
    }

    private static func friendlySubtitle(for path: String) -> String {
        let normalizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
        if normalizedPath.hasPrefix(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).standardizedFileURL.path) {
            return AppLocalization.string("Temporary app file", default: "Temporary app file")
        }
        if normalizedPath.contains("/Caches/") {
            return AppLocalization.string("Cached app data", default: "Cached app data")
        }
        if normalizedPath.contains("/Documents/") {
            return AppLocalization.string("Saved document", default: "Saved document")
        }
        if normalizedPath.contains("default.store") {
            return AppLocalization.string("Chats, settings, prompts, and skills", default: "Chats, settings, prompts, and skills")
        }
        return AppLocalization.string("Other app data", default: "Other app data")
    }

    private static func recursiveSize(of url: URL?) -> Int64 {
        guard let url else {
            return 0
        }
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return 0
        }
        if isDirectory.boolValue == false {
            let attributes = try? fileManager.attributesOfItem(atPath: url.path)
            return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }

        let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        var total: Int64 = 0
        while let candidate = enumerator?.nextObject() as? URL {
            let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else {
                continue
            }
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    private static func sizeForMatchingFiles(in rootURL: URL?, predicate: (URL) -> Bool) -> Int64 {
        guard let rootURL else {
            return 0
        }
        let fileManager = FileManager.default
        let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        var total: Int64 = 0
        while let candidate = enumerator?.nextObject() as? URL {
            guard predicate(candidate) else {
                continue
            }
            let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else {
                continue
            }
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    private static func topFiles(in rootURL: URL?, limit: Int) -> [DebugFileItem] {
        topFiles(in: [rootURL], limit: limit)
    }

    private static func topFiles(in roots: [URL?], limit: Int) -> [DebugFileItem] {
        let fileManager = FileManager.default
        var items: [DebugFileItem] = []
        for rootURL in roots.compactMap({ $0 }) {
            let enumerator = fileManager.enumerator(
                at: rootURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            while let candidate = enumerator?.nextObject() as? URL {
                let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values?.isRegularFile == true else {
                    continue
                }
                items.append(
                    DebugFileItem(
                        path: candidate.path,
                        sizeBytes: Int64(values?.fileSize ?? 0)
                    )
                )
            }
        }

        let deduplicated = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return deduplicated.values
            .sorted { left, right in
                if left.sizeBytes == right.sizeBytes {
                    return left.path < right.path
                }
                return left.sizeBytes > right.sizeBytes
            }
            .prefix(limit)
            .map { $0 }
    }

    private struct DebugFileItem {
        let path: String
        let sizeBytes: Int64

        var name: String { URL(fileURLWithPath: path).lastPathComponent }
    }

    private static func isDescendant(_ candidatePath: String, of rootURL: URL) -> Bool {
        let candidate = URL(fileURLWithPath: candidatePath).standardizedFileURL.path
        let rootPath = rootURL.standardizedFileURL.path
        let rootPrefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return candidate == rootPath || candidate.hasPrefix(rootPrefix)
    }
}
