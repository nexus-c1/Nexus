import AppIntents
import CoreSpotlight
import Foundation
import OSLog

enum NexusSpotlightIndexer {
    @MainActor
    static func indexCurrentContent() {
        Task {
            do {
                let conversations = try await NexusConversationQuery().allEntities()
                let projects = try await NexusProjectQuery().allEntities()
                try await CSSearchableIndex.default().indexAppEntities(conversations)
                try await CSSearchableIndex.default().indexAppEntities(projects)
            } catch {
                LocalConversationEngine.logger.error("Spotlight indexing failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
