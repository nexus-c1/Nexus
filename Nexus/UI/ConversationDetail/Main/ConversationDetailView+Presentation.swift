import SwiftUI
import OSLog

extension ConversationDetailView {
    var body: some View {
        detailBodyWithCommandObservers
    }

    var detailBodyContent: some View {
        GeometryReader { proxy in
            conversationDetailBody(availableHeight: proxy.size.height)
        }
    }

    var detailBodyWithPresentation: some View {
        detailBodyContent
        .animation(.easeInOut(duration: 0.22), value: showsThinkingWidget)
        .animation(.easeInOut(duration: 0.18), value: isThinkingWidgetExpanded)
        .overlay(alignment: .top) {
            if isPreparingSharedExport {
                SharedExportProgressBanner(
                    title: sharedExportProgressTitle,
                    message: sharedExportProgressMessage
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $isShowingGraph) {
            graphSheet
#if os(iOS)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
#endif
        }
#if !os(macOS)
        .sheet(isPresented: $isShowingContinuationInfo) {
            continuationInfoSheet
        }
#endif
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button {
                    isShowingConversationActions = true
                } label: {
                    HStack(spacing: 6) {
                        Text(conversation.title)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        #else
        .toolbar(id: "conversation-detail-toolbar") {
            Group {
            if isDraftConversation == false {
                ToolbarItem(id: "fork-branch", placement: .primaryAction, showsByDefault: true) {
                    Button(action: forkBranch) {
                        Label(
                            AppLocalization.string("Fork Branch", default: "Fork Branch"),
                            systemImage: "arrow.triangle.branch"
                        )
                    }
                    .help(AppLocalization.string("Fork Branch", default: "Fork Branch"))
                    .disabled(selectedBranch == nil)
                }

                ToolbarItem(id: "view-map", placement: .primaryAction, showsByDefault: true) {
                    Button(action: openGraph) {
                        Label(
                            AppLocalization.string("View Map", default: "View Map"),
                            systemImage: "point.3.connected.trianglepath.dotted"
                        )
                    }
                    .help(AppLocalization.string("View Map", default: "View Map"))
                    .disabled(branches.isEmpty)
                }

                ToolbarItem(id: "share-conversation", placement: .primaryAction, showsByDefault: true) {
                    Button(action: shareWholeConversation) {
                        if isPreparingSharedExport {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label(
                                AppLocalization.string("Share Conversation", default: "Share Conversation"),
                                systemImage: "square.and.arrow.up"
                            )
                        }
                    }
                    .help(AppLocalization.string("Share Conversation", default: "Share Conversation"))
                    .accessibilityLabel(AppLocalization.string("Share Conversation", default: "Share Conversation"))
                    .disabled(transcript.isEmpty || isPreparingSharedExport)
                }

                ToolbarItem(id: "rename-conversation", placement: .primaryAction, showsByDefault: true) {
                    Button(action: onRequestRename) {
                        Label(
                            AppLocalization.string("Rename Conversation", default: "Rename Conversation"),
                            systemImage: "pencil"
                        )
                    }
                    .help(AppLocalization.string("Rename Conversation", default: "Rename Conversation"))
                }

                ToolbarSpacer(.fixed, placement: .primaryAction)
            }

            ToolbarItem(id: "export-chat", placement: .primaryAction, showsByDefault: true) {
                Button {
                    chatTransferController.requestExportCurrentConversation()
                } label: {
                    Label(
                        AppLocalization.string("Export Chat…", default: "Export Chat…"),
                        systemImage: "square.and.arrow.up.on.square"
                    )
                }
                .help(AppLocalization.string("Export Chat…", default: "Export Chat…"))
            }

            ToolbarItem(id: "import-chat", placement: .primaryAction, showsByDefault: true) {
                Button {
                    chatTransferController.requestImportChat()
                } label: {
                    Label(
                        AppLocalization.string("Import Chat…", default: "Import Chat…"),
                        systemImage: "square.and.arrow.down.on.square"
                    )
                }
                .help(AppLocalization.string("Import Chat…", default: "Import Chat…"))
            }

            if isDraftConversation == false {
                ToolbarSpacer(.fixed, placement: .primaryAction)

                ToolbarItem(id: "delete-conversation", placement: .primaryAction, showsByDefault: true) {
                    Button(role: .destructive, action: onRequestDeleteConversation) {
                        Label(
                            AppLocalization.string("Delete Conversation", default: "Delete Conversation"),
                            systemImage: "trash"
                        )
                    }
                    .help(AppLocalization.string("Delete Conversation", default: "Delete Conversation"))
                }
            }
            }
            .customizationBehavior(.default)
        }
        .toolbarRole(.automatic)
        .toolbarTitleDisplayMode(.inline)
        .modifier(WindowToolbarConfigurationModifier(toolbarIdentifier: "conversation-detail-toolbar"))
#endif
#if os(macOS)
        .navigationTitle(conversation.title)
        .navigationSubtitle(conversationToolbarSubtitleText)
#else
        .navigationTitle(conversation.title)
#endif
#if os(iOS)
        .sheet(isPresented: $isShowingConversationActions, onDismiss: {
            conversationActionsPath = []
        }) {
            conversationActionsPopover
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
#endif
        .sheet(isPresented: $isShowingTitleReview) {
            ConversationTitleReviewSheet(
                currentTitle: conversation.title,
                suggestedTitle: suggestedTitleDraft,
                customTitle: $customSuggestedTitle,
                interval: periodicRenameInterval,
                onKeep: dismissTitleReview,
                onAccept: acceptSuggestedTitle,
                onUseCustom: acceptCustomSuggestedTitle
            )
#if os(iOS)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
#endif
        }
        .sheet(item: $textSelectionTurn) { turn in
            TurnTextSelectionSheet(
                title: bubbleMenuTitle(for: turn),
                text: plainTextForBubbleActions(for: turn),
                onClose: {
                    textSelectionTurn = nil
                },
                onCopy: {
                    copyBubbleText(turn)
                }
            )
#if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
#endif
        }
#if os(iOS)
        .fullScreenCover(item: $quickLookAttachmentRequest) { request in
            AttachmentQuickLookSheet(
                url: request.url,
                onClose: {
                    quickLookAttachmentRequest = nil
                }
            )
        }
#endif
        .platformSharePresenter(sharedFile: $pendingSharedExportFile)
#if os(iOS)
        .background(
            ConversationScreenshotRegistration(
                conversationTitle: conversation.title,
                branchName: selectedBranch?.displayName,
                turns: transcript
            )
        )
#endif
        .alert(AppLocalization.string("Delete Selected Node?", default: "Delete Selected Node?"), isPresented: deleteNodeConfirmationBinding, presenting: pendingGraphNodeDeletion) { node in
            Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                confirmDeleteSelectedNode(node)
            }
            Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel) {
                cancelDeleteSelectedNode()
            }
        } message: { _ in
            Text(AppLocalization.string("This removes the selected node and the later turns owned by that branch.", default: "This removes the selected node and the later turns owned by that branch."))
        }
        .alert(AppLocalization.string("Delete Branch?", default: "Delete Branch?"), isPresented: $isShowingDeleteBranchConfirmation) {
            Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                deleteSelectedBranch()
            }
            Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel) {
                isShowingDeleteBranchConfirmation = false
            }
        } message: {
            Text(AppLocalization.string("Delete the current branch? Shared history is kept, but turns owned by this branch are removed.", default: "Delete the current branch? Shared history is kept, but turns owned by this branch are removed."))
        }
    }

    var detailBodyWithStateObservers: some View {
        detailBodyWithPrimaryObservers
        .onChange(of: composerText) { _, _ in
            updateCommandState()
            syncOnDeviceModelsComposerState()
        }
        .onChange(of: isSubmitting) { _, _ in
            updateCommandState()
            syncOnDeviceModelsGenerationState()
        }
        .onChange(of: isComposerFocused) { _, _ in
            syncOnDeviceModelsComposerState()
        }
        .onChange(of: scenePhase) { _, newValue in
            localRuntimeResidencyController.scenePhaseDidChange(newValue, modelContext: modelContext)
        }
        .onChange(of: windowAttachmentDropController.pendingRequest?.id) { _, _ in
            consumePendingWindowAttachmentDropIfNeeded()
        }
        .task(id: pendingInitialSubmissionTaskKey) {
            await autoSubmitPendingInitialSubmissionIfNeeded()
        }
        .onAppear {
            handleDetailAppear()
            consumePendingWindowAttachmentDropIfNeeded()
        }
        .onDisappear {
            handleDetailDisappear()
        }
    }

    var detailBodyWithPrimaryObservers: some View {
        detailBodyWithPresentation
        .task(id: taskKey) {
            guard isDraftConversation == false else {
                transcript = []
                return
            }
            Self.logger.debug("detail task fired conversation=\(conversation.id.uuidString, privacy: .public) taskKey=\(taskKey, privacy: .public)")
            synchronizeSelectedBranch()
            applyIncomingRouteIfNeeded()
            reloadTranscript()
            persistContinuationSnapshot()
        }
        .onChange(of: branches.map(\.id)) { _, _ in
            Self.logger.debug("branches changed conversation=\(conversation.id.uuidString, privacy: .public) branchCount=\(branches.count, privacy: .public)")
            handleBranchesChanged()
        }
        .onChange(of: selectedBranchID) { _, _ in
            Self.logger.debug("selectedBranchID changed conversation=\(conversation.id.uuidString, privacy: .public) selectedBranch=\(selectedBranchID?.uuidString ?? "nil", privacy: .public)")
            refreshStreamingStateFromController()
            synchronizeSelectedBranch()
            reloadTranscript()
            loadGraphIfVisible()
            persistContinuationSnapshot()
        }
        .onChange(of: selectedContinuationTurnID) { _, _ in
            Self.logger.debug("selectedContinuationTurnID changed conversation=\(conversation.id.uuidString, privacy: .public) turn=\(selectedContinuationTurnID?.uuidString ?? "nil", privacy: .public)")
            reloadTranscript()
            persistContinuationSnapshot()
        }
        .onChange(of: transcript.map(\.id)) { _, _ in
            Self.logger.debug("transcript ids changed conversation=\(conversation.id.uuidString, privacy: .public) transcriptCount=\(transcript.count, privacy: .public)")
            persistContinuationSnapshot()
        }
        .onChange(of: continuedProcessingTaskController.activeContext) { _, _ in
            refreshStreamingStateFromController()
        }
        .onChange(of: conversation.title) { _, _ in
            publishContinuationState()
        }
        .onChange(of: currentThinkingText) { _, _ in
            Self.logger.debug("thinking text changed conversation=\(conversation.id.uuidString, privacy: .public) hasThinking=\((currentThinkingText?.isEmpty == false), privacy: .public)")
            publishContinuationState()
            autoExpandThinkingWidgetIfNeeded()
        }
        .onChange(of: latestLiveSnapshotSignature) { _, _ in
            applyLatestLiveSnapshotIfNeeded()
            refreshSyncedThinkingState()
            autoExpandThinkingWidgetIfNeeded()
        }
        .onChange(of: toolCallStatusSignature) { _, _ in
            autoExpandThinkingWidgetIfNeeded()
        }
        .onChange(of: conversationSessionController.incomingRouteToken) { _, _ in
            Self.logger.debug("incoming route token changed conversation=\(conversation.id.uuidString, privacy: .public) token=\(conversationSessionController.incomingRouteToken, privacy: .public)")
            applyIncomingRouteIfNeeded()
            reloadTranscript()
            persistContinuationSnapshot()
        }
        .onChange(of: nearbyLiveStateService.incomingStopRequestToken) { _, _ in
            handleIncomingStopRequestIfNeeded()
        }
    }

    var detailBodyWithCommandObservers: some View {
        detailBodyWithStateObservers
        .onChange(of: conversationCommandController.openMapRequestToken) { _, _ in
            if branches.isEmpty == false {
                openGraph()
            }
        }
        .onChange(of: conversationCommandController.forkBranchRequestToken) { _, _ in
            if selectedBranch != nil {
                forkBranch()
            }
        }
        .onChange(of: conversationCommandController.sendMessageRequestToken) { _, _ in
            if canSubmitMessage {
                submitTurn()
            }
        }
    }

    @ViewBuilder
    func conversationDetailBody(availableHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            if shouldShowDetailHeader {
                header
                Divider()
            }
            if liveSnapshots.isEmpty == false {
                liveStateBanner
                Divider()
            }
            if shouldDisplayThinkingWidget {
                thinkingWidget(maxHeight: max(220, availableHeight * (2.0 / 3.0)))
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.92, anchor: .top).combined(with: .opacity)
                    ))
                Divider()
                    .transition(.opacity)
            }
            transcriptContent
            Divider()
            composer
        }
    }
}
