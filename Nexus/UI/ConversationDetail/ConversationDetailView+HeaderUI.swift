import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension ConversationDetailView {
    var header: some View {
        headerContent
        .padding(.horizontal, isCompactDetailLayout ? 16 : 20)
        .padding(.vertical, headerVerticalPadding)
    }

    @ViewBuilder
    var headerContent: some View {
#if os(macOS)
        if isCompactDetailLayout {
            VStack(alignment: .leading, spacing: headerVerticalSpacing) {
                if let projectDetail = effectiveProjectDetail {
                    projectBadge(projectDetail)
                }
                compactHeaderContent
            }
        } else {
            regularHeaderContent
        }
#else
        VStack(alignment: .leading, spacing: headerVerticalSpacing) {
            if let projectDetail = effectiveProjectDetail {
                projectBadge(projectDetail)
            }
            if isCompactDetailLayout {
                compactHeaderContent
            } else {
                regularHeaderContent
            }
        }
#endif
    }

    var headerVerticalPadding: CGFloat {
#if os(macOS)
        isCompactDetailLayout ? 12 : 10
#else
        isCompactDetailLayout ? 12 : 16
#endif
    }

    var liveStateBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.green)
                Text(liveStateBannerTitle)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(liveSnapshots) { snapshot in
                        Button {
                            followPeer(snapshot)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(snapshot.displayName)
                                    .font(.caption.weight(.semibold))
                                Text(
                                    snapshot.route.branchID == selectedBranch?.id
                                        ? AppLocalization.string("Same conversation", default: "Same conversation")
                                        : AppLocalization.string("Jump to peer state", default: "Jump to peer state")
                                )
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.secondary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, isCompactDetailLayout ? 16 : 20)
        .padding(.vertical, 12)
        .background(Color.green.opacity(0.05))
    }

    var liveStateBannerTitle: String {
        if liveSnapshots.count == 1, let snapshot = liveSnapshots.first {
            return AppLocalization.format(
                "Live nearby on %@",
                default: "Live nearby on %@",
                snapshot.displayName
            )
        }

        return AppLocalization.format(
            "Live nearby on %lld devices",
            default: "Live nearby on %lld devices",
            Int64(liveSnapshots.count)
        )
    }

    var compactHeaderContent: some View {
        HStack(alignment: .center, spacing: 12) {
            compactHeaderBadge
#if os(macOS)
            Spacer(minLength: 8)
            headerActionButtons
#endif
        }
    }

    var regularHeaderContent: some View {
        HStack(alignment: .center, spacing: 14) {
            regularHeaderLeadingContent
#if os(macOS)
            Spacer(minLength: 12)
            headerActionButtons
#endif
        }
    }

    @ViewBuilder
    var regularHeaderLeadingContent: some View {
#if os(macOS)
        HStack(alignment: .center, spacing: 12) {
            if let projectDetail = effectiveProjectDetail {
                projectBadge(projectDetail)
            }
            compactHeaderBadge
        }
#else
        compactHeaderBadge
#endif
    }

    var compactHeaderBadge: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(isDraftConversation ? AppLocalization.string("Draft Conversation", default: "Draft Conversation") : (selectedBranch?.displayName ?? AppLocalization.noBranchSelected))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(compactHeaderSubtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    var compactHeaderSubtitle: String {
        if isDraftConversation {
            return AppLocalization.string("Saved on first send", default: "Saved on first send")
        }
        if continuationFullText != nil {
            return AppLocalization.string("Information available", default: "Information available")
        }
        return selectedBranch?.type.displayName ?? AppLocalization.string("Conversation", default: "Conversation")
    }

    func projectBadge(_ project: Project) -> some View {
        let descriptor = ProjectWorkspaceService().descriptor(for: project)

        return VStack(alignment: .leading, spacing: 4) {
            Text(project.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(projectBadgeSubtitle(project: project, descriptor: descriptor))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    func projectBadgeSubtitle(project: Project, descriptor: ProjectWorkspaceDescriptor) -> String {
        AppLocalization.format(
            "%@ • %@",
            default: "%@ • %@",
            project.storageDomain.displayName,
            descriptor.projectDirectoryURL.lastPathComponent
        )
    }

    var conversationProjectDetail: Project? {
        guard let projectID = conversation.projectID else {
            return nil
        }

        return allProjects.first { $0.id == projectID }
    }

#if os(macOS)
    var conversationToolbarSubtitleText: String {
        let branchText = isDraftConversation
            ? AppLocalization.string("Draft Conversation", default: "Draft Conversation")
            : (selectedBranch?.displayName ?? AppLocalization.noBranchSelected)
        return AppLocalization.format(
            "%@ • %@",
            default: "%@ • %@",
            branchText,
            compactHeaderSubtitle
        )
    }

#endif

    var headerActionButtons: some View {
        HStack(spacing: isCompactDetailLayout ? 10 : 12) {
            if isDraftConversation == false {
                actionButton(
                    systemImage: "arrow.triangle.branch",
                    tint: .cyan,
                    helpText: AppLocalization.string("Fork Branch", default: "Fork Branch"),
                    action: forkBranch
                )
                .disabled(selectedBranch == nil)

                actionButton(
                    systemImage: "point.3.connected.trianglepath.dotted",
                    tint: .indigo,
                    helpText: AppLocalization.string("View Map", default: "View Map"),
                    action: openGraph
                )
                .disabled(branches.isEmpty)
            }

            if continuationInformationText != nil {
                Button {
                    isShowingContinuationInfo = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.plain)
                .help(AppLocalization.string("Show information", default: "Show information"))
                .modifier(CircularGlassButtonModifier(tint: .secondary))
#if os(macOS)
                .popover(isPresented: $isShowingContinuationInfo, arrowEdge: .top) {
                    continuationInfoPopover
                }
#endif
            }

            if showsInlineTransferMenu {
                transferMenu
            }
        }
    }

#if os(iOS)
    var conversationActionsPopover: some View {
        NavigationStack(path: $conversationActionsPath) {
            List {
                if isDraftConversation == false {
                    Section {
                        conversationActionButtonRow(
                            title: AppLocalization.string("Fork Branch", default: "Fork Branch"),
                            systemImage: "arrow.triangle.branch",
                            isEnabled: selectedBranch != nil,
                            dismissesSheet: false
                        ) {
                            forkBranch()
                        }

                        conversationActionNavigationRow(
                            title: AppLocalization.string("View Map", default: "View Map"),
                            systemImage: "point.3.connected.trianglepath.dotted",
                            isEnabled: branches.isEmpty == false,
                            destination: .map
                        )

                        conversationActionButtonRow(
                            title: AppLocalization.string("Share Conversation", default: "Share Conversation"),
                            systemImage: "square.and.arrow.up",
                            isEnabled: transcript.isEmpty == false && isPreparingSharedExport == false
                        ) {
                            shareWholeConversation()
                        }

                        conversationActionButtonRow(
                            title: AppLocalization.string("Rename Conversation", default: "Rename Conversation"),
                            systemImage: "pencil"
                        ) {
                            onRequestRename()
                        }
                    }
                }

                Section {
                    conversationActionButtonRow(
                        title: AppLocalization.string("Export Chat…", default: "Export Chat…"),
                        systemImage: "square.and.arrow.up.on.square"
                    ) {
                        chatTransferController.requestExportCurrentConversation()
                    }

                    conversationActionButtonRow(
                        title: AppLocalization.string("Import Chat…", default: "Import Chat…"),
                        systemImage: "square.and.arrow.down.on.square"
                    ) {
                        chatTransferController.requestImportChat()
                    }
                }

                if isDraftConversation == false {
                    Section {
                        conversationActionButtonRow(
                            title: AppLocalization.string("Delete Conversation", default: "Delete Conversation"),
                            systemImage: "trash",
                            role: .destructive
                        ) {
                            onRequestDeleteConversation()
                        }
                    }
                }
            }
            .navigationTitle(conversation.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ConversationActionDestination.self) { destination in
                switch destination {
                case .map:
                    conversationMapPage
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingConversationActions = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
    }

    @ViewBuilder
    func conversationActionButtonRow(
        title: String,
        systemImage: String,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        dismissesSheet: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role) {
            if dismissesSheet {
                isShowingConversationActions = false
            }
            action()
        } label: {
            conversationActionLabel(
                title: title,
                systemImage: systemImage,
                trailingSystemImage: nil
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
    }

    @ViewBuilder
    func conversationActionNavigationRow(
        title: String,
        systemImage: String,
        isEnabled: Bool = true,
        destination: ConversationActionDestination
    ) -> some View {
        if isEnabled {
            NavigationLink(value: destination) {
                conversationActionLabel(
                    title: title,
                    systemImage: systemImage,
                    trailingSystemImage: nil
                )
            }
            .buttonStyle(.plain)
        } else {
            conversationActionLabel(
                title: title,
                systemImage: systemImage,
                trailingSystemImage: nil
            )
            .opacity(0.45)
        }
    }

    func conversationActionLabel(
        title: String,
        systemImage: String,
        trailingSystemImage: String?
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: 18, height: 18)
                .foregroundStyle(trailingSystemImage == nil ? Color.primary : Color.secondary)
            Text(title)
                .foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            if let trailingSystemImage {
                Image(systemName: trailingSystemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }

    var conversationMapPage: some View {
        graphView
            .navigationTitle(AppLocalization.string("Conversation Map", default: "Conversation Map"))
            .navigationBarTitleDisplayMode(.inline)
    }
#endif

    var continuationInfoPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AppLocalization.string("Information", default: "Information"))
                .font(.headline)

            if let continuationInformationText {
                ScrollView {
                    RenderedMarkdownText(
                        sourceText: continuationInformationText,
                        alignment: .leading
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text(AppLocalization.string("No information available.", default: "No information available."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(minWidth: 360, idealWidth: 480, maxWidth: 560, minHeight: 220, maxHeight: 420, alignment: .topLeading)
    }

#if !os(macOS)
    var continuationInfoSheet: some View {
        NavigationStack {
            Group {
                if let continuationInformationText {
                    ScrollView {
                        RenderedMarkdownText(
                            sourceText: continuationInformationText,
                            alignment: .leading
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    }
                } else {
                    ContentUnavailableView(
                        AppLocalization.string("No Information", default: "No Information"),
                        systemImage: "info.circle",
                        description: Text(AppLocalization.string("No information available.", default: "No information available."))
                    )
                }
            }
            .navigationTitle(AppLocalization.string("Information", default: "Information"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingContinuationInfo = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
#endif
}
