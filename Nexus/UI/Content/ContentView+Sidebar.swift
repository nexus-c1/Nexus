import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension ContentView {
    var splitViewContent: some View {
        NavigationSplitView(preferredCompactColumn: $preferredCompactColumn) {
            sidebarContent
        } detail: {
            detailContent
        }
#if os(macOS)
        .searchable(
            text: $conversationSearchText,
            placement: .sidebar,
            prompt: AppLocalization.string("Search Conversations", default: "Search Conversations")
        )
#else
        .searchable(
            text: $conversationSearchText,
            prompt: AppLocalization.string("Search Conversations", default: "Search Conversations")
        )
#endif
    }

    var sidebarContent: some View {
        conversationListView
#if os(macOS)
            .navigationSplitViewColumnWidth(min: 240, ideal: 280)
#endif
            .navigationTitle(AppLocalization.string("Nexus", default: "Nexus"))
            .toolbar {
                sidebarToolbarContent
            }
    }

    var conversationListView: some View {
        Group {
            if filteredProjects.isEmpty && standaloneConversations.isEmpty && filteredRemoteConversationPresences.isEmpty {
                ContentUnavailableView(
                    conversationSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? AppLocalization.string("No conversations yet.", default: "No conversations yet.")
                        : AppLocalization.string("No conversations match your search.", default: "No conversations match your search."),
                    systemImage: "magnifyingglass",
                    description: Text(
                        conversationSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? AppLocalization.string("Create a project or a standalone conversation to start building a branch-backed transcript.", default: "Create a project or a standalone conversation to start building a branch-backed transcript.")
                            : AppLocalization.string("Try another title or clear the search field.", default: "Try another title or clear the search field.")
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredProjects) { project in
                        projectSection(project)
                    }

                    if standaloneConversations.isEmpty == false {
                        Section {
                            ForEach(standaloneConversations) { conversation in
                                conversationButtonRow(
                                    conversation: conversation,
                                    subtitle: AppLocalization.string("Standalone conversation", default: "Standalone conversation")
                                )
                            }
                        } header: {
                            Text(AppLocalization.string("Standalone", default: "Standalone"))
                        }
                    }

                    if filteredRemoteConversationPresences.isEmpty == false {
                        Section {
                            ForEach(filteredRemoteConversationPresences, id: \.conversationID) { presence in
#if os(iOS)
                                NavigationLink {
                                    remoteConversationDestination(for: presence)
                                } label: {
                                    conversationListRow(
                                        title: presence.title,
                                        subtitle: presence.isGenerating
                                            ? AppLocalization.format("%@ is generating", default: "%@ is generating", presence.peerDisplayName)
                                            : AppLocalization.format("Live on %@", default: "Live on %@", presence.peerDisplayName),
                                        updatedAt: presence.updatedAt,
                                        isSelected: false
                                    )
                                }
                                .buttonStyle(.plain)
#else
                                macOSClickableRow {
                                    conversationListRow(
                                        title: presence.title,
                                        subtitle: presence.isGenerating
                                            ? AppLocalization.format("%@ is generating", default: "%@ is generating", presence.peerDisplayName)
                                            : AppLocalization.format("Live on %@", default: "Live on %@", presence.peerDisplayName),
                                        updatedAt: presence.updatedAt,
                                        isSelected: selectedConversationID == presence.conversationID
                                    )
                                }
                                onActivate: {
                                    openRemoteConversationPresence(presence.conversationID)
                                }
#endif
                            }
                        } header: {
                            Text(AppLocalization.string("Nearby", default: "Nearby"))
                        }
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: expandedProjectIDs)
                .listStyle(.sidebar)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                if showsSidebarSyncProgress {
                    sidebarSyncProgressView
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if showsConversationSearchProgress {
                    conversationSearchProgressView
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
#if os(iOS)
        .navigationDestination(isPresented: activeProjectNavigationPresentedBinding) {
            if let project = activeProjectNavigationProject {
                projectDestination(for: project)
            }
        }
#endif
    }

    func projectSection(_ project: Project) -> some View {
        Section {
#if os(iOS)
            projectHeaderRow(project)

            if isProjectExpanded(project.id) {
                ForEach(projectConversations(project)) { conversation in
                    conversationButtonRow(
                        conversation: conversation,
                        subtitle: AppLocalization.string("Project conversation", default: "Project conversation")
                    )
                    .padding(.leading, 20)
                }
            }
#else
            DisclosureGroup(
                isExpanded: projectExpansionBinding(project.id)
            ) {
                ForEach(projectConversations(project)) { conversation in
                    conversationButtonRow(
                        conversation: conversation,
                        subtitle: AppLocalization.string("Project conversation", default: "Project conversation")
                    )
                    .padding(.leading, 20)
                }
            } label: {
                projectHeaderRow(project, showsDisclosureIndicator: false)
            }
            .disclosureGroupStyle(.automatic)
#endif
        }
    }

    private var showsSidebarSyncProgress: Bool {
        iCloudDriveSyncService.isSynchronizing || iCloudDriveSyncService.lastErrorMessage != nil
    }

    private var sidebarSyncProgressView: some View {
        SidebarSyncProgressView(
            progress: iCloudDriveSyncService.syncProgress,
            title: iCloudDriveSyncService.lastErrorMessage == nil
                ? AppLocalization.string("Syncing", default: "Syncing")
                : AppLocalization.string("Sync Needs Attention", default: "Sync Needs Attention"),
            detail: iCloudDriveSyncService.lastErrorMessage
        )
    }

    private var conversationSearchProgressView: some View {
        SidebarSearchIndexProgressView(
            progress: conversationSearchProgressValue,
            indexedCount: indexedConversationCount,
            totalCount: totalConversationCountToIndex
        )
    }

    func projectHeaderRow(_ project: Project, showsDisclosureIndicator: Bool = true) -> some View {
        HStack(spacing: 8) {
            #if !os(iOS)
            if showsDisclosureIndicator {
                Button {
                    toggleProjectExpansion(project.id)
                } label: {
                    Image(systemName: isProjectExpanded(project.id) ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isProjectExpanded(project.id)
                        ? AppLocalization.string("Collapse Project", default: "Collapse Project")
                        : AppLocalization.string("Expand Project", default: "Expand Project")
                )
            }
            #endif

#if os(iOS)
            Button {
                activeProjectNavigationID = project.id
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.title)
                        .font(.headline)
                        .foregroundStyle(projectTitleColor(for: project))
                    Text(project.storageDomain.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
#else
            Button {
                openProject(project.id)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.title)
                        .font(.headline)
                        .foregroundStyle(projectTitleColor(for: project))
                    Text(project.storageDomain.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
#endif

            #if os(iOS)
            Button {
                toggleProjectExpansion(project.id)
            } label: {
                Image(systemName: isProjectExpanded(project.id) ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                isProjectExpanded(project.id)
                    ? AppLocalization.string("Collapse Project", default: "Collapse Project")
                    : AppLocalization.string("Expand Project", default: "Expand Project")
            )
            #endif

            Button {
                createConversation(in: project)
            } label: {
                Image(systemName: "plus.bubble")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.string("New Project Conversation", default: "New Project Conversation"))
        }
        .textCase(nil)
    }

    func projectTitleColor(for project: Project) -> Color {
#if os(iOS)
        if draftConversationProjectID == project.id && isDraftConversationActive {
            return .accentColor
        }
        return .primary
#else
        return selectedProjectID == project.id && selectedConversationID == nil ? .accentColor : .primary
#endif
    }

    func projectExpansionBinding(_ projectID: UUID) -> Binding<Bool> {
        Binding(
            get: { isProjectExpanded(projectID) },
            set: { isExpanded in
                withAnimation(.easeInOut(duration: 0.22)) {
                    if isExpanded {
                        expandedProjectIDs.insert(projectID)
                    } else {
                        expandedProjectIDs.remove(projectID)
                    }
                }
            }
        )
    }

    func conversationButtonRow(
        conversation: Conversation,
        subtitle: String
    ) -> some View {
#if os(iOS)
        NavigationLink {
            conversationDestination(for: conversation)
        } label: {
            conversationListRow(
                title: conversation.title,
                subtitle: conversationSearchSubtitle(fallback: subtitle, for: conversation),
                updatedAt: conversation.updatedAt,
                isSelected: false,
                showsRunningIndicator: continuedProcessingTaskController.isStreaming(conversationID: conversation.id)
            )
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                beginDeleteConversation(conversation.id)
            } label: {
                Image(systemName: "trash.fill")
            }
            .tint(.red)

            Button {
                archiveConversation(conversation.id)
            } label: {
                Image(systemName: "archivebox.fill")
            }
            .tint(.yellow)
        }
#else
        macOSClickableRow {
            conversationListRow(
                title: conversation.title,
                subtitle: conversationSearchSubtitle(fallback: subtitle, for: conversation),
                updatedAt: conversation.updatedAt,
                isSelected: selectedConversationID == conversation.id,
                showsRunningIndicator: continuedProcessingTaskController.isStreaming(conversationID: conversation.id)
            )
        }
        onActivate: {
            openConversation(conversation.id)
        }
        .contextMenu {
            Button(AppLocalization.string("Rename", default: "Rename")) {
                beginRenameConversation(conversation.id)
            }
            Button(AppLocalization.string("Archive", default: "Archive")) {
                archiveConversation(conversation.id)
            }
            Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                beginDeleteConversation(conversation.id)
            }
        }
#endif
    }

    @ViewBuilder
    func conversationDestination(for conversation: Conversation) -> some View {
        ConversationDetailView(
            conversation: conversation,
            pendingInitialSubmission: pendingInitialConversationSubmission?.conversationID == conversation.id
                ? pendingInitialConversationSubmission
                : nil,
            onConsumePendingInitialSubmission: {
                consumePendingInitialConversationSubmission(for: conversation.id)
            },
            onRequestRename: {
                beginRenameConversation(conversation.id)
            },
            onRequestDeleteConversation: {
                beginDeleteConversation(conversation.id)
            }
        )
        .id(conversation.id)
        .onAppear {
            openConversation(conversation.id)
        }
    }

    @ViewBuilder
    func projectDestination(for project: Project) -> some View {
        ProjectDetailView(
            project: project,
            conversations: visibleConversations.filter { $0.projectID == project.id },
            onOpenConversation: { conversationID in
                openConversation(conversationID)
            }
        )
        .id(project.id)
        .onAppear {
            openProject(project.id)
        }
    }

    func projectNavigationBinding(for projectID: UUID) -> Binding<Bool> {
        Binding(
            get: { activeProjectNavigationID == projectID },
            set: { isActive in
                if isActive {
                    activeProjectNavigationID = projectID
                } else if activeProjectNavigationID == projectID {
                    activeProjectNavigationID = nil
                }
            }
        )
    }

    var activeProjectNavigationProject: Project? {
        guard let activeProjectNavigationID else {
            return nil
        }
        return visibleProjects.first { $0.id == activeProjectNavigationID }
    }

    var activeProjectNavigationPresentedBinding: Binding<Bool> {
        Binding(
            get: { activeProjectNavigationID != nil },
            set: { isPresented in
                if isPresented == false {
                    activeProjectNavigationID = nil
                }
            }
        )
    }

    @ViewBuilder
    func remoteConversationDestination(for presence: RemoteConversationPresence) -> some View {
        if let snapshot = nearbyLiveStateService.snapshots(for: presence.conversationID).first {
            RemoteConversationDetailView(
                snapshot: snapshot,
                isPromotingLocally: remotePromotionConversationID == presence.conversationID,
                onContinueLocally: promoteSelectedRemoteConversation,
                onStopGenerating: requestStopForSelectedRemoteConversation
            )
            .id(presence.conversationID)
            .onAppear {
                openRemoteConversationPresence(presence.conversationID)
            }
        } else {
            ContentUnavailableView(
                AppLocalization.string("Live Conversation Unavailable", default: "Live Conversation Unavailable"),
                systemImage: "bolt.horizontal.circle",
                description: Text(AppLocalization.string("The nearby device stopped broadcasting this conversation before it could open.", default: "The nearby device stopped broadcasting this conversation before it could open."))
            )
            .onAppear {
                openRemoteConversationPresence(presence.conversationID)
            }
        }
    }

    @ViewBuilder
    func conversationListRow(
        title: String,
        subtitle: String,
        updatedAt: Date,
        isSelected: Bool,
        showsRunningIndicator: Bool = false
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(updatedAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if showsRunningIndicator {
                SidebarRunningIndicator()
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
        )
    }

    @ViewBuilder
    func macOSClickableRow<Content: View>(
        @ViewBuilder _ content: () -> Content,
        onActivate: @escaping () -> Void
    ) -> some View {
#if os(macOS)
        content()
            .contentShape(Rectangle())
            .onTapGesture(perform: onActivate)
#else
        Button(action: onActivate) {
            content()
        }
        .buttonStyle(.plain)
#endif
    }

    @ToolbarContentBuilder
    var sidebarToolbarContent: some ToolbarContent {
        ToolbarItem {
            Button(action: createConversation) {
                Label(AppLocalization.string("New Conversation", default: "New Conversation"), systemImage: "plus.bubble")
            }
        }
        ToolbarItem {
            Button(action: beginCreateProject) {
                Label(AppLocalization.string("New Project", default: "New Project"), systemImage: "folder.badge.plus")
            }
        }
#if !os(macOS)
        ToolbarItem {
            Button {
                isShowingSettings = true
            } label: {
                Label(AppLocalization.string("Settings", default: "Settings"), systemImage: "gearshape")
            }
        }
        DefaultToolbarItem(kind: .search, placement: .bottomBar)
#endif
    }

    @ViewBuilder
    var detailContent: some View {
        if let conversation = selectedConversation {
            ConversationDetailView(
                conversation: conversation,
                pendingInitialSubmission: pendingInitialConversationSubmission,
                onConsumePendingInitialSubmission: {
                    consumePendingInitialConversationSubmission(for: conversation.id)
                },
                onRequestRename: {
                    beginRenameConversation(conversation.id)
                },
                onRequestDeleteConversation: {
                    beginDeleteConversation(conversation.id)
                }
            )
            .id(conversation.id)
        } else if isDraftConversationActive {
            ConversationDetailView(
                conversation: draftConversationPreview,
                draftProject: selectedProject,
                onCommitDraftConversation: { message, attachments in
                    commitDraftConversation(with: message, attachments: attachments)
                },
                onRequestRename: {},
                onRequestDeleteConversation: {}
            )
            .id(draftConversationID)
        } else if let selectedProject {
            ProjectDetailView(
                project: selectedProject,
                conversations: visibleConversations.filter { $0.projectID == selectedProject.id },
                onOpenConversation: { conversationID in
                    openConversation(conversationID)
                }
            )
            .id(selectedProject.id)
        } else if let remoteConversationSnapshot = selectedRemoteConversationSnapshot {
            RemoteConversationDetailView(
                snapshot: remoteConversationSnapshot,
                isPromotingLocally: remotePromotionConversationID == remoteConversationSnapshot.route.conversationID,
                onContinueLocally: promoteSelectedRemoteConversation,
                onStopGenerating: requestStopForSelectedRemoteConversation
            )
            .id(remoteConversationSnapshot.route.conversationID)
        } else if let pendingHandoffRoute = selectedPendingHandoffRoute {
            PendingHandoffDetailView(route: pendingHandoffRoute)
                .id(pendingHandoffRoute.conversationID)
        } else {
            ContentUnavailableView(
                AppLocalization.string("Select a Conversation", default: "Select a Conversation"),
                systemImage: "bubble.left.and.bubble.right",
                description: Text(AppLocalization.string("Create a conversation to start building a branch-backed transcript.", default: "Create a conversation to start building a branch-backed transcript."))
            )
        }
    }
}

private struct SidebarRunningIndicator: View {
    @State private var isLit = false

    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 10, height: 10)
            .opacity(isLit ? 1 : 0.28)
            .shadow(color: Color.accentColor.opacity(isLit ? 0.45 : 0), radius: 6)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                    isLit = true
                }
            }
            .accessibilityLabel(AppLocalization.string("In progress", default: "In progress"))
    }
}

private struct SidebarSyncProgressView: View {
    let progress: Double
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(statusTint)
                .lineLimit(1)

            ProgressView(value: clampedProgress)
                .progressViewStyle(.linear)
                .tint(statusTint)
                .frame(maxWidth: .infinity)

            Text(progressLabel)
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(syncCapsuleBackground)
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    private var statusTint: Color {
        .primary
    }

    private var progressLabel: String {
        if detail?.isEmpty == false {
            return AppLocalization.string("Issue", default: "Issue")
        }
        return "\(Int((clampedProgress * 100).rounded()))%"
    }

    @ViewBuilder
    private var syncCapsuleBackground: some View {
        GlassEffectContainer(spacing: 0) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: .capsule)
        }
    }
}

private struct SidebarSearchIndexProgressView: View {
    let progress: Double
    let indexedCount: Int
    let totalCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(AppLocalization.string("Searching Conversation Content", default: "Searching Conversation Content"))
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(
                    AppLocalization.format(
                        "%lld of %lld",
                        default: "%lld of %lld",
                        Int64(indexedCount),
                        Int64(totalCount)
                    )
                )
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            ProgressView(value: progress)
                .progressViewStyle(.linear)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(progressBackground)
    }

    @ViewBuilder
    private var progressBackground: some View {
        GlassEffectContainer(spacing: 0) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: .capsule)
        }
    }
}
