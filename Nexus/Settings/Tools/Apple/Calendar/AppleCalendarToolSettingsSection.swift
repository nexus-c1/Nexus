import SwiftUI
import SwiftData
#if canImport(EventKit)
import EventKit
#endif

struct AppleCalendarToolSettingsSection: View {
    @Environment(\.modelContext) private var modelContext

    let settings: ModelServiceSettings

    @State private var groups: [AppleRemindersGroupSummary] = []
    @State private var authorizationStatusDescription: String = ""
    @State private var isLoadingGroups = false

    var body: some View {
        Picker(
            AppLocalization.string("Access Mode", default: "Access Mode"),
            selection: accessModeBinding
        ) {
            Text(AppLocalization.string("Read Only", default: "Read Only"))
                .tag(AppleCalendarToolAccessMode.readOnly)
            Text(AppLocalization.string("Read & Write", default: "Read & Write"))
                .tag(AppleCalendarToolAccessMode.readWrite)
        }

        Text(
            AppLocalization.string(
                "Read-only allows listing events. Read & Write also allows creating and updating calendar events.",
                default: "Read-only allows listing events. Read & Write also allows creating and updating calendar events."
            )
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        LabeledContent(
            AppLocalization.string("Permission", default: "Permission"),
            value: authorizationStatusDescription.isEmpty
                ? AppLocalization.string("Unknown", default: "Unknown")
                : authorizationStatusDescription
        )

        if isLoadingGroups {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(AppLocalization.string("Loading calendars…", default: "Loading calendars…"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if groups.isEmpty {
            Text(
                AppLocalization.string(
                    "No calendars are available here yet. If permission was just granted, refresh the list.",
                    default: "No calendars are available here yet. If permission was just granted, refresh the list."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        } else {
            Text(
                AppLocalization.string(
                    "Allowed Calendars. Leave every calendar off to allow all calendars.",
                    default: "Allowed Calendars. Leave every calendar off to allow all calendars."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            ForEach(groups) { group in
                Toggle(isOn: groupSelectionBinding(for: group.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.title)
                        if let sourceTitle = group.sourceTitle, sourceTitle.isEmpty == false {
                            Text(sourceTitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }

        Button(AppLocalization.string("Refresh Calendars", default: "Refresh Calendars")) {
            Task {
                await loadGroups(requestingAccess: false)
            }
        }
        .task {
            guard groups.isEmpty, isLoadingGroups == false else {
                return
            }
            await loadGroups(requestingAccess: false)
        }
    }

    private var accessModeBinding: Binding<AppleCalendarToolAccessMode> {
        Binding(
            get: {
                AppleCalendarToolAccessMode(rawValue: settings.appleCalendarAccessModeRawValue ?? "")
                    ?? .readOnly
            },
            set: { newValue in
                settings.appleCalendarAccessModeRawValue = newValue.rawValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private var selectedGroupIdentifiers: Set<String> {
        Set(
            (settings.appleCalendarAllowedGroupIdentifiersRawValue ?? "")
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
        )
    }

    private func groupSelectionBinding(for identifier: String) -> Binding<Bool> {
        Binding(
            get: { selectedGroupIdentifiers.contains(identifier) },
            set: { newValue in
                var updated = selectedGroupIdentifiers
                if newValue {
                    updated.insert(identifier)
                } else {
                    updated.remove(identifier)
                }
                settings.appleCalendarAllowedGroupIdentifiersRawValue = updated.isEmpty
                    ? nil
                    : updated.sorted().joined(separator: "\n")
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func loadGroups(requestingAccess: Bool) async {
        isLoadingGroups = true
#if canImport(EventKit)
        let service = AppleCalendarToolService.shared
        let status = service.authorizationStatus()
        groups = await service.fetchGroups(requestingAccess: requestingAccess)
        authorizationStatusDescription = localizedAuthorizationDescription(status)
#else
        groups = []
        authorizationStatusDescription = AppLocalization.string("Unavailable", default: "Unavailable")
#endif
        isLoadingGroups = false
    }

    private func localizedAuthorizationDescription(_ status: EKAuthorizationStatus) -> String {
        switch status {
        case .fullAccess:
            return AppLocalization.string("Full Access", default: "Full Access")
        case .writeOnly:
            return AppLocalization.string("Write Only", default: "Write Only")
        case .notDetermined:
            return AppLocalization.string("Not Determined", default: "Not Determined")
        case .restricted:
            return AppLocalization.string("Restricted", default: "Restricted")
        case .denied:
            return AppLocalization.string("Denied", default: "Denied")
        @unknown default:
            return AppLocalization.string("Unknown", default: "Unknown")
        }
    }
}
