import SwiftUI
import SwiftData

struct ArchiveSettingsPage: View {
    let wrapsInNavigationStack: Bool

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @State private var isEditing = false
    @State private var selectedConversationIDs = Set<UUID>()
    @State private var archiveErrorMessage: String?

    var body: some View {
        Group {
            if wrapsInNavigationStack {
                NavigationStack {
                    archiveContent
                }
            } else {
                archiveContent
            }
        }
    }

    private var archiveContent: some View {
        VStack(spacing: 0) {
            Group {
                if archivedConversations.isEmpty {
                    VStack {
                        Spacer()
                        ContentUnavailableView(
                            AppLocalization.string("No Archived Chats", default: "No Archived Chats"),
                            systemImage: "archivebox",
                            description: Text(AppLocalization.string("Archived chats will appear here.", default: "Archived chats will appear here."))
                        )
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                        archiveActionBar

                        if isEditing {
                            List(selection: $selectedConversationIDs) {
                                archivedConversationRows
                            }
#if !os(macOS)
                            .environment(\.editMode, .constant(.active))
#endif
                        } else {
                            List {
                                archivedConversationRows
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(AppLocalization.string("Archive", default: "Archive"))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
#if os(macOS)
        .frame(minWidth: 640, idealWidth: 720, minHeight: 420, idealHeight: 520)
#endif
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .alert(AppLocalization.string("Archive Error", default: "Archive Error"), isPresented: Binding(
            get: { archiveErrorMessage != nil },
            set: { isPresented in
                if isPresented == false {
                    archiveErrorMessage = nil
                }
            }
        )) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {
                archiveErrorMessage = nil
            }
        } message: {
            Text(archiveErrorMessage ?? AppLocalization.string("An unknown archive error occurred.", default: "An unknown archive error occurred."))
        }
    }

    private var archiveActionBar: some View {
        Group {
#if os(iOS)
            GlassEffectContainer(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        archiveActionButton(title: isEditing ? AppLocalization.string("Done", default: "Done") : AppLocalization.string("Edit", default: "Edit")) {
                            toggleEditing()
                        }

                        if isEditing {
                            archiveActionButton(title: selectionToggleTitle) {
                                toggleSelectAll()
                            }

                            archiveActionButton(
                                title: AppLocalization.string("Unarchive", default: "Unarchive"),
                                disabled: selectedConversationIDs.isEmpty
                            ) {
                                unarchiveSelectedConversations()
                            }

                            archiveActionButton(
                                title: AppLocalization.string("Delete", default: "Delete"),
                                role: .destructive,
                                disabled: selectedConversationIDs.isEmpty
                            ) {
                                deleteSelectedConversations()
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 10)
#else
            archiveActionBarContent
#endif
        }
    }

    private var archiveActionBarContent: some View {
        HStack(spacing: 12) {
            Button(isEditing ? AppLocalization.string("Done", default: "Done") : AppLocalization.string("Edit", default: "Edit")) {
                toggleEditing()
            }

            if isEditing {
                Button(selectionToggleTitle) {
                    toggleSelectAll()
                }

                Button(AppLocalization.string("Unarchive", default: "Unarchive")) {
                    unarchiveSelectedConversations()
                }
                .disabled(selectedConversationIDs.isEmpty)

                Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                    deleteSelectedConversations()
                }
                .disabled(selectedConversationIDs.isEmpty)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.background)
    }

    private var archivedConversations: [Conversation] {
        conversations
            .filter(\.archived)
            .sorted {
                if $0.pinned != $1.pinned {
                    return $0.pinned && !$1.pinned
                }
                return $0.updatedAt > $1.updatedAt
            }
    }

    private var selectionToggleTitle: String {
        selectedConversationIDs.isEmpty
            ? AppLocalization.string("Select All", default: "Select All")
            : AppLocalization.string("Unselect All", default: "Unselect All")
    }

    @ViewBuilder
    private var archivedConversationRows: some View {
        ForEach(archivedConversations) { conversation in
            VStack(alignment: .leading, spacing: 4) {
                Text(conversation.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(conversation.updatedAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .tag(conversation.id)
            .contextMenu {
                Button(AppLocalization.string("Unarchive", default: "Unarchive")) {
                    unarchiveConversation(conversation)
                }
                Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                    deleteConversation(conversation)
                }
            }
#if !os(macOS)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if isEditing == false {
                    Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                        deleteConversation(conversation)
                    }
                    Button {
                        unarchiveConversation(conversation)
                    } label: {
                        Label(AppLocalization.string("Unarchive", default: "Unarchive"), systemImage: "tray.and.arrow.up.fill")
                    }
                    .tint(.indigo)
                }
            }
#endif
        }
        .onDelete(perform: deleteArchivedConversations)
    }

    private func unarchiveConversation(_ conversation: Conversation) {
        conversation.archived = false
        conversation.updatedAt = .now
        selectedConversationIDs.remove(conversation.id)
        saveChanges()
    }

    private func unarchiveSelectedConversations() {
        for conversation in archivedConversations where selectedConversationIDs.contains(conversation.id) {
            conversation.archived = false
            conversation.updatedAt = .now
        }
        selectedConversationIDs.removeAll()
        saveChanges()
    }

    private func deleteConversation(_ conversation: Conversation) {
        let service = ConversationDeletionService(modelContext: modelContext)
        do {
            try service.deleteConversation(conversationID: conversation.id)
            selectedConversationIDs.remove(conversation.id)
        } catch {
            archiveErrorMessage = error.localizedDescription
        }
    }

    private func deleteSelectedConversations() {
        let targets = archivedConversations.filter { selectedConversationIDs.contains($0.id) }
        let service = ConversationDeletionService(modelContext: modelContext)

        for conversation in targets {
            do {
                try service.deleteConversation(conversationID: conversation.id)
            } catch {
                archiveErrorMessage = error.localizedDescription
            }
        }

        selectedConversationIDs.removeAll()
    }

    private func deleteArchivedConversations(at offsets: IndexSet) {
        let targets = offsets.compactMap { index in
            archivedConversations.indices.contains(index) ? archivedConversations[index] : nil
        }

        for conversation in targets {
            deleteConversation(conversation)
        }
    }

    private func toggleSelectAll() {
        if selectedConversationIDs.isEmpty {
            selectedConversationIDs = Set(archivedConversations.map(\.id))
        } else {
            selectedConversationIDs.removeAll()
        }
    }

    @ViewBuilder
    private func archiveActionButton(
        title: String,
        role: ButtonRole? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 36)
        }
        .buttonStyle(.plain)
        .foregroundStyle(role == .destructive ? Color.red : Color.primary)
        .disabled(disabled)
        .glassEffect(
            .regular
                .tint((role == .destructive ? Color.red : Color.primary).opacity(disabled ? 0.08 : 0.12))
                .interactive(),
            in: .rect(cornerRadius: 18)
        )
        .opacity(disabled ? 0.55 : 1)
    }

    private func toggleEditing() {
        if isEditing {
            selectedConversationIDs.removeAll()
            isEditing = false
        } else {
            isEditing = true
        }
    }

    private func saveChanges() {
        do {
            try modelContext.save()
        } catch {
            archiveErrorMessage = error.localizedDescription
        }
    }
}

#Preview {
    let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
    let continuitySettingsStore = ContinuitySettingsStore(
        modelContainer: container,
        runtimeICloudStatus: ICloudRuntimeStatus(
            containerIdentifier: nil,
            isCapabilityConfigured: false,
            userRequestedSyncAtLaunch: false,
            isCloudKitRuntimeEnabled: false,
            storageMode: .inMemory,
            launchErrorMessage: nil
        )
    )

    SettingsView()
        .environmentObject(continuitySettingsStore)
        .environmentObject(
            NearbyLiveStateService(
                modelContainer: container,
                continuitySettingsStore: continuitySettingsStore
            )
        )
        .environmentObject(
            ICloudDriveSyncService(
                modelContainer: container,
                continuitySettingsStore: continuitySettingsStore
            )
        )
        .modelContainer(container)
}
