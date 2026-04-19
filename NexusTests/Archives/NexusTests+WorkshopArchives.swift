import Foundation
import SwiftData
import Testing
@testable import Nexus

@MainActor
extension NexusTests {
    @Test func workshopPromptBaseURLNormalizationAddsSchemeAndStripsTrailingSlash() {
        let service = WorkshopPromptService()

        #expect(service.normalizedBaseURL("example.com/workshop/") == "https://example.com/workshop")
        #expect(service.normalizedBaseURL("ftp://example.com/bad") == WorkshopPromptService.defaultBaseURL)
    }

    @Test func workshopPromptPackageURLSanitizesComponents() throws {
        let service = WorkshopPromptService()
        let url = try service.packageURL(
            kind: .systemPrompt,
            name: "Starter",
            file: "nested/prompt.md",
            baseURL: "example.com/workshop"
        )

        #expect(url.absoluteString == "https://example.com/workshop/SystemPrompts/Starter/nested/prompt.md")
        #expect(throws: WorkshopPromptServiceError.self) {
            try service.packageURL(
                kind: .systemPrompt,
                name: "Starter",
                file: "../prompt.md",
                baseURL: "example.com/workshop"
            )
        }
    }

    @Test func workshopSkillBaseURLNormalizationAddsSchemeAndStripsTrailingSlash() {
        let service = WorkshopSkillService()

        #expect(service.normalizedBaseURL("skills.example.com/root/") == "https://skills.example.com/root")
        #expect(service.normalizedBaseURL("file:///tmp/root") == WorkshopPromptService.defaultBaseURL)
    }

    @Test func workshopSkillPackageURLSanitizesComponents() throws {
        let service = WorkshopSkillService()
        let url = try service.packageURL(
            name: "Assistant",
            file: "nested/skill.md",
            baseURL: "skills.example.com/root"
        )

        #expect(url.absoluteString == "https://skills.example.com/root/Skills/Assistant/nested/skill.md")
        #expect(throws: WorkshopSkillServiceError.self) {
            try service.packageURL(
                name: "Assistant",
                file: "../../skill.md",
                baseURL: "skills.example.com/root"
            )
        }
    }

    @Test func workshopPromptImportsLocalArchiveIntoPromptLibrary() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let service = WorkshopPromptService()
        let archiveURL = try writeArchiveToTemporaryFile(
            entries: [
                .init(path: "StarterPrompt/info.plist", data: try promptInfoPlistData(name: "Starter Prompt", entryPoint: "prompt.md", temperature: 0.4)),
                .init(path: "StarterPrompt/prompt.md", data: Data("You are a local imported prompt.".utf8))
            ],
            fileExtension: "zip"
        )
        defer {
            try? FileManager.default.removeItem(at: archiveURL)
        }

        let package = try service.importPackage(kind: .systemPrompt, from: archiveURL, modelContext: context)

        #expect(package.kind == .systemPrompt)
        #expect(package.name == "Starter Prompt")
        #expect(package.nickname == "Starter Prompt")
        #expect(package.promptText == "You are a local imported prompt.")
        #expect(package.defaultPromptText == "You are a local imported prompt.")
        #expect(package.suggestedTemperature == 0.4)
        #expect(package.packageIdentifier == WorkshopPromptService.packageIdentifier(for: .systemPrompt, name: "Starter Prompt"))
        #expect(package.installSource == .localArchive)
        #expect(package.sourceBaseURL.hasSuffix(".zip"))
    }

    @Test func workshopSkillImportsLocalArchiveIntoSkillLibrary() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let service = WorkshopSkillService()
        let archiveURL = try writeArchiveToTemporaryFile(
            entries: [
                .init(path: "HelperSkill/info.plist", data: try skillInfoPlistData(name: "Helper Skill", entryPoint: "skill.md")),
                .init(path: "HelperSkill/skill.md", data: Data("# Helper Skill\n\nUse the local import path.".utf8))
            ],
            fileExtension: "zip"
        )
        defer {
            try? FileManager.default.removeItem(at: archiveURL)
        }

        let package = try service.importPackage(from: archiveURL, modelContext: context)

        #expect(package.name == "Helper Skill")
        #expect(package.nickname == "Helper Skill")
        #expect(package.skillText.contains("local import path"))
        #expect(package.defaultSkillText.contains("local import path"))
        #expect(package.packageIdentifier == WorkshopSkillService.packageIdentifier(for: "Helper Skill"))
        #expect(package.enabled)
        #expect(package.installSource == .localArchive)
        #expect(package.sourceBaseURL.hasSuffix(".zip"))
    }

    @Test func gitHubRepositoryArchiveParserSupportsRootAndBranchURLs() throws {
        let parser = GitHubRepositoryArchiveParser()

        let rootReference = try parser.parse("https://github.com/example/skills-repo")
        #expect(rootReference.owner == "example")
        #expect(rootReference.repository == "skills-repo")
        #expect(rootReference.ref == nil)
        #expect(rootReference.archiveURL.absoluteString == "https://api.github.com/repos/example/skills-repo/zipball")

        let branchReference = try parser.parse("github.com/example/skills-repo/tree/feature/agent-skills")
        #expect(branchReference.ref == "feature/agent-skills")
        #expect(branchReference.archiveURL.absoluteString == "https://api.github.com/repos/example/skills-repo/zipball/feature/agent-skills")
    }

    @Test func gitHubRepositoryArchiveParserRejectsInvalidURLs() {
        let parser = GitHubRepositoryArchiveParser()

        #expect(throws: GitHubRepositoryArchiveError.self) {
            _ = try parser.parse("https://example.com/not-github")
        }
        #expect(throws: GitHubRepositoryArchiveError.self) {
            _ = try parser.parse("github.com/example")
        }
        #expect(throws: GitHubRepositoryArchiveError.self) {
            _ = try parser.parse("https://github.com/example/repo/issues/12")
        }
        #expect(throws: GitHubRepositoryArchiveError.self) {
            _ = try parser.parse("https://github.com/example/repo/releases/tag/v1")
        }
    }

    @Test func workshopPromptEditStateTracksEmptyDefaults() {
        let package = WorkshopPromptPackage(
            packageIdentifier: "systemPrompt::Blank",
            kindRawValue: WorkshopPromptKind.systemPrompt.rawValue,
            name: "Blank",
            nickname: "Blank",
            author: "",
            summaryText: "",
            version: "",
            sourceBaseURL: "https://example.com",
            defaultPromptText: "",
            promptText: "Edited"
        )

        #expect(package.hasEdits)
    }

    @Test func workshopSkillEditStateTracksEmptyDefaults() {
        let package = WorkshopSkillPackage(
            packageIdentifier: "skill::Blank",
            name: "Blank",
            nickname: "Blank",
            author: "",
            summaryText: "",
            version: "",
            sourceBaseURL: "https://example.com",
            defaultSkillText: "",
            skillText: "Edited",
            enabled: true
        )

        #expect(package.hasEdits)
    }

    @Test func workshopPromptPersistPreservesLocalEditsAndSelectedPromptState() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let service = WorkshopPromptService()
        let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()

        let initialPackage = try service.persist(
            detail: WorkshopPromptDetail(
                kind: .systemPrompt,
                listItem: .init(name: "Starter", author: "A", description: "First", nickname: "Starter", version: "1"),
                info: .init(name: "Starter", nickname: "Starter", author: "A", version: "1", shortDescription: "First", entryPoint: "prompt.md", suggestedTemperature: nil),
                promptText: "Default v1",
                sourceBaseURL: "https://example.com/workshop"
            ),
            modelContext: context
        )

        initialPackage.promptText = "Locally edited"
        initialPackage.updatedAt = .now
        settings.selectedSystemPromptPackageIdentifier = initialPackage.packageIdentifier
        settings.customSystemPrompt = initialPackage.promptText
        try context.save()

        let previousDownloadDate = initialPackage.downloadedAt

        let refreshedPackage = try service.persist(
            detail: WorkshopPromptDetail(
                kind: .systemPrompt,
                listItem: .init(name: "Starter", author: "A", description: "Updated", nickname: "Starter", version: "2"),
                info: .init(name: "Starter", nickname: "Starter", author: "A", version: "2", shortDescription: "Updated", entryPoint: "prompt.md", suggestedTemperature: nil),
                promptText: "Default v2",
                sourceBaseURL: "https://example.com/workshop"
            ),
            modelContext: context
        )

        #expect(refreshedPackage.defaultPromptText == "Default v2")
        #expect(refreshedPackage.promptText == "Locally edited")
        #expect(refreshedPackage.downloadedAt >= previousDownloadDate)
        #expect(settings.customSystemPrompt == "Locally edited")
    }

    @Test func workshopPromptPersistRefreshesSelectedPromptWhenPackageIsUnedited() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let service = WorkshopPromptService()
        let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()

        let package = try service.persist(
            detail: WorkshopPromptDetail(
                kind: .chatNamingPrompt,
                listItem: .init(name: "Title Helper", author: "A", description: "First", nickname: "Title Helper", version: "1"),
                info: .init(name: "Title Helper", nickname: "Title Helper", author: "A", version: "1", shortDescription: "First", entryPoint: "prompt.md", suggestedTemperature: nil),
                promptText: "Prompt v1",
                sourceBaseURL: "https://example.com/workshop"
            ),
            modelContext: context
        )

        settings.selectedChatNamingPromptPackageIdentifier = package.packageIdentifier
        settings.customChatNamingPrompt = package.promptText
        try context.save()

        let refreshedPackage = try service.persist(
            detail: WorkshopPromptDetail(
                kind: .chatNamingPrompt,
                listItem: .init(name: "Title Helper", author: "A", description: "Second", nickname: "Title Helper", version: "2"),
                info: .init(name: "Title Helper", nickname: "Title Helper", author: "A", version: "2", shortDescription: "Second", entryPoint: "prompt.md", suggestedTemperature: nil),
                promptText: "Prompt v2",
                sourceBaseURL: "https://example.com/workshop"
            ),
            modelContext: context
        )

        #expect(refreshedPackage.promptText == "Prompt v2")
        #expect(settings.customChatNamingPrompt == "Prompt v2")
    }

    @Test func workshopSkillPersistPreservesDisablementAndLocalEdits() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let service = WorkshopSkillService()

        let package = try service.persist(
            detail: WorkshopSkillDetail(
                listItem: .init(name: "Helper", author: "A", description: "First", nickname: "Helper", version: "1"),
                info: .init(name: "Helper", nickname: "Helper", author: "A", version: "1", shortDescription: "First", entryPoint: "skill.md"),
                skillText: "# Helper v1",
                sourceBaseURL: "https://example.com/workshop"
            ),
            modelContext: context
        )

        package.skillText = "# Local edit"
        package.enabled = false
        try context.save()
        let previousDownloadDate = package.downloadedAt

        let refreshedPackage = try service.persist(
            detail: WorkshopSkillDetail(
                listItem: .init(name: "Helper", author: "A", description: "Second", nickname: "Helper", version: "2"),
                info: .init(name: "Helper", nickname: "Helper", author: "A", version: "2", shortDescription: "Second", entryPoint: "skill.md"),
                skillText: "# Helper v2",
                sourceBaseURL: "https://example.com/workshop"
            ),
            modelContext: context
        )

        #expect(refreshedPackage.defaultSkillText == "# Helper v2")
        #expect(refreshedPackage.skillText == "# Local edit")
        #expect(refreshedPackage.enabled == false)
        #expect(refreshedPackage.downloadedAt >= previousDownloadDate)
    }
}
