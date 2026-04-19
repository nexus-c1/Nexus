import Foundation
import SwiftData

@Model
final class Project {
    var id: UUID = UUID()
    var title: String = ""
    var slug: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var archived: Bool = false
    var storageDomainRawValue: String = ProjectStorageDomain.localWorkspace.rawValue
    var workspaceFolderName: String = ""
    var workspaceRootPath: String = ""
    var summaryFileName: String = "summary.md"
    var memoryFileName: String = "memory.md"
    var allowsSystemMemoryContext: Bool = true

    init(
        id: UUID = UUID(),
        title: String,
        slug: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        archived: Bool = false,
        storageDomain: ProjectStorageDomain,
        workspaceFolderName: String,
        workspaceRootPath: String,
        summaryFileName: String = "summary.md",
        memoryFileName: String = "memory.md",
        allowsSystemMemoryContext: Bool = true
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archived = archived
        storageDomainRawValue = storageDomain.rawValue
        self.workspaceFolderName = workspaceFolderName
        self.workspaceRootPath = workspaceRootPath
        self.summaryFileName = summaryFileName
        self.memoryFileName = memoryFileName
        self.allowsSystemMemoryContext = allowsSystemMemoryContext
    }

    var storageDomain: ProjectStorageDomain {
        get { ProjectStorageDomain(rawValue: storageDomainRawValue) ?? .localWorkspace }
        set { storageDomainRawValue = newValue.rawValue }
    }
}
