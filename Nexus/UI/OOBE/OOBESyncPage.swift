import SwiftUI

struct OOBESyncPage: View {
    @Binding var handoffEnabled: Bool
    @Binding var nearbyDiscoveryEnabled: Bool
    @Binding var iCloudStorageEnabled: Bool
    let requiresRestartForCloudPreferenceChange: Bool

    var body: some View {
        OOBEPageContainer(
            icon: .system("arrow.trianglehead.2.clockwise.rotate.90.icloud"),
            title: AppLocalization.string("Continuity and Sync", default: "Continuity and Sync"),
            subtitle: AppLocalization.string("Choose whether Nexus can hand off activity, discover nearby devices, and sync through iCloud.", default: "Choose whether Nexus can hand off activity, discover nearby devices, and sync through iCloud.")
        ) {
            VStack(alignment: .leading, spacing: 16) {
                Toggle(AppLocalization.string("Handoff", default: "Handoff"), isOn: $handoffEnabled)
                Toggle(AppLocalization.string("Nearby Discovery", default: "Nearby Discovery"), isOn: $nearbyDiscoveryEnabled)
                Toggle(AppLocalization.string("iCloud Sync", default: "iCloud Sync"), isOn: $iCloudStorageEnabled)

                if requiresRestartForCloudPreferenceChange {
                    Text(AppLocalization.string("Changing iCloud sync availability may require restarting the app to fully match the current runtime configuration.", default: "Changing iCloud sync availability may require restarting the app to fully match the current runtime configuration."))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
