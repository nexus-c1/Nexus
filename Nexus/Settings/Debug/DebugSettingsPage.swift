import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

enum DebugFeatureFlags {
    static let localRuntimeMemoryChartKey = "debug.localRuntimeMemoryChartEnabled"
}

struct DebugSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var continuitySettingsStore: ContinuitySettingsStore
    @EnvironmentObject private var iCloudDriveSyncService: ICloudDriveSyncService
    @EnvironmentObject private var appSetupStateStore: AppSetupStateStore
    @Query private var records: [ModelServiceSettings]
    @AppStorage(HuggingFaceSourceConfiguration.storageKey) private var huggingFaceSourceRoot = HuggingFaceSourceConfiguration.defaultRootString
    @AppStorage(DebugFeatureFlags.localRuntimeMemoryChartKey) private var localRuntimeMemoryChartEnabled = false
    @AppStorage(AttachmentAutoReadSettings.ocrLanguagePriorityStorageKey) private var attachmentOCRLanguagePriorityRawValue = AttachmentAutoReadSettings.defaultOCRLanguagePriority.joined(separator: ", ")

    @State private var pendingAction: PendingAction?
    @State private var errorMessage: String?
    @State private var runtimeConfigurationCode: String?
    @State private var didCopyRuntimeConfigurationCode = false
    @State private var tempFileReport: LocalRuntimeTemporaryFileReport?
    @State private var tempFileStatusMessage: String?
    @State private var isInspectingTempFiles = false
    @State private var storageReport: DebugStorageInspectionReport?
    @State private var storageStatusMessage: String?
    @State private var isInspectingStorage = false

    private enum PendingAction: String, Identifiable {
        case restartSetup
        case clearAllData

        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            debugContent
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(maxWidth: 940, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollIndicators(.visible)
        .background {
            Rectangle()
                .fill(debugBackground)
                .ignoresSafeArea()
        }
        .navigationTitle(AppLocalization.string("Debug", default: "Debug"))
        #if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert(
            AppLocalization.string("Confirm Action", default: "Confirm Action"),
            isPresented: Binding(
                get: { pendingAction != nil },
                set: { isPresented in
                    if isPresented == false {
                        pendingAction = nil
                    }
                }
            ),
            presenting: pendingAction
        ) { action in
            Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel) {
                pendingAction = nil
            }
            Button(
                action == .clearAllData
                    ? AppLocalization.string("Clear", default: "Clear")
                    : AppLocalization.string("Restart", default: "Restart"),
                role: action == .clearAllData ? .destructive : nil
            ) {
                perform(action)
            }
        } message: { action in
            Text(message(for: action))
        }
        .alert(
            AppLocalization.string("Debug Action Failed", default: "Debug Action Failed"),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { isPresented in
                    if isPresented == false {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var debugContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            DebugSettingsHeroCard(
                title: AppLocalization.string("Debug", default: "Debug"),
                subtitle: AppLocalization.string("", default: "")
            )

            DebugSettingsCard(
                title: AppLocalization.string("iCloud Diagnostics", default: "iCloud Diagnostics"),
                symbolName: "icloud",
                footer: AppLocalization.string(
                    "Developer-only runtime details for the iCloud container, data store mode, key-value sync, and mirrored folders.",
                    default: "Developer-only runtime details for the iCloud container, data store mode, key-value sync, and mirrored folders."
                )
            ) {
                LazyVStack(alignment: .leading, spacing: 10) {
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("CloudKit Data Store", default: "CloudKit Data Store"),
                        value: cloudKitStatusLabel,
                        detail: cloudKitStatusDetail,
                        monospacedDetail: false
                    )
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("iCloud Container", default: "iCloud Container"),
                        value: continuitySettingsStore.runtimeICloudStatus.containerIdentifier ?? AppLocalization.string("Not configured", default: "Not configured"),
                        detail: nil,
                        monospacedDetail: true
                    )
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("DataStore Key-Value Sync", default: "DataStore Key-Value Sync"),
                        value: continuitySettingsStore.isKeyValueSyncActive ? AppLocalization.string("Enabled", default: "Enabled") : AppLocalization.string("Unavailable", default: "Unavailable"),
                        detail: continuitySettingsStore.lastKeyValueSyncErrorMessage,
                        monospacedDetail: false
                    )
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("iCloud Drive Sync", default: "iCloud Drive Sync"),
                        value: iCloudDriveSyncService.isAvailable ? AppLocalization.string("Enabled", default: "Enabled") : AppLocalization.string("Unavailable", default: "Unavailable"),
                        detail: iCloudDriveSyncService.lastErrorMessage,
                        monospacedDetail: false
                    )
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("Chat Folder", default: "Chat Folder"),
                        value: iCloudDriveSyncService.rootDirectoryURL?.appending(path: "Chats").lastPathComponent ?? AppLocalization.string("Not ready", default: "Not ready"),
                        detail: iCloudDriveSyncService.rootDirectoryURL?.appending(path: "Chats").path(percentEncoded: false),
                        monospacedDetail: true
                    )
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("Config Folder", default: "Config Folder"),
                        value: iCloudDriveSyncService.rootDirectoryURL?.appending(path: "Config").lastPathComponent ?? AppLocalization.string("Not ready", default: "Not ready"),
                        detail: iCloudDriveSyncService.rootDirectoryURL?.appending(path: "Config").path(percentEncoded: false),
                        monospacedDetail: true
                    )
                    DebugSettingsInfoRow(
                        title: AppLocalization.string("Visible Mirror Folder", default: "Visible Mirror Folder"),
                        value: visibleMirrorFolderURL?.lastPathComponent ?? AppLocalization.string("Not ready", default: "Not ready"),
                        detail: visibleMirrorFolderURL?.path(percentEncoded: false),
                        monospacedDetail: true
                    )
                }
            }

            DebugSettingsCard(
                title: AppLocalization.string("Developer Tools", default: "Developer Tools"),
                symbolName: "wrench.and.screwdriver.fill",
                footer: AppLocalization.string(
                    "These actions are intended for testing. Restart Setup keeps your data. Clear All Data removes conversations, packages, settings, and setup progress.",
                    default: "These actions are intended for testing. Restart Setup keeps your data. Clear All Data removes conversations, packages, settings, and setup progress."
                )
            ) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        debugActionButton(
                            AppLocalization.string("Restart Setup", default: "Restart Setup"),
                            systemImage: "arrow.counterclockwise"
                        ) {
                            pendingAction = .restartSetup
                        }

                        debugActionButton(
                            AppLocalization.string("Clear All Data", default: "Clear All Data"),
                            systemImage: "trash",
                            role: .destructive
                        ) {
                            pendingAction = .clearAllData
                        }
                    }

                    VStack(spacing: 12) {
                        debugActionButton(
                            AppLocalization.string("Restart Setup", default: "Restart Setup"),
                            systemImage: "arrow.counterclockwise"
                        ) {
                            pendingAction = .restartSetup
                        }

                        debugActionButton(
                            AppLocalization.string("Clear All Data", default: "Clear All Data"),
                            systemImage: "trash",
                            role: .destructive
                        ) {
                            pendingAction = .clearAllData
                        }
                    }
                }
            }

            DebugSettingsCard(
                title: AppLocalization.string("Runtime Configuration Pack", default: "Runtime Configuration Pack"),
                symbolName: "shippingbox.fill",
                footer: AppLocalization.string(
                    "Exports only the active model provider and its provider-specific runtime settings. Personal prompt and naming preferences are not included.",
                    default: "Exports only the active model provider and its provider-specific runtime settings. Personal prompt and naming preferences are not included."
                )
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    Button(AppLocalization.string("Pack Runtime Configuration", default: "Pack Runtime Configuration")) {
                        generateRuntimeConfigurationCode()
                    }
                    .buttonStyle(.borderedProminent)

                    if let runtimeConfigurationCode, runtimeConfigurationCode.isEmpty == false {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(AppLocalization.string("Encoded Runtime Configuration", default: "Encoded Runtime Configuration"))
                                    .font(.subheadline.weight(.semibold))

                                Spacer()

                                Button {
                                    copyRuntimeConfigurationCode(runtimeConfigurationCode)
                                } label: {
                                    Image(systemName: didCopyRuntimeConfigurationCode ? "checkmark.circle.fill" : "doc.on.doc")
                                        .foregroundStyle(didCopyRuntimeConfigurationCode ? Color.green : .secondary)
                                }
                                .buttonStyle(.plain)
                                .contentTransition(.symbolEffect(.replace))
                                .animation(.easeInOut(duration: 0.18), value: didCopyRuntimeConfigurationCode)
                            }

                            Text(runtimeConfigurationCode)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(.white.opacity(0.06), lineWidth: 1)
                                )
                        }
                    }
                }
            }

            DebugSettingsCard(
                title: AppLocalization.string("Hugging Face Source", default: "Hugging Face Source"),
                symbolName: "network",
                footer: AppLocalization.format(
                    "Default: %@. Changing this affects the On-Device Models gallery search and file downloads.",
                    default: "Default: %@. Changing this affects the On-Device Models gallery search and file downloads.",
                    HuggingFaceSourceConfiguration.defaultRootString
                )
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    TextField(
                        AppLocalization.string("Source Root URL", default: "Source Root URL"),
                        text: Binding(
                            get: { huggingFaceSourceRoot },
                            set: { huggingFaceSourceRoot = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            debugActionButton(
                                AppLocalization.string("Normalize Source URL", default: "Normalize Source URL"),
                                systemImage: "wand.and.stars"
                            ) {
                                huggingFaceSourceRoot = HuggingFaceSourceConfiguration.normalizedRootString(huggingFaceSourceRoot)
                            }

                            debugActionButton(
                                AppLocalization.string("Reset to Hugging Face", default: "Reset to Hugging Face"),
                                systemImage: "arrow.uturn.backward"
                            ) {
                                huggingFaceSourceRoot = HuggingFaceSourceConfiguration.defaultRootString
                            }
                        }

                        VStack(spacing: 12) {
                            debugActionButton(
                                AppLocalization.string("Normalize Source URL", default: "Normalize Source URL"),
                                systemImage: "wand.and.stars"
                            ) {
                                huggingFaceSourceRoot = HuggingFaceSourceConfiguration.normalizedRootString(huggingFaceSourceRoot)
                            }

                            debugActionButton(
                                AppLocalization.string("Reset to Hugging Face", default: "Reset to Hugging Face"),
                                systemImage: "arrow.uturn.backward"
                            ) {
                                huggingFaceSourceRoot = HuggingFaceSourceConfiguration.defaultRootString
                            }
                        }
                    }
                }
            }

            DebugSettingsCard(
                title: AppLocalization.string("Attachment OCR", default: "Attachment OCR"),
                symbolName: "text.viewfinder",
                footer: AppLocalization.string(
                    "Controls the Vision OCR language priority order used when image attachments are automatically read into the model context. Earlier entries are preferred first.",
                    default: "Controls the Vision OCR language priority order used when image attachments are automatically read into the model context. Earlier entries are preferred first."
                )
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    TextField(
                        AppLocalization.string("Language Priority", default: "Language Priority"),
                        text: Binding(
                            get: { attachmentOCRLanguagePriorityRawValue },
                            set: { attachmentOCRLanguagePriorityRawValue = $0 }
                        ),
                        prompt: Text("en-US, zh-Hans")
                    )
                    .textFieldStyle(.roundedBorder)
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            debugActionButton(
                                AppLocalization.string("Normalize Language List", default: "Normalize Language List"),
                                systemImage: "wand.and.stars"
                            ) {
                                attachmentOCRLanguagePriorityRawValue = AttachmentAutoReadSettings.normalizedOCRLanguagePriorityString(
                                    attachmentOCRLanguagePriorityRawValue
                                )
                            }

                            debugActionButton(
                                AppLocalization.string("Reset OCR Languages", default: "Reset OCR Languages"),
                                systemImage: "arrow.uturn.backward"
                            ) {
                                attachmentOCRLanguagePriorityRawValue = AttachmentAutoReadSettings.defaultOCRLanguagePriority.joined(separator: ", ")
                            }
                        }

                        VStack(spacing: 12) {
                            debugActionButton(
                                AppLocalization.string("Normalize Language List", default: "Normalize Language List"),
                                systemImage: "wand.and.stars"
                            ) {
                                attachmentOCRLanguagePriorityRawValue = AttachmentAutoReadSettings.normalizedOCRLanguagePriorityString(
                                    attachmentOCRLanguagePriorityRawValue
                                )
                            }

                            debugActionButton(
                                AppLocalization.string("Reset OCR Languages", default: "Reset OCR Languages"),
                                systemImage: "arrow.uturn.backward"
                            ) {
                                attachmentOCRLanguagePriorityRawValue = AttachmentAutoReadSettings.defaultOCRLanguagePriority.joined(separator: ", ")
                            }
                        }
                    }

                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(AttachmentAutoReadSettings.preferredOCRLanguages().enumerated()), id: \.offset) { entry in
                            DebugSettingsInfoRow(
                                title: AppLocalization.format(
                                    "Priority %lld",
                                    default: "Priority %lld",
                                    entry.offset + 1
                                ),
                                value: entry.element,
                                detail: nil,
                                monospacedDetail: true
                            )
                        }
                    }
                }
            }

            DebugSettingsCard(
                title: AppLocalization.string("Runtime Diagnostics", default: "Runtime Diagnostics"),
                symbolName: "waveform.path.ecg.rectangle",
                footer: AppLocalization.string(
                    "Adds a one-minute memory-usage chart to the thinking panel while On-Device Models generation is active.",
                    default: "Adds a one-minute memory-usage chart to the thinking panel while On-Device Models generation is active."
                )
            ) {
                Toggle(
                    AppLocalization.string(
                        "Show On-Device Models Memory Chart In Thinking Panel",
                        default: "Show On-Device Models Memory Chart In Thinking Panel"
                    ),
                    isOn: $localRuntimeMemoryChartEnabled
                )
                .toggleStyle(.switch)
            }

            DebugSettingsCard(
                title: AppLocalization.string("On-Device Models Temp Files", default: "On-Device Models Temp Files"),
                symbolName: "arrow.down.circle",
                footer: AppLocalization.string(
                    "Inspect and remove stale resume data, partial model files, and old CFNetwork temp downloads created by the on-device models downloader.",
                    default: "Inspect and remove stale resume data, partial model files, and old CFNetwork temp downloads created by the on-device models downloader."
                )
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            debugActionButton(
                                AppLocalization.string("Inspect Temp Downloads", default: "Inspect Temp Downloads"),
                                systemImage: "doc.text.magnifyingglass",
                                isDisabled: isInspectingTempFiles
                            ) {
                                inspectTempFiles()
                            }

                            debugActionButton(
                                AppLocalization.string("Clear Temp Downloads", default: "Clear Temp Downloads"),
                                systemImage: "trash",
                                role: .destructive,
                                isDisabled: isInspectingTempFiles
                            ) {
                                clearTempFiles()
                            }
                        }

                        VStack(spacing: 12) {
                            debugActionButton(
                                AppLocalization.string("Inspect Temp Downloads", default: "Inspect Temp Downloads"),
                                systemImage: "doc.text.magnifyingglass",
                                isDisabled: isInspectingTempFiles
                            ) {
                                inspectTempFiles()
                            }

                            debugActionButton(
                                AppLocalization.string("Clear Temp Downloads", default: "Clear Temp Downloads"),
                                systemImage: "trash",
                                role: .destructive,
                                isDisabled: isInspectingTempFiles
                            ) {
                                clearTempFiles()
                            }
                        }
                    }

                    if let tempFileStatusMessage {
                        debugStatusLabel(tempFileStatusMessage)
                    }

                    if let tempFileReport, tempFileReport.items.isEmpty == false {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(tempFileReport.items.prefix(5)) { item in
                                DebugSettingsInfoRow(
                                    title: URL(fileURLWithPath: item.path).lastPathComponent,
                                    value: ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file),
                                    detail: item.path,
                                    monospacedDetail: true
                                )
                            }
                        }
                    }
                }
            }

            DebugSettingsCard(
                title: AppLocalization.string("App Storage", default: "App Storage"),
                symbolName: "externaldrive.fill",
                footer: AppLocalization.string(
                    "Shows the main sandbox storage buckets and the largest files we can find under this app container.",
                    default: "Shows the main sandbox storage buckets and the largest files we can find under this app container."
                )
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    debugActionButton(
                        AppLocalization.string("Inspect App Storage", default: "Inspect App Storage"),
                        systemImage: "externaldrive.badge.questionmark",
                        isDisabled: isInspectingStorage
                    ) {
                        inspectStorageUsage()
                    }

                    if let storageStatusMessage {
                        debugStatusLabel(storageStatusMessage)
                    }

                    if let storageReport {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(storageReport.buckets) { bucket in
                                DebugSettingsInfoRow(
                                    title: bucket.name,
                                    value: ByteCountFormatter.string(fromByteCount: bucket.sizeBytes, countStyle: .file),
                                    detail: bucket.path,
                                    monospacedDetail: true
                                )
                            }
                        }

                        if storageReport.largestFiles.isEmpty == false {
                            Divider()
                                .overlay(.white.opacity(0.08))

                            Text(AppLocalization.string("Largest Files", default: "Largest Files"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVStack(alignment: .leading, spacing: 10) {
                                ForEach(storageReport.largestFiles) { file in
                                    DebugSettingsInfoRow(
                                        title: file.name,
                                        value: ByteCountFormatter.string(fromByteCount: file.sizeBytes, countStyle: .file),
                                        detail: file.path,
                                        monospacedDetail: true
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var debugBackground: some ShapeStyle {
#if os(macOS)
        LinearGradient(
            colors: [
                Color(NSColor.windowBackgroundColor),
                Color.accentColor.opacity(0.08),
                Color.black.opacity(0.12)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
#else
        LinearGradient(
            colors: [
                Color(.systemGroupedBackground),
                Color.accentColor.opacity(0.08)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
#endif
    }

    @ViewBuilder
    private func debugActionButton(
        _ title: String,
        systemImage: String,
        role: ButtonRole? = nil,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Group {
            if role == .destructive {
                Button(role: role, action: action) {
                    Label(title, systemImage: systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else {
                Button(role: role, action: action) {
                    Label(title, systemImage: systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .modifier(SettingsLiquidGlassActionButtonModifier())
        .disabled(isDisabled)
    }

    private func debugStatusLabel(_ message: String) -> some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var cloudKitStatusLabel: String {
        if continuitySettingsStore.iCloudStorageEnabled == false {
            return AppLocalization.string("Disabled", default: "Disabled")
        }
        if continuitySettingsStore.runtimeICloudStatus.isCapabilityConfigured == false {
            return AppLocalization.string("Not configured", default: "Not configured")
        }
        if continuitySettingsStore.runtimeCloudKitEnabled {
            return AppLocalization.string("Enabled", default: "Enabled")
        }
        switch continuitySettingsStore.runtimeICloudStatus.storageMode {
        case .cloudKit:
            return AppLocalization.string("Enabled", default: "Enabled")
        case .localPersistent:
            return AppLocalization.string("Local fallback", default: "Local fallback")
        case .inMemory:
            return AppLocalization.string("Temporary only", default: "Temporary only")
        }
    }

    private var cloudKitStatusDetail: String? {
        continuitySettingsStore.runtimeICloudStatus.launchErrorMessage
    }

    private var visibleMirrorFolderURL: URL? {
        try? FileManager.default.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )
    }

    private func message(for action: PendingAction) -> String {
        switch action {
        case .restartSetup:
            AppLocalization.string("Nexus will return to setup the next time the app shows its main interface.", default: "Nexus will return to setup the next time the app shows its main interface.")
        case .clearAllData:
            AppLocalization.string("This permanently removes chats, history, downloaded packages, settings, and setup progress.", default: "This permanently removes chats, history, downloaded packages, settings, and setup progress.")
        }
    }

    private func perform(_ action: PendingAction) {
        pendingAction = nil

        do {
            switch action {
            case .restartSetup:
                appSetupStateStore.restartSetup()
            case .clearAllData:
                try AppResetService.clearAllData(
                    modelContext: modelContext,
                    continuitySettingsStore: continuitySettingsStore,
                    setupStateStore: appSetupStateStore
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func inspectTempFiles() {
        isInspectingTempFiles = true
        Task {
            let report = await LocalRuntimeBackgroundDownloadService.shared.inspectTemporaryFiles()
            await MainActor.run {
                tempFileReport = report
                tempFileStatusMessage = AppLocalization.format(
                    "%d file(s) using %@.",
                    default: "%d file(s) using %@.",
                    report.itemCount,
                    ByteCountFormatter.string(fromByteCount: report.totalBytes, countStyle: .file)
                )
                isInspectingTempFiles = false
            }
        }
    }

    private func clearTempFiles() {
        isInspectingTempFiles = true
        Task {
            do {
                let report = try await LocalRuntimeBackgroundDownloadService.shared.removeTemporaryFiles()
                await MainActor.run {
                    tempFileReport = LocalRuntimeTemporaryFileReport(items: [])
                    tempFileStatusMessage = AppLocalization.format(
                        "Removed %d file(s) and recovered %@.",
                        default: "Removed %d file(s) and recovered %@.",
                        report.itemCount,
                        ByteCountFormatter.string(fromByteCount: report.totalBytes, countStyle: .file)
                    )
                    isInspectingTempFiles = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isInspectingTempFiles = false
                }
            }
        }
    }

    private func inspectStorageUsage() {
        isInspectingStorage = true
        Task {
            let report = DebugStorageInspector.makeReport()
            await MainActor.run {
                storageReport = report
                storageStatusMessage = AppLocalization.format(
                    "Tracked %@ across %d storage bucket(s).",
                    default: "Tracked %@ across %d storage bucket(s).",
                    ByteCountFormatter.string(fromByteCount: report.totalBytes, countStyle: .file),
                    report.buckets.count
                )
                isInspectingStorage = false
            }
        }
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func generateRuntimeConfigurationCode() {
        runtimeConfigurationCode = nil
        didCopyRuntimeConfigurationCode = false
        guard let settings else {
            errorMessage = AppLocalization.string("Nexus could not load the runtime configuration.", default: "Nexus could not load the runtime configuration.")
            return
        }

        do {
            runtimeConfigurationCode = try RuntimeConfigurationTransferCodec.encode(settings: settings, modelContext: modelContext)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copyRuntimeConfigurationCode(_ string: String) {
#if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
#elseif os(iOS)
        UIPasteboard.general.string = string
#endif
        withAnimation(.easeInOut(duration: 0.18)) {
            didCopyRuntimeConfigurationCode = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            withAnimation(.easeInOut(duration: 0.18)) {
                didCopyRuntimeConfigurationCode = false
            }
        }
    }
}
