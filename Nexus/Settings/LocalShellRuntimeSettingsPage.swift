import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif
#if canImport(SwiftTerm)
import SwiftTerm
#endif

struct LocalShellRuntimeSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif
    @Query private var records: [ModelServiceSettings]
    @ObservedObject private var runtimeStore = LocalShellRuntimeStore.shared

    var body: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("Overview", default: "Overview")) {
                        Toggle(
                            AppLocalization.string("Enable Local Shell Runtime", default: "Enable Local Shell Runtime"),
                            isOn: enabledBinding(for: settings)
                        )

                        Text(
                            AppLocalization.string(
                                "Local Shell Runtime now opens a direct interactive shell session. The shell window accepts keyboard input directly, and the AI can read from and write to the same session.",
                                default: "Local Shell Runtime now opens a direct interactive shell session. The shell window accepts keyboard input directly, and the AI can read from and write to the same session."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        openConsoleButton
                    }

                    Section(AppLocalization.string("Storage", default: "Storage")) {
                        Picker(
                            AppLocalization.string("Store Sessions In", default: "Store Sessions In"),
                            selection: storageLocationBinding(for: settings)
                        ) {
                            ForEach(LocalShellRuntimeStorageLocation.allCases, id: \.rawValue) { location in
                                Text(location.displayName).tag(location)
                            }
                        }

                        if runtimeStore.iCloudIsAvailable == false {
                            Text(
                                AppLocalization.string(
                                    "iCloud storage is currently unavailable, so shell runtime data will stay local until iCloud becomes available again.",
                                    default: "iCloud storage is currently unavailable, so shell runtime data will stay local until iCloud becomes available again."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Button(AppLocalization.string("Transfer Local Data to iCloud", default: "Transfer Local Data to iCloud")) {
                            Task {
                                await transfer(from: .local, to: .iCloud, settings: settings)
                            }
                        }
                        .disabled(runtimeStore.iCloudIsAvailable == false)

                        Button(AppLocalization.string("Transfer iCloud Data to Local", default: "Transfer iCloud Data to Local")) {
                            Task {
                                await transfer(from: .iCloud, to: .local, settings: settings)
                            }
                        }
                        .disabled(runtimeStore.iCloudIsAvailable == false)
                    }

                    Section(AppLocalization.string("Defaults", default: "Defaults")) {
                        TextField(
                            AppLocalization.string("Working Directory", default: "Working Directory"),
                            text: defaultWorkingDirectoryBinding(for: settings)
                        )
#if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
#endif

                        LocalShellIntegerAdjustmentRow(
                            title: AppLocalization.string("Wait Timeout", default: "Wait Timeout"),
                            value: optionalIntBinding(settings, \.localShellRuntimeTimeoutSeconds, default: 4, minimum: 1),
                            range: 1...30,
                            step: 1,
                            suffix: "s"
                        )

                        LocalShellIntegerAdjustmentRow(
                            title: AppLocalization.string("Output Limit", default: "Output Limit"),
                            value: optionalIntBinding(settings, \.localShellRuntimeMaxOutputCharacters, default: 6000, minimum: 500),
                            range: 500...20000,
                            step: 500,
                            suffix: " chars"
                        )
                    }

                    Section(AppLocalization.string("Recent Sessions", default: "Recent Sessions")) {
                        if runtimeStore.sessions.isEmpty {
                            Text(
                                AppLocalization.string(
                                    "No shell sessions have been created yet.",
                                    default: "No shell sessions have been created yet."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } else {
                            ForEach(runtimeStore.sessions.prefix(6)) { session in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(session.title)
                                            Spacer()
                                            Text(session.updatedAt, format: .dateTime.month().day().hour().minute())
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Text(session.currentWorkingDirectory)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Text(
                                            AppLocalization.format(
                                                "%lld commands",
                                                default: "%lld commands",
                                                Int64(session.commands.count)
                                            )
                                        )
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    }
                                    Button(role: .destructive) {
                                        Task {
                                            do {
                                                try await runtimeStore.deleteSession(
                                                    sessionID: session.id,
                                                    using: configuration(from: settings)
                                                )
                                            } catch {
                                                runtimeStore.lastErrorMessage = error.localizedDescription
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                .task {
                    await runtimeStore.reload(using: configuration(from: settings))
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Local Shell Runtime Unavailable", default: "Local Shell Runtime Unavailable"),
                    systemImage: "terminal",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Local Shell Runtime", default: "Local Shell Runtime"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .alert(
            AppLocalization.string("Local Shell Runtime", default: "Local Shell Runtime"),
            isPresented: Binding(
                get: { runtimeStore.lastErrorMessage?.isEmpty == false },
                set: { newValue in
                    if newValue == false {
                        runtimeStore.lastErrorMessage = nil
                    }
                }
            )
        ) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {}
        } message: {
            Text(runtimeStore.lastErrorMessage ?? "")
        }
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    @ViewBuilder
    private var openConsoleButton: some View {
#if os(macOS)
        Button(AppLocalization.string("Open Shell Console", default: "Open Shell Console")) {
            openWindow(id: "local-shell-runtime-console")
        }
#else
        NavigationLink {
            LocalShellRuntimeConsolePage()
        } label: {
            Text(AppLocalization.string("Open Shell Console", default: "Open Shell Console"))
        }
#endif
    }

    private func enabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.localShellRuntimeToolEnabled ?? settings.execBashCommandToolEnabled ?? true },
            set: { newValue in
                settings.localShellRuntimeToolEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func storageLocationBinding(for settings: ModelServiceSettings) -> Binding<LocalShellRuntimeStorageLocation> {
        Binding(
            get: {
                LocalShellRuntimeStorageLocation(rawValue: settings.localShellRuntimeStorageLocationRawValue ?? "") ?? .local
            },
            set: { newValue in
                settings.localShellRuntimeStorageLocationRawValue = newValue.rawValue
                settings.updatedAt = .now
                try? modelContext.save()
                Task {
                    await runtimeStore.reload(using: configuration(from: settings))
                }
            }
        )
    }

    private func defaultWorkingDirectoryBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                let value = settings.localShellRuntimeDefaultWorkingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return value.isEmpty ? "/" : value
            },
            set: { newValue in
                settings.localShellRuntimeDefaultWorkingDirectory = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func optionalIntBinding(
        _ settings: ModelServiceSettings,
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
        default defaultValue: Int,
        minimum minimumValue: Int
    ) -> Binding<Int> {
        Binding(
            get: { max(settings[keyPath: keyPath] ?? defaultValue, minimumValue) },
            set: { newValue in
                settings[keyPath: keyPath] = max(newValue, minimumValue)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func configuration(from settings: ModelServiceSettings) -> LocalShellRuntimeExecutionConfiguration {
        LocalShellRuntimeExecutionConfiguration(
            storageLocation: LocalShellRuntimeStorageLocation(rawValue: settings.localShellRuntimeStorageLocationRawValue ?? "") ?? .local,
            defaultWorkingDirectory: settings.localShellRuntimeDefaultWorkingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? settings.localShellRuntimeDefaultWorkingDirectory!
                : "/",
            timeoutSeconds: max(settings.localShellRuntimeTimeoutSeconds ?? 4, 1),
            maxOutputCharacters: max(settings.localShellRuntimeMaxOutputCharacters ?? 6000, 500)
        )
    }

    private func transfer(
        from source: LocalShellRuntimeStorageLocation,
        to destination: LocalShellRuntimeStorageLocation,
        settings: ModelServiceSettings
    ) async {
        do {
            try await runtimeStore.transferArchive(from: source, to: destination, activateDestination: false)
            settings.localShellRuntimeStorageLocationRawValue = destination.rawValue
            settings.updatedAt = .now
            try? modelContext.save()
            await runtimeStore.reload(using: configuration(from: settings))
        } catch {
            runtimeStore.lastErrorMessage = error.localizedDescription
        }
    }
}

