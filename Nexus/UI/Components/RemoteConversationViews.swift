import SwiftUI

struct RemoteConversationDetailView: View {
    private static let transcriptBottomID = "remote-transcript-bottom"

    let snapshot: PeerLiveSnapshot
    let isPromotingLocally: Bool
    let onContinueLocally: () -> Void
    let onStopGenerating: () -> Void

    private var continueLabelText: String {
#if os(macOS)
        isPromotingLocally
            ? AppLocalization.string("Preparing Local Copy…", default: "Preparing Local Copy…")
            : AppLocalization.string("Continue on This Mac", default: "Continue on This Mac")
#else
        isPromotingLocally
            ? AppLocalization.string("Preparing Local Copy…", default: "Preparing Local Copy…")
            : AppLocalization.string("Continue on This iPhone", default: "Continue on This iPhone")
#endif
    }

    private var continueSymbolName: String {
#if os(macOS)
        isPromotingLocally ? "arrow.triangle.2.circlepath" : "macwindow.badge.plus"
#else
        isPromotingLocally ? "arrow.triangle.2.circlepath" : "iphone.badge.plus"
#endif
    }

    private var mirroredTranscript: [ProjectedTurn] {
        snapshot.transcript.map(\.projectedValue)
    }

    private var transcriptScrollSignature: String {
        snapshot.transcript
            .map {
                let text = $0.parts
                    .sorted { $0.ordinal < $1.ordinal }
                    .compactMap(\.text)
                    .joined()
                return "\($0.id.uuidString):\($0.status.rawValue):\(text)"
            }
            .joined(separator: "|")
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: snapshot.isGenerating ? "sparkles.rectangle.stack" : "iphone.and.arrow.forward")
                        .font(.headline)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.conversationTitle)
                            .font(.title3.weight(.semibold))
                        Text(
                            snapshot.isGenerating
                                ? AppLocalization.format("%@ is generating live", default: "%@ is generating live", snapshot.displayName)
                                : AppLocalization.format("Live mirror from %@", default: "Live mirror from %@", snapshot.displayName)
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if snapshot.isGenerating {
                        Button(action: onStopGenerating) {
                            Label(AppLocalization.string("Stop", default: "Stop"), systemImage: "stop.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        InlineActivityIndicator()
                    }
                }

                Text(AppLocalization.string("This view is mirrored live from a nearby device. Transcript and thinking updates appear here before durable sync catches up.", default: "This view is mirrored live from a nearby device. Transcript and thinking updates appear here before durable sync catches up."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button {
                        onContinueLocally()
                    } label: {
                        Label(
                            continueLabelText,
                            systemImage: continueSymbolName
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isPromotingLocally)

                    Text(AppLocalization.string("The mirrored chat is copied into local SwiftData storage and opened as a normal conversation.", default: "The mirrored chat is copied into local SwiftData storage and opened as a normal conversation."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()

            Divider()

            if let thinkingText = snapshot.thinkingText,
               thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
               snapshot.isGenerating {
                RemoteThinkingWidget(thinkingText: thinkingText)
                Divider()
            }

            if mirroredTranscript.isEmpty {
                ContentUnavailableView(
                    snapshot.conversationTitle,
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text(
                        snapshot.isGenerating
                            ? AppLocalization.format("%@ just started generating. Live transcript will appear here as chunks arrive.", default: "%@ just started generating. Live transcript will appear here as chunks arrive.", snapshot.displayName)
                            : AppLocalization.format("Connected to %@, but no mirrored transcript has arrived yet.", default: "Connected to %@, but no mirrored transcript has arrived yet.", snapshot.displayName)
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(mirroredTranscript) { turn in
                                TurnBubble(
                                    turn: turn,
                                    accuracyState: nil,
                                    violenceState: nil,
                                    onTap: {},
                                    onRetry: nil,
                                    onEdit: nil,
                                    onCopy: nil,
                                    onSelectText: nil,
                                    onShare: nil,
                                    onPreviewAttachment: nil
                                )
                            }

                            Color.clear
                                .frame(height: 1)
                                .id(Self.transcriptBottomID)
                        }
                        .padding()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onAppear {
                        scrollToBottom(using: proxy, animated: false)
                    }
                    .task(id: transcriptScrollSignature) {
                        scrollToBottom(using: proxy, animated: true)
                    }
                }
            }
        }
        .navigationTitle(snapshot.conversationTitle)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private func scrollToBottom(using proxy: ScrollViewProxy, animated: Bool) {
        let action = {
            proxy.scrollTo(Self.transcriptBottomID, anchor: .bottom)
        }

        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                action()
            }
        } else {
            action()
        }
    }
}

struct PendingHandoffDetailView: View {
    let route: ConversationRoute

    var body: some View {
        VStack(spacing: 16) {
            InlineActivityIndicator(size: 22)
            Text(AppLocalization.string("Opening Conversation", default: "Opening Conversation"))
                .font(.title3.weight(.semibold))
            Text(AppLocalization.string("This chat was continued from another device. Nexus will open it automatically as soon as the synced conversation and branch arrive on this device.", default: "This chat was continued from another device. Nexus will open it automatically as soon as the synced conversation and branch arrive on this device."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Text(route.conversationID.uuidString)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
        .navigationTitle(AppLocalization.string("Handoff", default: "Handoff"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

struct RemoteThinkingWidget: View {
    let thinkingText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                InlineActivityIndicator(size: 14)
                Text(AppLocalization.thinkingLabel)
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }

            RenderedMarkdownText(sourceText: thinkingText, alignment: .leading)
                .font(.footnote)
        }
        .padding()
        .background(.secondary.opacity(0.08))
    }
}
