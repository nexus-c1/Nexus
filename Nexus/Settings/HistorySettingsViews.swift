import SwiftUI
import SwiftData

struct HistorySettingsPage: View {
    let wrapsInNavigationStack: Bool

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \AuditHistoryEntry.startedAt, order: .reverse) private var entries: [AuditHistoryEntry]
    @State private var pendingDeletionScope: AuditHistoryDeletionScope?
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif

    var body: some View {
        Group {
#if os(macOS)
            pageContent
#else
            if wrapsInNavigationStack {
                NavigationStack {
                    pageContent
                }
            } else {
                pageContent
            }
#endif
        }
        .alert(item: $pendingDeletionScope) { scope in
            Alert(
                title: Text(scope.title),
                message: Text(scope.confirmationMessage),
                primaryButton: .destructive(Text(AppLocalization.string("Delete", default: "Delete"))) {
                    try? AuditHistoryStore(modelContext: modelContext).delete(scope: scope)
                },
                secondaryButton: .cancel()
            )
        }
    }

#if os(macOS)
    private func openHistoryDetailWindow(for entryID: UUID) {
        openWindow(id: "history-detail", value: entryID)
    }
#endif

    private var pageContent: some View {
        List {
            managementSection
            entriesSection
        }
        .navigationTitle(AppLocalization.string("History", default: "History"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var managementSection: some View {
        Section {
            LabeledContent(AppLocalization.string("Stored Entries", default: "Stored Entries"), value: "\(entries.count)")

            Button(AppLocalization.string("Delete All History", default: "Delete All History"), role: .destructive) {
                pendingDeletionScope = .all
            }

            Menu(AppLocalization.string("Delete By Time", default: "Delete By Time")) {
                Button(AppLocalization.string("Delete Older Than 1 Month", default: "Delete Older Than 1 Month"), role: .destructive) {
                    pendingDeletionScope = .olderThanOneMonth
                }
                Button(AppLocalization.string("Delete Older Than 1 Week", default: "Delete Older Than 1 Week"), role: .destructive) {
                    pendingDeletionScope = .olderThanOneWeek
                }
                Button(AppLocalization.string("Delete Older Than 1 Day", default: "Delete Older Than 1 Day"), role: .destructive) {
                    pendingDeletionScope = .olderThanOneDay
                }
                Divider()
                Button(AppLocalization.string("Delete Today", default: "Delete Today"), role: .destructive) {
                    pendingDeletionScope = .today
                }
                Button(AppLocalization.string("Delete This Month", default: "Delete This Month"), role: .destructive) {
                    pendingDeletionScope = .thisMonth
                }
                Button(AppLocalization.string("Delete This Year", default: "Delete This Year"), role: .destructive) {
                    pendingDeletionScope = .thisYear
                }
            }
        } header: {
            Text(AppLocalization.string("Management", default: "Management"))
        } footer: {
            Text(
                AppLocalization.string(
                    "History is stored independently from conversations. Deleting chats does not remove these audit records.",
                    default: "History is stored independently from conversations. Deleting chats does not remove these audit records."
                )
            )
        }
    }

    private var entriesSection: some View {
        Section(AppLocalization.string("Entries", default: "Entries")) {
            if entries.isEmpty {
                Text(AppLocalization.string("No audit history has been recorded yet.", default: "No audit history has been recorded yet."))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entries) { entry in
#if os(macOS)
                    Button {
                        openHistoryDetailWindow(for: entry.id)
                    } label: {
                        AuditHistoryRow(entry: entry)
                    }
                    .buttonStyle(.plain)
#else
                    NavigationLink {
                        AuditHistoryDetailView(entry: entry)
                    } label: {
                        AuditHistoryRow(entry: entry)
                    }
#endif
                }
            }
        }
    }
}

private struct AuditHistoryRow: View {
    let entry: AuditHistoryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.title)
                    .font(.headline)
                Spacer()
                Text(entry.status.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusColor)
            }

            Text(entry.providerOrToolName + (entry.modelIdentifier.map { " · \($0)" } ?? ""))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text(entry.requestPayload.replacingOccurrences(of: "\n", with: " "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Text(entry.startedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        switch entry.status {
        case .running:
            .secondary
        case .completed:
            .green
        case .failed:
            .red
        case .cancelled:
            .orange
        }
    }
}

private struct AuditHistoryDetailView: View {
    let entry: AuditHistoryEntry

    var body: some View {
        List {
            Section(AppLocalization.string("Overview", default: "Overview")) {
                LabeledContent(AppLocalization.string("Type", default: "Type"), value: entry.kind.displayName)
                LabeledContent(AppLocalization.string("Title", default: "Title"), value: entry.title)
                LabeledContent(AppLocalization.string("Provider / Tool", default: "Provider / Tool"), value: entry.providerOrToolName)
                if let modelIdentifier = entry.modelIdentifier, modelIdentifier.isEmpty == false {
                    LabeledContent(AppLocalization.string("Model", default: "Model"), value: modelIdentifier)
                }
                LabeledContent(AppLocalization.string("Status", default: "Status"), value: entry.status.displayName)
                LabeledContent(AppLocalization.string("Started", default: "Started"), value: entry.startedAt.formatted(date: .complete, time: .standard))
                if let completedAt = entry.completedAt {
                    LabeledContent(AppLocalization.string("Completed", default: "Completed"), value: completedAt.formatted(date: .complete, time: .standard))
                }
            }

            Section(AppLocalization.string("Request", default: "Request")) {
                AuditHistoryPayloadBlock(text: entry.requestPayload)
            }

            if let responsePayload = entry.responsePayload, responsePayload.isEmpty == false {
                Section(AppLocalization.string("Response", default: "Response")) {
                    AuditHistoryPayloadBlock(text: responsePayload)
                }
            }

            if let errorText = entry.errorText, errorText.isEmpty == false {
                Section(AppLocalization.string("Error", default: "Error")) {
                    AuditHistoryPayloadBlock(text: errorText)
                }
            }
        }
        .navigationTitle(AppLocalization.string("History Detail", default: "History Detail"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

struct AuditHistoryDetailWindowView: View {
    let entryID: UUID

    @Query private var entries: [AuditHistoryEntry]

    init(entryID: UUID) {
        self.entryID = entryID
        _entries = Query(
            filter: #Predicate<AuditHistoryEntry> { entry in
                entry.id == entryID
            }
        )
    }

    var body: some View {
        Group {
            if let entry = entries.first {
                AuditHistoryDetailView(entry: entry)
            } else {
                ContentUnavailableView(
                    AppLocalization.string("History Entry Unavailable", default: "History Entry Unavailable"),
                    systemImage: "clock.badge.questionmark",
                    description: Text(AppLocalization.string("This audit record may have been deleted.", default: "This audit record may have been deleted."))
                )
            }
        }
    }
}

private struct AuditHistoryPayloadBlock: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(.footnote, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
