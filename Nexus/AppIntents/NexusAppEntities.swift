import AppIntents
import CoreSpotlight
import Foundation
import SwiftData
import UniformTypeIdentifiers

struct NexusConversationEntity: IndexedEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Conversation")
    static var defaultQuery = NexusConversationQuery()

    let id: UUID
    let title: String
    let projectTitle: String?
    let updatedAt: Date
    let primaryBranchID: UUID?
    let isPinned: Bool

    var displayRepresentation: DisplayRepresentation {
        let subtitle = [projectTitle, isPinned ? "Pinned" : nil]
            .compactMap(\.self)
            .joined(separator: " • ")

        return DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: title),
            subtitle: subtitle.isEmpty ? nil : LocalizedStringResource(stringLiteral: subtitle),
            image: .init(systemName: isPinned ? "pin.fill" : "bubble.left.and.bubble.right")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .content)
        attributes.title = title
        attributes.displayName = title
        attributes.contentDescription = projectTitle
        attributes.keywords = [title, projectTitle, isPinned ? "pinned" : nil].compactMap(\.self)
        attributes.lastUsedDate = updatedAt
        attributes.contentCreationDate = updatedAt
        return attributes
    }
}

struct NexusProjectEntity: IndexedEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Project")
    static var defaultQuery = NexusProjectQuery()

    let id: UUID
    let title: String
    let workspaceRootPath: String
    let updatedAt: Date

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: title),
            subtitle: workspaceRootPath.isEmpty ? nil : LocalizedStringResource(stringLiteral: workspaceRootPath),
            image: .init(systemName: "folder")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .folder)
        attributes.title = title
        attributes.displayName = title
        attributes.contentDescription = workspaceRootPath
        attributes.keywords = [title, workspaceRootPath].filter { $0.isEmpty == false }
        attributes.lastUsedDate = updatedAt
        attributes.contentCreationDate = updatedAt
        return attributes
    }
}

struct NexusConversationQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [NexusConversationEntity] {
        let entitiesByID = try await MainActor.run {
            Dictionary(uniqueKeysWithValues: try Self.snapshotEntities().map { ($0.id, $0) })
        }
        return identifiers.compactMap { entitiesByID[$0] }
    }

    func entities(matching string: String) async throws -> [NexusConversationEntity] {
        let query = NexusAppIntentSupport.normalizedQuery(string)
        return try await MainActor.run {
            let entities = try Self.snapshotEntities()
            guard query.isEmpty == false else {
                return Array(entities.prefix(12))
            }
            return NexusAppIntentSupport.rankConversations(entities, matching: query)
        }
    }

    func suggestedEntities() async throws -> [NexusConversationEntity] {
        try await MainActor.run {
            Array(try Self.snapshotEntities().prefix(12))
        }
    }

    func allEntities() async throws -> [NexusConversationEntity] {
        try await MainActor.run {
            try Self.snapshotEntities()
        }
    }

    @MainActor
    static func snapshotEntities() throws -> [NexusConversationEntity] {
        let context = PersistenceController.sharedModelContainer.mainContext
        let conversations = try context.fetch(FetchDescriptor<Conversation>())
            .filter { $0.archived == false }
        let projects = try context.fetch(FetchDescriptor<Project>())
        let projectTitles = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0.title) })

        return conversations
            .sorted { lhs, rhs in
                if lhs.pinned != rhs.pinned {
                    return lhs.pinned && !rhs.pinned
                }
                return lhs.updatedAt > rhs.updatedAt
            }
            .map {
                NexusConversationEntity(
                    id: $0.id,
                    title: $0.title,
                    projectTitle: $0.projectID.flatMap { projectTitles[$0] },
                    updatedAt: $0.updatedAt,
                    primaryBranchID: $0.primaryBranchID,
                    isPinned: $0.pinned
                )
            }
    }
}

struct NexusProjectQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [NexusProjectEntity] {
        let entitiesByID = try await MainActor.run {
            Dictionary(uniqueKeysWithValues: try Self.snapshotEntities().map { ($0.id, $0) })
        }
        return identifiers.compactMap { entitiesByID[$0] }
    }

    func entities(matching string: String) async throws -> [NexusProjectEntity] {
        let query = NexusAppIntentSupport.normalizedQuery(string)
        return try await MainActor.run {
            let entities = try Self.snapshotEntities()
            guard query.isEmpty == false else {
                return Array(entities.prefix(12))
            }
            return NexusAppIntentSupport.rankProjects(entities, matching: query)
        }
    }

    func suggestedEntities() async throws -> [NexusProjectEntity] {
        try await MainActor.run {
            Array(try Self.snapshotEntities().prefix(12))
        }
    }

    func allEntities() async throws -> [NexusProjectEntity] {
        try await MainActor.run {
            try Self.snapshotEntities()
        }
    }

    @MainActor
    static func snapshotEntities() throws -> [NexusProjectEntity] {
        let context = PersistenceController.sharedModelContainer.mainContext
        return try context.fetch(FetchDescriptor<Project>())
            .filter { $0.archived == false }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .map {
                NexusProjectEntity(
                    id: $0.id,
                    title: $0.title,
                    workspaceRootPath: $0.workspaceRootPath,
                    updatedAt: $0.updatedAt
                )
            }
    }
}

enum NexusIntentError: LocalizedError {
    case branchUnavailable(UUID)
    case conversationNotFound(UUID)
    case emptyProjectTitle
    case noConversationsAvailable
    case noMatchingConversation(String)
    case noMatchingProject(String)
    case noProjectsAvailable
    case projectNotFound(UUID)

    var errorDescription: String? {
        switch self {
        case .branchUnavailable(let id):
            return "Conversation \(id.uuidString) has no branch available to open."
        case .conversationNotFound(let id):
            return "Conversation not found: \(id.uuidString)"
        case .emptyProjectTitle:
            return "Project title cannot be empty."
        case .noConversationsAvailable:
            return "There are no conversations available."
        case .noMatchingConversation(let query):
            return "No conversation matched “\(query)”."
        case .noMatchingProject(let query):
            return "No project matched “\(query)”."
        case .noProjectsAvailable:
            return "There are no projects available."
        case .projectNotFound(let id):
            return "Project not found: \(id.uuidString)"
        }
    }
}

enum NexusAppIntentSupport {
    nonisolated static func normalizedQuery(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func rankConversations(_ entities: [NexusConversationEntity], matching query: String) -> [NexusConversationEntity] {
        entities
            .map { entity in
                (entity: entity, score: score(for: entity, query: query))
            }
            .filter { $0.score > 0 }
            .sorted {
                if $0.score != $1.score {
                    return $0.score > $1.score
                }
                return $0.entity.updatedAt > $1.entity.updatedAt
            }
            .map(\.entity)
    }

    nonisolated static func rankProjects(_ entities: [NexusProjectEntity], matching query: String) -> [NexusProjectEntity] {
        entities
            .map { entity in
                (entity: entity, score: score(for: entity, query: query))
            }
            .filter { $0.score > 0 }
            .sorted {
                if $0.score != $1.score {
                    return $0.score > $1.score
                }
                return $0.entity.updatedAt > $1.entity.updatedAt
            }
            .map(\.entity)
    }

    @MainActor
    static func conversationEntity(id: UUID) throws -> NexusConversationEntity {
        guard let entity = try NexusConversationQuery.snapshotEntities().first(where: { $0.id == id }) else {
            throw NexusIntentError.conversationNotFound(id)
        }
        return entity
    }

    @MainActor
    static func projectEntity(id: UUID) throws -> NexusProjectEntity {
        guard let entity = try NexusProjectQuery.snapshotEntities().first(where: { $0.id == id }) else {
            throw NexusIntentError.projectNotFound(id)
        }
        return entity
    }

    @MainActor
    static func latestConversationEntity() throws -> NexusConversationEntity {
        guard let entity = try NexusConversationQuery.snapshotEntities().first else {
            throw NexusIntentError.noConversationsAvailable
        }
        return entity
    }

    @MainActor
    static func latestProjectEntity() throws -> NexusProjectEntity {
        guard let entity = try NexusProjectQuery.snapshotEntities().first else {
            throw NexusIntentError.noProjectsAvailable
        }
        return entity
    }

    @MainActor
    static func latestConversationEntity(projectID: UUID) throws -> NexusConversationEntity {
        let entity = try NexusConversationQuery.snapshotEntities()
            .first { conversation in
                guard let conversationRecord = try? fetchConversation(id: conversation.id) else {
                    return false
                }
                return conversationRecord.projectID == projectID
            }
        guard let entity else {
            throw NexusIntentError.noMatchingConversation(projectID.uuidString)
        }
        return entity
    }

    @MainActor
    static func bestMatchingConversationEntity(query: String) throws -> NexusConversationEntity {
        let normalized = normalizedQuery(query)
        let matches = rankConversations(try NexusConversationQuery.snapshotEntities(), matching: normalized)
        guard let entity = matches.first else {
            throw NexusIntentError.noMatchingConversation(normalized)
        }
        return entity
    }

    @MainActor
    static func bestMatchingProjectEntity(query: String) throws -> NexusProjectEntity {
        let normalized = normalizedQuery(query)
        let matches = rankProjects(try NexusProjectQuery.snapshotEntities(), matching: normalized)
        guard let entity = matches.first else {
            throw NexusIntentError.noMatchingProject(normalized)
        }
        return entity
    }

    @MainActor
    static func route(forConversationID id: UUID) throws -> ConversationRoute {
        let conversation = try fetchConversation(id: id)
        guard let branchID = try preferredBranchID(for: conversation) else {
            throw NexusIntentError.branchUnavailable(id)
        }

        return ConversationRoute(
            conversationID: conversation.id,
            branchID: branchID,
            turnID: nil,
            scrollAnchor: nil
        )
    }

    @MainActor
    static func fetchConversation(id: UUID) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        guard let conversation = try PersistenceController.sharedModelContainer.mainContext.fetch(descriptor).first else {
            throw NexusIntentError.conversationNotFound(id)
        }
        return conversation
    }

    @MainActor
    static func fetchProject(id: UUID) throws -> Project {
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        guard let project = try PersistenceController.sharedModelContainer.mainContext.fetch(descriptor).first else {
            throw NexusIntentError.projectNotFound(id)
        }
        return project
    }

    @MainActor
    private static func preferredBranchID(for conversation: Conversation) throws -> UUID? {
        if let primaryBranchID = conversation.primaryBranchID {
            return primaryBranchID
        }

        let conversationID = conversation.id
        let descriptor = FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID })
        let branches = try PersistenceController.sharedModelContainer.mainContext.fetch(descriptor)

        if let primary = branches.first(where: \.isPrimary) {
            return primary.id
        }

        return branches
            .sorted { $0.updatedAt > $1.updatedAt }
            .first?
            .id
    }

    nonisolated private static func score(for entity: NexusConversationEntity, query: String) -> Int {
        let normalizedTitle = entity.title.lowercased()
        let normalizedProject = entity.projectTitle?.lowercased() ?? ""
        let normalizedQuery = query.lowercased()

        if normalizedTitle == normalizedQuery {
            return 600
        }
        if normalizedTitle.hasPrefix(normalizedQuery) {
            return 450
        }
        if normalizedTitle.contains(normalizedQuery) {
            return 300
        }
        if normalizedProject == normalizedQuery {
            return 220
        }
        if normalizedProject.contains(normalizedQuery) {
            return 180
        }
        if entity.id.uuidString.lowercased().hasPrefix(normalizedQuery) {
            return 90
        }
        return 0
    }

    nonisolated private static func score(for entity: NexusProjectEntity, query: String) -> Int {
        let normalizedTitle = entity.title.lowercased()
        let normalizedPath = entity.workspaceRootPath.lowercased()
        let normalizedQuery = query.lowercased()

        if normalizedTitle == normalizedQuery {
            return 600
        }
        if normalizedTitle.hasPrefix(normalizedQuery) {
            return 450
        }
        if normalizedTitle.contains(normalizedQuery) {
            return 300
        }
        if normalizedPath.contains(normalizedQuery) {
            return 180
        }
        if entity.id.uuidString.lowercased().hasPrefix(normalizedQuery) {
            return 90
        }
        return 0
    }
}
