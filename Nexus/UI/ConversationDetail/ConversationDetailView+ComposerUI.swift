import SwiftUI
import SwiftData
import Textual
import OSLog
import UniformTypeIdentifiers
import PhotosUI
#if canImport(Speech)
import Speech
#endif
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension ConversationDetailView {
    var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let submissionError {
                Text(submissionError)
                    .font(.caption)
                    .foregroundStyle(.gray)
            }
            if pendingAttachments.isEmpty == false {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { attachment in
                            pendingAttachmentCard(attachment)
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Button {
                    isManagingAttachments = true
                } label: {
                    Image(systemName: pendingAttachments.isEmpty ? "paperclip" : "paperclip.badge.ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.plain)
                .help(AppLocalization.string("Manage Attachments", default: "Manage Attachments"))
                .modifier(CircularGlassButtonModifier(tint: pendingAttachments.isEmpty ? .secondary : .blue))
#if os(macOS)
                .popover(isPresented: $isManagingAttachments, arrowEdge: .top) {
                    AttachmentManagerPopover(
                        attachments: pendingAttachments,
                        projectFiles: availableProjectFiles,
                        onImportFiles: {
                            isImportingAttachments = true
                        },
                        onImportContinuityURLs: { urls in
                            handleAttachmentImport(.success(urls))
                        },
                        onImportContinuityPayloads: { payloads in
                            do {
                                let importedAttachments = try makeAttachments(from: payloads)
                                applyImportedAttachments(importedAttachments)
                            } catch {
                                attachmentImportErrorMessage = error.localizedDescription
                                submissionError = error.localizedDescription
                            }
                        },
                        onToggleProjectFile: { entry in
                            toggleProjectFileAttachment(entry)
                        },
                        onRemoveAttachment: { attachment in
                            removePendingAttachment(attachment)
                        },
                        onPreviewAttachment: { attachment in
                            dismissAttachmentManagerAndPresentPreview(for: attachment)
                        },
                        previewingAttachmentID: nil
                    )
                }
#endif

                voiceMicrophoneButton

                composerField

                Button(action: performComposerPrimaryAction) {
                    Image(systemName: isSubmitting ? "stop.fill" : "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.plain)
                .contentShape(Circle())
                .help(isSubmitting
                    ? AppLocalization.string("Stop Generating", default: "Stop Generating")
                    : AppLocalization.string("Send Message", default: "Send Message"))
                .modifier(CircularGlassButtonModifier(tint: sendButtonTint))
                .animation(.easeInOut(duration: 0.18), value: canSubmitMessage)
                .animation(.easeInOut(duration: 0.18), value: isSubmitting)
                .disabled(!isSubmitting && !canSubmitMessage)
                .zIndex(1)
            }
        }
        .padding()
#if !os(macOS)
        .sheet(isPresented: $isManagingAttachments, onDismiss: continuePendingAttachmentImportIfNeeded) {
            AttachmentManagerSheet(
                attachments: pendingAttachments,
                projectFiles: availableProjectFiles,
                onImportFiles: {
                    beginAttachmentImport(.files)
                },
                onImportPhotos: {
                    beginAttachmentImport(.photos)
                },
                onCapturePhoto: {
                    beginAttachmentImport(.camera)
                },
                onScanDocument: {
                    beginAttachmentImport(.scanner)
                },
                onToggleProjectFile: { entry in
                    toggleProjectFileAttachment(entry)
                },
                onRemoveAttachment: { attachment in
                    removePendingAttachment(attachment)
                },
                onPreviewAttachment: { attachment in
                    dismissAttachmentManagerAndPresentPreview(for: attachment)
                },
                previewingAttachmentID: nil
            )
#if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
#endif
        }
#endif
        .fileImporter(
            isPresented: $isImportingAttachments,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handleAttachmentImport(result)
        }
#if os(iOS)
        .photosPicker(
            isPresented: $isPickingPhotoAttachments,
            selection: $selectedPhotoAttachmentItems,
            maxSelectionCount: nil,
            matching: .images,
            preferredItemEncoding: .current
        )
        .onChange(of: selectedPhotoAttachmentItems) { _, items in
            handlePhotoAttachmentSelection(items)
        }
        .fullScreenCover(isPresented: $isCapturingCameraAttachment) {
            AttachmentCameraCaptureSheet(
                onCancel: {
                    isCapturingCameraAttachment = false
                },
                onCapture: { data, contentType in
                    isCapturingCameraAttachment = false
                    Task { @MainActor in
                        await importAttachmentPayloads([(data: data, contentType: contentType, preferredName: "camera-capture")])
                    }
                }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $isScanningDocumentAttachment) {
            AttachmentDocumentScannerSheet(
                onCancel: {
                    isScanningDocumentAttachment = false
                },
                onScan: { payloads in
                    isScanningDocumentAttachment = false
                    Task { @MainActor in
                        await importAttachmentPayloads(payloads)
                    }
                }
            )
            .ignoresSafeArea()
        }
#endif
        .task(id: attachmentWorkspaceSignature) {
            loadAvailableProjectFiles()
        }
    }

    @ViewBuilder
    func thinkingWidget(maxHeight: CGFloat) -> some View {
        AgentActivityPanel(
            title: AppLocalization.thinkingLabel,
            isExpanded: isThinkingWidgetExpanded,
            isRunning: isSubmitting,
            modelLabel: displayedGenerationModelLabel,
            localRuntimeResidencySnapshot: localRuntimeResidencySnapshot,
            showsOnDeviceModelsMemoryChart: shouldShowOnDeviceModelsMemoryChart,
            thinkingText: effectiveThinkingText,
            toolCalls: displayedToolCallItems,
            maxExpandedHeight: maxHeight,
            onToggle: {
                dismissKeyboard()
                withAnimation(.easeInOut(duration: 0.18)) {
                    isThinkingWidgetExpanded.toggle()
                }
            }
        )
    }

    @ViewBuilder
    var transcriptContent: some View {
        if transcript.isEmpty {
            ContentUnavailableView(
                AppLocalization.string("No Turns Yet", default: "No Turns Yet"),
                systemImage: "text.bubble",
                description: Text(AppLocalization.string("Submit a turn to create the first node in this conversation.", default: "Submit a turn to create the first node in this conversation."))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(transcript) { turn in
                            TurnBubble(
                                turn: turn,
                                accuracyState: accuracyWidgetState(for: turn),
                                violenceState: violenceWidgetState(for: turn),
                                onTap: {
                                    dismissKeyboard()
                                },
                                onRetry: canRetry(turn) ? {
                                    retry(from: turn)
                                } : nil,
                                onEdit: canEdit(turn) ? {
                                    edit(from: turn)
                                } : nil,
                                onCopy: canCopy(turn) ? {
                                    copyBubbleText(turn)
                                } : nil,
                                onSelectText: canCopy(turn) ? {
                                    presentTextSelection(for: turn)
                                } : nil,
                                onShare: canShare(turn) ? {
                                    shareTurn(turn)
                                } : nil,
                                onPreviewAttachment: { attachment in
                                    presentAttachmentPreview(attachment)
                                }
                            )
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.transcriptBottomID)
                    }
                    .padding()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    dismissKeyboard()
                }
                .simultaneousGesture(
                    TapGesture().onEnded {
                        dismissKeyboard()
                    }
                )
                .onAppear {
                    scheduleTranscriptScroll(using: proxy, animated: false)
                }
                .task(id: transcriptScrollSignature) {
                    scheduleTranscriptScroll(using: proxy, animated: true)
                }
            }
        }
    }

    var sendButtonTint: Color {
        if isSubmitting {
            return .gray
        }
        return canSubmitMessage ? .blue : .secondary
    }

    var headerVerticalSpacing: CGFloat {
        isCompactDetailLayout ? 8 : 12
    }

    var transcriptScrollSignature: String {
        transcript
            .map { "\($0.id.uuidString):\($0.status.rawValue):\($0.displayText)" }
            .joined(separator: "|")
    }

    var isCompactDetailLayout: Bool {
#if os(macOS)
        false
#else
        horizontalSizeClass == .compact
#endif
    }

    var composerField: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 46)

            NativeComposerTextView(
                text: $composerText,
                isFocused: $isComposerFocused,
                height: $composerFieldHeight,
                onSubmit: submitTurn
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(
                maxWidth: .infinity,
                minHeight: 46,
                idealHeight: composerFieldHeight,
                maxHeight: 132,
                alignment: .topLeading
            )
            .opacity(isSubmitting ? 0.88 : 1)
            .animation(.easeInOut(duration: 0.16), value: isSubmitting)

            if composerText.isEmpty {
                Text(
                    pendingAttachments.isEmpty
                        ? AppLocalization.string("Send a message", default: "Send a message")
                        : AppLocalization.string("Add a note or send with attachments", default: "Add a note or send with attachments")
                )
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .allowsHitTesting(false)
            }
        }
        .modifier(CapsuleGlassFieldModifier(cornerRadius: composerFieldCornerRadius))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
    }

    var composerFieldCornerRadius: CGFloat {
        18
    }

    var attachmentWorkspaceSignature: String {
        "\(effectiveProjectDetail?.id.uuidString ?? "none")-\(effectiveProjectDetail?.updatedAt.timeIntervalSinceReferenceDate ?? 0)"
    }

    @ViewBuilder
    func pendingAttachmentCard(_ attachment: ConversationAttachment) -> some View {
        PendingAttachmentCard(
            attachment: attachment,
            layoutStyle: .compact,
            showsPreviewAffordance: true,
            isPreviewLoading: false,
            onPreview: {
                presentAttachmentPreview(attachment)
            },
            onRemove: {
                removePendingAttachment(attachment)
            },
            showsRemoveButton: true
        )
        .frame(width: 190)
    }

    func presentAttachmentPreview(_ attachment: ConversationAttachment) {
#if os(macOS)
        MacQuickLookPanelController.shared.present(url: attachment.fileURL)
#elseif os(iOS)
        quickLookAttachmentRequest = AttachmentQuickLookRequest(url: attachment.fileURL)
#endif
    }

    func dismissAttachmentManagerAndPresentPreview(for attachment: ConversationAttachment) {
        isManagingAttachments = false
        Task { @MainActor in
            await Task.yield()
            presentAttachmentPreview(attachment)
        }
    }

    var transferMenu: some View {
        Menu {
            Button(AppLocalization.string("Export Chat…", default: "Export Chat…")) {
                chatTransferController.requestExportCurrentConversation()
            }
            Button(AppLocalization.string("Import Chat…", default: "Import Chat…")) {
                chatTransferController.requestImportChat()
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
        }
        .buttonStyle(.plain)
        .help(AppLocalization.string("Chat Options", default: "Chat Options"))
        .modifier(CircularGlassButtonModifier(tint: .secondary))
    }

    @ViewBuilder
    var voiceMicrophoneButton: some View {
#if canImport(Speech)
        Button {
            handleVoiceMicrophoneTap()
        } label: {
            Image(systemName: voiceInputService.isRecording ? "mic.fill" : "mic")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .symbolEffect(.pulse, isActive: voiceInputService.isRecording)
        }
        .buttonStyle(.plain)
        .help(voiceInputService.isRecording
            ? AppLocalization.string("Stop Recording", default: "Stop Recording")
            : AppLocalization.string("Voice Input", default: "Voice Input"))
        .modifier(CircularGlassButtonModifier(tint: voiceInputService.isRecording ? .red : .secondary))
        .animation(.easeInOut(duration: 0.18), value: voiceInputService.isRecording)
        .onChange(of: voiceInputService.isRecording) { wasRecording, isNowRecording in
            if wasRecording && !isNowRecording {
                applyVoiceTranscription()
            }
        }
#else
        EmptyView()
#endif
    }

    func handleVoiceMicrophoneTap() {
        if voiceInputService.isRecording {
            voiceInputService.stopRecording()
        } else {
            switch voiceInputService.authorizationStatus {
            case .authorized:
                voiceInputService.startRecording()
            case .notDetermined:
                voiceInputService.requestAuthorization()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(500))
                    if voiceInputService.authorizationStatus == .authorized {
                        voiceInputService.startRecording()
                    }
                }
            case .denied, .unavailable:
                submissionError = AppLocalization.string("Speech recognition permission is required. Enable it in Settings.", default: "Speech recognition permission is required. Enable it in Settings.")
            }
        }
    }

    func applyVoiceTranscription() {
        let text = voiceInputService.transcribedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composerText = text
        } else {
            composerText += " " + text
        }
    }
}
