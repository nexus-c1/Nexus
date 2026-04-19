import SwiftUI

struct OnDeviceModelsHeroCard: View {
    let isActiveProvider: Bool
    let activeSourceName: String
    let activeModelName: String
    let storageFootprint: String
    let installedCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppLocalization.string("On-Device Models", default: "On-Device Models"))
                        .font(.title2.weight(.bold))
                    Text(
                        AppLocalization.string(
                            "Browse Hugging Face, import or download GGUF files, install them inside Nexus, and switch the active on-device model directly.",
                            default: "Browse Hugging Face, import or download GGUF files, install them inside Nexus, and switch the active on-device model directly."
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Label(
                    isActiveProvider
                        ? AppLocalization.string("Active Provider", default: "Active Provider")
                        : AppLocalization.string("Standby", default: "Standby"),
                    systemImage: isActiveProvider ? "checkmark.circle.fill" : "circle.dashed"
                )
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
            }

            LazyVGrid(
                columns: [
                    GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .leading)
                ],
                alignment: .leading,
                spacing: 12
            ) {
                summaryTile(
                    title: AppLocalization.string("Source", default: "Source"),
                    value: activeSourceName
                )
                summaryTile(
                    title: AppLocalization.string("Model", default: "Model"),
                    value: activeModelName
                )
                summaryTile(
                    title: AppLocalization.string("Storage", default: "Storage"),
                    value: storageFootprint
                )
                summaryTile(
                    title: AppLocalization.string("Installed", default: "Installed"),
                    value: localizedCount(installedCount)
                )
            }
        }
        .padding(22)
        .background(
            LinearGradient(
                colors: [
                    Color.teal.opacity(0.22),
                    Color.orange.opacity(0.18),
                    Color.white.opacity(0.04)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        )
    }

    private func summaryTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func localizedCount(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = .current
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

struct HuggingFaceGalleryModelRow: View {
    let model: HuggingFaceGalleryModel
    let onBrowseFiles: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(model.title)
                            .font(.subheadline.weight(.semibold))
                        if model.isGated {
                            badge(text: AppLocalization.string("Gated", default: "Gated"), tint: .orange)
                        }
                    }

                    Text(model.repositoryID)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    Text(model.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Button(
                    model.isGated
                        ? AppLocalization.string("Files", default: "Files")
                        : AppLocalization.string("Choose", default: "Choose"),
                    action: onBrowseFiles
                )
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 10) {
                statLabel(systemImage: "arrow.down.circle", value: formattedCount(model.downloads))
                statLabel(systemImage: "heart", value: formattedCount(model.likes))
                statLabel(systemImage: "shippingbox", value: formattedCount(model.supportedFiles.count))
                if let sizeRange = model.supportedDownloadSizeRange {
                    statLabel(systemImage: "internaldrive", value: sizeRangeLabel(for: sizeRange))
                }
                if let lastModified = model.lastModified {
                    statLabel(systemImage: "calendar", value: relativeDateFormatter.localizedString(for: lastModified, relativeTo: .now))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func badge(text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }

    private func statLabel(systemImage: String, value: String) -> some View {
        Label(value, systemImage: systemImage)
    }

    private func formattedCount(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = .current
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private var relativeDateFormatter: RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = .current
        return formatter
    }

    private func sizeRangeLabel(for range: ClosedRange<Int64>) -> String {
        let minimum = LocalRuntimeLibraryService.formattedByteCount(range.lowerBound)
        let maximum = LocalRuntimeLibraryService.formattedByteCount(range.upperBound)
        if range.lowerBound == range.upperBound {
            return AppLocalization.format("Size %@", default: "Size %@", minimum)
        }
        return AppLocalization.format("%@ ~ %@", default: "%@ ~ %@", minimum, maximum)
    }
}

struct HuggingFaceModelPickerSheet: View {
    let model: HuggingFaceGalleryModel
    let busyIdentifiers: Set<String>
    let onClose: () -> Void
    let onSaveToLibrary: (HuggingFaceGalleryFile) -> Void
    let onDownloadAndUse: (HuggingFaceGalleryFile) -> Void

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.title)
                        .font(.title3.weight(.bold))
                    Text(model.repositoryID)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(model.detailsText.isEmpty ? model.summary : model.detailsText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let sizeRange = model.supportedDownloadSizeRange {
                        Label(sizeRangeLabel(for: sizeRange), systemImage: "internaldrive")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if model.isGated {
                        Label(
                            AppLocalization.string(
                                "This repository is gated. Direct downloads may require Hugging Face authentication and may fail without it.",
                                default: "This repository is gated. Direct downloads may require Hugging Face authentication and may fail without it."
                            ),
                            systemImage: "lock.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }
                .padding(.vertical, 4)
            }

            if model.supportedFiles.isEmpty {
                Section {
                    ContentUnavailableView(
                        AppLocalization.string("No Supported GGUF Files", default: "No Supported GGUF Files"),
                        systemImage: "doc.slash",
                        description: Text(
                            AppLocalization.string(
                                "This repo does not expose a single-file GGUF weight Nexus can install into On-Device Models.",
                                default: "This repo does not expose a single-file GGUF weight Nexus can install into On-Device Models."
                            )
                        )
                    )
                }
            } else {
                Section(
                    AppLocalization.format("%d Available Files", default: "%d Available Files", model.supportedFiles.count)
                ) {
                    ForEach(model.supportedFiles, id: \.id) { file in
                        HuggingFaceGalleryFileRow(
                            file: file,
                            isBusy: busyIdentifiers.contains(file.runtimeModelIdentifier),
                            isDownloadDisabled: model.isGated,
                            onSaveToLibrary: { onSaveToLibrary(file) },
                            onDownloadAndUse: { onDownloadAndUse(file) }
                        )
                    }
                }
            }
        }
        .navigationTitle(AppLocalization.string("Choose a File", default: "Choose a File"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(AppLocalization.string("Close", default: "Close"), action: onClose)
            }
        }
    }

    private func sizeRangeLabel(for range: ClosedRange<Int64>) -> String {
        let minimum = LocalRuntimeLibraryService.formattedByteCount(range.lowerBound)
        let maximum = LocalRuntimeLibraryService.formattedByteCount(range.upperBound)
        if range.lowerBound == range.upperBound {
            return AppLocalization.format("Size %@", default: "Size %@", minimum)
        }
        return AppLocalization.format("%@ ~ %@", default: "%@ ~ %@", minimum, maximum)
    }
}

private struct HuggingFaceGalleryFileRow: View {
    let file: HuggingFaceGalleryFile
    let isBusy: Bool
    let isDownloadDisabled: Bool
    let onSaveToLibrary: () -> Void
    let onDownloadAndUse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(file.displayName)
                            .font(.subheadline.weight(.semibold))
                        if let quantizationLabel = file.quantizationLabel {
                            Text(quantizationLabel)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.15), in: Capsule())
                                .foregroundStyle(.blue)
                        }
                    }

                    Text(file.relativePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    Text(file.runtimeModelIdentifier)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let sizeBytes = file.sizeBytes {
                        Label(
                            AppLocalization.format("%@", default: "%@", LocalRuntimeLibraryService.formattedByteCount(sizeBytes)),
                            systemImage: "internaldrive"
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 12)

                if isBusy {
                    ProgressView()
                } else {
                    ViewThatFits {
                        HStack(spacing: 8) { actionButtons }
                        VStack(alignment: .trailing, spacing: 8) { actionButtons }
                    }
                }
            }

            if isDownloadDisabled {
                Label(
                    AppLocalization.string(
                        "Direct download is disabled for gated repos.",
                        default: "Direct download is disabled for gated repos."
                    ),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button(AppLocalization.string("Save", default: "Save"), action: onSaveToLibrary)
            .buttonStyle(.bordered)
        Button(AppLocalization.string("Download & Use", default: "Download & Use"), action: onDownloadAndUse)
            .buttonStyle(.borderedProminent)
            .disabled(isDownloadDisabled)
    }
}

struct OnDeviceModelRow: View {
    let model: LocalRuntimeModelAsset
    let isSelected: Bool
    let isBusy: Bool
    let onUse: () -> Void
    let onInstall: () -> Void
    let onDownload: () -> Void
    let onPause: () -> Void
    let onResume: () -> Void
    let onUninstall: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .top, spacing: 12) {
                    Text(model.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 8)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                            .accessibilityLabel(AppLocalization.string("Selected Model", default: "Selected Model"))
                    }
                }

                badge(text: model.installStateLabel, tint: model.installStateTint)

                Text(model.runtimeModelIdentifier)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let sourceLabel = model.sourceLabel, sourceLabel.isEmpty == false {
                    Text(sourceLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let detailsText = model.detailsText, detailsText.isEmpty == false {
                Text(detailsText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                if let sizeBytes = model.sizeBytes {
                    Label(LocalRuntimeLibraryService.formattedByteCount(sizeBytes), systemImage: "internaldrive")
                } else if let expectedSizeBytes = model.expectedSizeBytes {
                    Label(
                        AppLocalization.format("%@", default: "%@", LocalRuntimeLibraryService.formattedByteCount(expectedSizeBytes)),
                        systemImage: "internaldrive"
                    )
                }
                if let localFilePath = model.localFilePath, localFilePath.isEmpty == false {
                    Label(URL(fileURLWithPath: localFilePath).lastPathComponent, systemImage: "doc")
                }
                if let downloadError = model.downloadError, downloadError.isEmpty == false {
                    Label(downloadError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            actions

            if model.installState == .downloading || model.installState == .paused {
                VStack(alignment: .leading, spacing: 6) {
                    OnDeviceModelsDownloadProgressBar(progress: model.expectedSizeBytes == nil ? nil : model.downloadProgress)
                    HStack {
                        Text(downloadProgressLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(progressPercentLabel)
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private var actions: some View {
        if isBusy {
            ProgressView()
                .controlSize(.small)
        } else if model.installState == .downloading {
            adaptiveActionGroup {
                Button(AppLocalization.string("Pause", default: "Pause"), action: onPause)
                    .buttonStyle(.borderedProminent)
                Button(AppLocalization.string("Remove", default: "Remove"), role: .destructive, action: onRemove)
                    .buttonStyle(.bordered)
            }
        } else if model.installState == .paused {
            adaptiveActionGroup {
                Button(AppLocalization.string("Resume", default: "Resume"), action: onResume)
                    .buttonStyle(.borderedProminent)
                Button(AppLocalization.string("Remove", default: "Remove"), role: .destructive, action: onRemove)
                    .buttonStyle(.bordered)
            }
        } else if model.isInstalled {
            adaptiveActionGroup {
                Button(AppLocalization.string("Use", default: "Use"), action: onUse)
                    .buttonStyle(.borderedProminent)
                Button(AppLocalization.string("Uninstall", default: "Uninstall"), role: .destructive, action: onUninstall)
                    .buttonStyle(.bordered)
            }
        } else if (model.localFilePath ?? "").isEmpty == false {
            adaptiveActionGroup {
                Button(
                    model.installState == .failed
                        ? AppLocalization.string("Retry", default: "Retry")
                        : AppLocalization.string("Install", default: "Install"),
                    action: onInstall
                )
                .buttonStyle(.borderedProminent)
                Button(AppLocalization.string("Remove", default: "Remove"), role: .destructive, action: onRemove)
                    .buttonStyle(.bordered)
            }
        } else {
            adaptiveActionGroup {
                Button(AppLocalization.string("Download", default: "Download"), action: onDownload)
                    .buttonStyle(.borderedProminent)
                Button(AppLocalization.string("Remove", default: "Remove"), role: .destructive, action: onRemove)
                    .buttonStyle(.bordered)
            }
        }
    }

    private var downloadProgressLabel: String {
        if let expectedSizeBytes = model.expectedSizeBytes, expectedSizeBytes > 0 {
            return AppLocalization.format(
                "%@ of %@",
                default: "%@ of %@",
                LocalRuntimeLibraryService.formattedByteCount(model.downloadedBytes),
                LocalRuntimeLibraryService.formattedByteCount(expectedSizeBytes)
            )
        }
        if model.downloadedBytes > 0 {
            return LocalRuntimeLibraryService.formattedByteCount(model.downloadedBytes)
        }
        return AppLocalization.string("Preparing download…", default: "Preparing download…")
    }

    private var progressPercentLabel: String {
        AppLocalization.format("%d%%", default: "%d%%", Int((model.downloadProgress * 100).rounded()))
    }

    private func badge(text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }

    private func adaptiveActionGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ViewThatFits {
            HStack(spacing: 8) { content() }
                .buttonBorderShape(.capsule)

            VStack(alignment: .leading, spacing: 8) { content() }
                .buttonBorderShape(.capsule)
        }
    }
}

struct OnDeviceModelsDownloadProgressBar: View {
    let progress: Double?

    private var clampedProgress: Double {
        guard let progress else { return 0 }
        return min(max(progress, 0), 1)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width * clampedProgress, progress == nil ? 56 : 6)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.secondary.opacity(0.18))

                if progress == nil {
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.opacity(0.9))
                        .frame(width: min(width, geometry.size.width))
                } else {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.accentColor.opacity(0.72), Color.accentColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: min(width, geometry.size.width))
                }
            }
        }
        .frame(height: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.string("Download Progress", default: "Download Progress"))
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        guard let progress else {
            return AppLocalization.string("In progress", default: "In progress")
        }
        return AppLocalization.format("%d%%", default: "%d%%", Int((progress * 100).rounded()))
    }
}

extension LocalRuntimeModelAsset {
    var installStateLabel: String {
        switch installState {
        case .available:
            if (localFilePath ?? "").isEmpty == false {
                AppLocalization.string("Ready to Install", default: "Ready to Install")
            } else {
                AppLocalization.string("Ready to Download", default: "Ready to Download")
            }
        case .downloading:
            if (localFilePath ?? "").isEmpty == false {
                AppLocalization.string("Installing", default: "Installing")
            } else {
                AppLocalization.string("Downloading", default: "Downloading")
            }
        case .paused:
            AppLocalization.string("Paused", default: "Paused")
        case .installed:
            AppLocalization.string("Installed", default: "Installed")
        case .failed:
            AppLocalization.string("Needs Attention", default: "Needs Attention")
        }
    }

    var installStateTint: Color {
        switch installState {
        case .available:
            .blue
        case .downloading:
            .orange
        case .paused:
            .yellow
        case .installed:
            .green
        case .failed:
            .red
        }
    }
}
