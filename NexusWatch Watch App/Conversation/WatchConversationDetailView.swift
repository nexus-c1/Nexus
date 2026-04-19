import SwiftData
import SwiftUI

struct WatchConversationDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @Query(sort: \Branch.updatedAt, order: .reverse) private var branches: [Branch]
    @Query(sort: \Turn.updatedAt, order: .forward) private var turns: [Turn]
    @Query(sort: \MessagePart.ordinal, order: .forward) private var parts: [MessagePart]

    let conversationID: UUID

    @State private var draft = ""
    @State private var errorMessage: String?
    @State private var isSending = false

    private static let bottomAnchorID = "watch_transcript_bottom"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let projectTitle {
                        Text(projectTitle)
                            .font(.caption)
                            .foregroundStyle(.blue)
                            .lineLimit(1)
                    }

                    if transcript.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "ellipsis.message")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text("Send a message to start the conversation.")
                                .font(.footnote)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(transcript) { turn in
                                MessageBubble(turn: turn)
                            }
                        }
                    }

                    TextField("Send a message", text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .glassEffect()
                        .lineLimit(1...4)
                        .submitLabel(.send)
                        .onSubmit(send)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomAnchorID)
                }
            }
            .onAppear {
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
        }
        .navigationTitle(conversation?.title ?? "Chat")
    }

    private var conversation: Conversation? {
        conversations.first(where: { $0.id == conversationID })
    }

    private var projectTitle: String? {
        guard let projectID = conversation?.projectID else {
            return nil
        }
        return projects.first(where: { $0.id == projectID })?.title
    }

    private var primaryBranch: Branch? {
        branches.first(where: { $0.conversationID == conversationID && $0.isPrimary })
            ?? branches.first(where: { $0.id == conversation?.primaryBranchID })
            ?? branches.first(where: { $0.conversationID == conversationID })
    }

    private var transcript: [WatchProjectedTurn] {
        guard let primaryBranch else {
            return []
        }
        let service = WatchConversationProjectionService(modelContext: modelContext)
        return (try? service.projectTranscript(conversationID: conversationID, branchID: primaryBranch.id)) ?? []
    }

    private var isSendDisabled: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || primaryBranch == nil || isSending
    }

    private func send() {
        guard let primaryBranch else {
            return
        }
        let message = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard message.isEmpty == false else {
            return
        }

        draft = ""
        errorMessage = nil
        isSending = true

        Task {
            do {
                let engine = WatchConversationEngine(
                    modelContext: modelContext,
                    deviceID: WatchAppDevice.currentID
                )
                try await engine.sendMessage(
                    conversationID: conversationID,
                    branchID: primaryBranch.id,
                    text: message
                )
                await MainActor.run {
                    isSending = false
                }
            } catch {
                await MainActor.run {
                    isSending = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

struct MessageBubble: View {
    let turn: WatchProjectedTurn

    var body: some View {
        Group {
            if isOutgoing {
                outgoingBubble
            } else {
                incomingPlainText
            }
        }
        .padding(.horizontal, 2)
    }

    private var isOutgoing: Bool {
        turn.role == .user
    }

    @ViewBuilder
    private var outgoingBubble: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if turn.hasThinkingPlaceholder || (turn.displayText.isEmpty && (turn.status == .pending || turn.status == .generating)) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
            } else {
                WatchRenderedMarkdownText(
                    sourceText: turn.displayText.isEmpty ? " " : turn.displayText,
                    foregroundStyle: AnyShapeStyle(.white)
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.blue)
        )
    }

    @ViewBuilder
    private var incomingPlainText: some View {
        VStack(alignment: .leading, spacing: 2) {
            if turn.hasThinkingPlaceholder || (turn.displayText.isEmpty && (turn.status == .pending || turn.status == .generating)) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.secondary)
            } else {
                WatchRenderedMarkdownText(
                    sourceText: turn.displayText.isEmpty ? " " : turn.displayText,
                    foregroundStyle: AnyShapeStyle(.primary)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
