import Foundation
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

struct WatchConversationEngine {
    let modelContext: ModelContext
    let deviceID: String

    func sendMessage(
        conversationID: UUID,
        branchID: UUID,
        text: String
    ) async throws {
        let store = WatchConversationStore(modelContext: modelContext, deviceID: deviceID)
        _ = try store.appendTurn(
            conversationID: conversationID,
            branchID: branchID,
            role: .user,
            text: text
        )
        let transcript = try WatchConversationProjectionService(modelContext: modelContext)
            .projectTranscript(conversationID: conversationID, branchID: branchID)
        let assistantTurn = try store.createAssistantPlaceholder(conversationID: conversationID, branchID: branchID)
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let descriptor = try resolveProviderDescriptor(settings: settings)
        let request = try makeGenerationRequest(
            message: text,
            conversationID: conversationID,
            transcript: transcript,
            settings: settings
        )

        do {
            let stream = try streamGenerate(using: descriptor, request: request)
            var finalText = ""
            for try await chunk in stream {
                finalText = chunk.accumulatedText
                try store.updateTurn(
                    turnID: assistantTurn.id,
                    text: finalText,
                    status: .generating
                )
            }

            let normalized = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard normalized.isEmpty == false else {
                throw WatchConversationDataError.emptyResponse
            }

            try store.updateTurn(
                turnID: assistantTurn.id,
                text: normalized,
                status: .complete
            )

            try await generateTitleIfNeeded(
                conversationID: conversationID,
                userMessage: text,
                assistantResponse: normalized,
                settings: settings,
                descriptor: descriptor
            )
        } catch {
            let failureText = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            try? store.updateTurn(
                turnID: assistantTurn.id,
                text: failureText.isEmpty ? WatchAppLocalization.generationFailedLabel : failureText,
                status: .failed
            )
            throw error
        }
    }

    private func makeGenerationRequest(
        message: String,
        conversationID: UUID,
        transcript: [WatchProjectedTurn],
        settings: ModelServiceSettings
    ) throws -> WatchModelGenerationRequest {
        let conversation = try fetchConversation(id: conversationID)
        let project = try fetchProject(id: conversation.projectID)
        let temperature = settings.normalResponseTemperature ?? 0.3
        let preparedTranscript = AgentPromptContextSupport.prepareTranscriptLayout(
            transcript: transcript,
            automaticTranscriptCompactionEnabled: settings.automaticTranscriptCompactionEnabled ?? true,
            automaticTranscriptRecentTurnLimit: max(4, settings.automaticTranscriptRecentTurnLimit ?? 10),
            automaticTranscriptTurnCharacterLimit: max(settings.automaticTranscriptTurnCharacterLimit ?? 500, 120),
            displayText: { $0.displayText },
            roleDisplayName: { $0.role.rawValue.capitalized },
            rebuild: { turn, truncatedText in
                let part = WatchProjectedMessagePart(
                    id: turn.id,
                    ordinal: 0,
                    partType: .text,
                    text: truncatedText
                )
                return WatchProjectedTurn(
                    id: turn.id,
                    role: turn.role,
                    status: turn.status,
                    createdAt: turn.createdAt,
                    contentPreview: truncatedText,
                    parts: [part]
                )
            }
        )

        return WatchModelGenerationRequest(
            conversationID: conversationID,
            normalizedInput: message.trimmingCharacters(in: .whitespacesAndNewlines),
            systemPrompt: resolvedSystemPrompt(from: settings),
            contextBlocks: contextBlocks(
                for: settings,
                conversation: conversation,
                project: project,
                transcript: preparedTranscript.transcript,
                transcriptLayoutBlocks: preparedTranscript.contextBlocks
            ),
            transcript: preparedTranscript.transcript,
            temperature: temperature
        )
    }

}
