import SwiftUI

extension SettingsView {
#if os(macOS)
    @ViewBuilder
    var macOSGeneralTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLocalization.string("General", default: "General"))
                        .font(.title3.weight(.semibold))
                    Text(AppLocalization.string("Choose the language used to display the app.", default: "Choose the language used to display the app."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                macOSSettingsSection(AppLocalization.string("Language", default: "Language")) {
                    languagePicker
                }
            }
            .padding()
        }
    }
    @ViewBuilder
    var macOSContinuityTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLocalization.string("Continuity", default: "Continuity"))
                        .font(.title3.weight(.semibold))
                    Text(AppLocalization.string("Manage handoff, nearby discovery, and iCloud-backed chat replication.", default: "Manage handoff, nearby discovery, and iCloud-backed chat replication."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                macOSSettingsSection(AppLocalization.string("Cross-Device Features", default: "Cross-Device Features")) {
                    continuityToggles
                }

                macOSSettingsSection(AppLocalization.string("Status", default: "Status")) {
                    continuityStatusContent
                }

                macOSSettingsSection(AppLocalization.string("Nearby Devices", default: "Nearby Devices")) {
                    nearbyPeersContent
                }
            }
            .padding()
        }
    }

#endif

    #if !os(macOS)
    var iosGeneralPage: some View {
        Form {
            Section {
                languagePicker
            } header: {
                Text(AppLocalization.string("Language", default: "Language"))
            } footer: {
                Text(AppLocalization.string("Choose the language used to display the app.", default: "Choose the language used to display the app."))
            }
        }
        .navigationTitle(AppLocalization.string("General", default: "General"))
        .navigationBarTitleDisplayMode(.inline)
    }

    var iosContinuityPage: some View {
        Form {
            Section {
                continuityToggles
            } header: {
                Text(AppLocalization.string("Cross-Device Features", default: "Cross-Device Features"))
            } footer: {
                Text(AppLocalization.string("Manage handoff, nearby discovery, and iCloud-backed chat replication.", default: "Manage handoff, nearby discovery, and iCloud-backed chat replication."))
            }

            Section {
                continuityStatusContent
            } header: {
                Text(AppLocalization.string("Status", default: "Status"))
            }

            Section {
                nearbyPeersContent
            } header: {
                Text(AppLocalization.string("Nearby Devices", default: "Nearby Devices"))
            }
        }
        .navigationTitle(AppLocalization.string("Continuity", default: "Continuity"))
        .navigationBarTitleDisplayMode(.inline)
    }
    #endif
    @ViewBuilder
    var continuityToggles: some View {
        Toggle(
            AppLocalization.string("Handoff", default: "Handoff"),
            isOn: Binding(
                get: { continuitySettingsStore.handoffEnabled },
                set: { continuitySettingsStore.setHandoffEnabled($0) }
            )
        )

        Toggle(
            AppLocalization.string("Nearby Device Discovery", default: "Nearby Device Discovery"),
            isOn: Binding(
                get: { continuitySettingsStore.nearbyDiscoveryEnabled },
                set: { continuitySettingsStore.setNearbyDiscoveryEnabled($0) }
            )
        )

        Toggle(
            AppLocalization.string("iCloud Storage", default: "iCloud Storage"),
            isOn: Binding(
                get: { continuitySettingsStore.iCloudStorageEnabled },
                set: { continuitySettingsStore.setICloudStorageEnabled($0) }
            )
        )
    }

    @ViewBuilder
    var continuityStatusContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            continuityStatusRow(
                title: AppLocalization.string("iCloud Sync", default: "iCloud Sync"),
                value: continuitySummaryStatus
            )
            continuityStatusRow(
                title: AppLocalization.string("Nearby Discovery", default: "Nearby Discovery"),
                value: nearbyLiveStateService.isNearbyActive
                    ? AppLocalization.string("Running", default: "Running")
                    : AppLocalization.string("Stopped", default: "Stopped")
            )

            if let error = continuitySettingsStore.runtimeICloudStatus.launchErrorMessage
                ?? continuitySettingsStore.lastKeyValueSyncErrorMessage
                ?? iCloudDriveSyncService.lastErrorMessage
                ?? nearbyLiveStateService.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else {
                Text(AppLocalization.string("Nexus can sync through iCloud when available.", default: "Nexus can sync through iCloud when available."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button(AppLocalization.string("Sync Now", default: "Sync Now")) {
                iCloudDriveSyncService.synchronizeNow()
            }
            .disabled(continuitySettingsStore.iCloudStorageEnabled == false)
        }
    }

    private var continuitySummaryStatus: String {
        if continuitySettingsStore.iCloudStorageEnabled == false {
            return AppLocalization.string("Disabled", default: "Disabled")
        }
        if continuitySettingsStore.runtimeCloudKitEnabled {
            return AppLocalization.string("Enabled", default: "Enabled")
        }
        if iCloudDriveSyncService.isAvailable || continuitySettingsStore.isKeyValueSyncActive {
            return AppLocalization.string("Partially Available", default: "Partially Available")
        }
        return AppLocalization.string("Unavailable", default: "Unavailable")
    }

    @ViewBuilder
    var nearbyPeersContent: some View {
        if peerStatesExcludingCurrentDevice.isEmpty {
            Text(AppLocalization.string("No nearby or previously discovered devices yet.", default: "No nearby or previously discovered devices yet."))
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(peerStatesExcludingCurrentDevice, id: \.id) { peer in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(peer.platform)
                                .font(.subheadline.weight(.semibold))
                            Text(peer.deviceID)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(peer.lastSeenAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    func continuityStatusRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

}
