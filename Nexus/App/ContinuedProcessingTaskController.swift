import Foundation
import OSLog
import SwiftUI
import Combine
#if os(iOS) && !targetEnvironment(macCatalyst)
import BackgroundTasks
import UIKit
#endif

struct ContinuedProcessingContext: Equatable, Sendable {
    let conversationID: UUID
    let branchID: UUID
}

@MainActor
final class ContinuedProcessingTaskController: ObservableObject {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "ContinuedProcessing")
    private static let defaultTitle = "Generating a response"
    private static let preparingSubtitle = "Preparing reply…"
    private static let thinkingSubtitle = "Thinking through the response…"
    private static let streamingSubtitle = "Streaming the reply…"
    private static let taskIdentifierPrefix = "\(Bundle.main.bundleIdentifier ?? "com.nexus.Nexus").continued-processing.ai-stream"
    private static let totalUnitCount: Int64 = 100

    @Published private(set) var activeContext: ContinuedProcessingContext?

    private var latestTitle = AppLocalization.string(defaultTitle, default: defaultTitle)
    private var latestSubtitle = AppLocalization.string(preparingSubtitle, default: preparingSubtitle)
    private var latestCompletedUnitCount: Int64 = 1
    private var expirationHandler: (@MainActor @Sendable () -> Void)?
    private var isTransitioningToBackground = false
    private let notificationService = ConversationCompletionNotificationService()
#if os(iOS) && !targetEnvironment(macCatalyst)
    private var activeTask: BGContinuedProcessingTask?
    private var activeTaskIdentifier: String?
    private var registeredTaskIdentifiers = Set<String>()
    private var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid
    private var lifecycleObservers: [AnyCancellable] = []
#endif

    init() {
#if os(iOS) && !targetEnvironment(macCatalyst)
        observeApplicationLifecycle()
#endif
    }

    func beginStreamingProtection(
        conversationID: UUID,
        branchID: UUID,
        onExpiration: @escaping @MainActor @Sendable () -> Void
    ) {
        let context = ContinuedProcessingContext(conversationID: conversationID, branchID: branchID)
        activeContext = context
        expirationHandler = onExpiration
        latestTitle = AppLocalization.string(Self.defaultTitle, default: Self.defaultTitle)
        latestSubtitle = AppLocalization.string(Self.preparingSubtitle, default: Self.preparingSubtitle)
        latestCompletedUnitCount = 1
        isTransitioningToBackground = false
        Task { @MainActor in
            await notificationService.prepareAuthorizationIfNeeded()
        }

#if os(iOS) && !targetEnvironment(macCatalyst)
        beginImmediateBackgroundAssertionIfNeeded()
#endif

#if os(iOS) && !targetEnvironment(macCatalyst)
        let taskIdentifier = Self.makeTaskIdentifier()
        registerIfNeeded(identifier: taskIdentifier)
        guard registeredTaskIdentifiers.contains(taskIdentifier) else {
            Self.logger.error("continued processing registration failed identifier=\(taskIdentifier, privacy: .public)")
            clearActiveState()
            return
        }
        activeTaskIdentifier = taskIdentifier

        let request = BGContinuedProcessingTaskRequest(
            identifier: taskIdentifier,
            title: latestTitle,
            subtitle: latestSubtitle
        )
        request.strategy = .queue

        do {
            try BGTaskScheduler.shared.submit(request)
            Self.logger.info("continued processing submitted conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public)")
        } catch {
            Self.logger.error("continued processing submit failed conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            clearActiveState()
        }
#endif
    }

    func updateStreamingProgress(
        conversationID: UUID,
        branchID: UUID,
        receivedCharacterCount: Int,
        thinkingCharacterCount: Int,
        hasAssistantText: Bool
    ) {
        guard activeContext == ContinuedProcessingContext(conversationID: conversationID, branchID: branchID) else {
            return
        }

        let workUnits = max(receivedCharacterCount + thinkingCharacterCount, hasAssistantText ? 32 : 8)
        latestCompletedUnitCount = min(Self.totalUnitCount - 1, Int64(max(1, workUnits / 24)))
        latestSubtitle = hasAssistantText
            ? AppLocalization.string(Self.streamingSubtitle, default: Self.streamingSubtitle)
            : AppLocalization.string(Self.thinkingSubtitle, default: Self.thinkingSubtitle)
        applySnapshotToActiveTask()
    }

    func finishStreamingProtection(
        conversationID: UUID,
        branchID: UUID,
        success: Bool,
        conversationTitle: String? = nil,
        replyMarkdown: String? = nil
    ) {
        let requestedContext = ContinuedProcessingContext(conversationID: conversationID, branchID: branchID)
        let hasMatchingActiveContext = activeContext == requestedContext

        Self.logger.info(
            "finish streaming protection conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) success=\(success, privacy: .public) activeContextMatches=\(hasMatchingActiveContext, privacy: .public) titlePresent=\((conversationTitle?.isEmpty == false), privacy: .public) replyLength=\(replyMarkdown?.count ?? 0, privacy: .public)"
        )

        if success,
           let conversationTitle,
           let replyMarkdown,
           replyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            Task { @MainActor in
                await notificationService.notifyIfNeeded(
                    conversationID: conversationID,
                    branchID: branchID,
                    title: conversationTitle,
                    markdownReply: replyMarkdown
                )
                if hasMatchingActiveContext {
                    completeActiveTask(success: true)
                }
            }
            if hasMatchingActiveContext {
                return
            }
        }

        if success {
            Self.logger.info(
                "continued processing completed without notification payload conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) titlePresent=\((conversationTitle?.isEmpty == false), privacy: .public) replyLength=\(replyMarkdown?.count ?? 0, privacy: .public)"
            )
        }

        guard hasMatchingActiveContext else {
            Self.logger.info(
                "finish streaming protection skipped completion because active context no longer matched conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public)"
            )
            return
        }

        completeActiveTask(success: success)
    }

    func shouldPreserveActiveGenerationDuringTeardown(
        conversationID: UUID,
        branchID: UUID?,
        scenePhase: ScenePhase
    ) -> Bool {
        guard let activeContext else {
            return false
        }
        guard activeContext.conversationID == conversationID && activeContext.branchID == branchID else {
            return false
        }
#if os(macOS)
        return true
#else
#if os(iOS) && !targetEnvironment(macCatalyst)
        if isTransitioningToBackground {
            return true
        }
#endif
        return scenePhase != .active
#endif
    }

    func isStreaming(
        conversationID: UUID,
        branchID: UUID? = nil
    ) -> Bool {
        guard let activeContext,
              activeContext.conversationID == conversationID else {
            return false
        }
        guard let branchID else {
            return true
        }
        return activeContext.branchID == branchID
    }

    private static func makeTaskIdentifier() -> String {
        "\(taskIdentifierPrefix).\(UUID().uuidString.lowercased())"
    }

    private func registerIfNeeded(identifier: String) {
#if os(iOS) && !targetEnvironment(macCatalyst)
        guard registeredTaskIdentifiers.contains(identifier) == false else {
            return
        }

        let didRegister = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { [weak self] task in
            Task { @MainActor in
                self?.handleTaskLaunch(task)
            }
        }

        if didRegister {
            registeredTaskIdentifiers.insert(identifier)
            Self.logger.info("continued processing registered identifier=\(identifier, privacy: .public)")
        } else {
            Self.logger.error("continued processing registration failed identifier=\(identifier, privacy: .public)")
        }
#endif
    }

#if os(iOS) && !targetEnvironment(macCatalyst)
    private func handleTaskLaunch(_ task: BGTask) {
        guard let task = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: false)
            return
        }

        activeTask = task
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                guard let self else {
                    return
                }
                Self.logger.info("continued processing expired")
                self.expirationHandler?()
                self.completeActiveTask(success: false)
            }
        }
        applySnapshot(to: task)
    }
#endif

    private func applySnapshotToActiveTask() {
#if os(iOS) && !targetEnvironment(macCatalyst)
        guard let activeTask else {
            return
        }
        applySnapshot(to: activeTask)
#endif
    }

#if os(iOS) && !targetEnvironment(macCatalyst)
    private func applySnapshot(to task: BGContinuedProcessingTask) {
        task.progress.totalUnitCount = Self.totalUnitCount
        task.progress.completedUnitCount = min(latestCompletedUnitCount, Self.totalUnitCount - 1)
        task.updateTitle(latestTitle, subtitle: latestSubtitle)
    }
#endif

    private func completeActiveTask(success: Bool) {
#if os(iOS) && !targetEnvironment(macCatalyst)
        if let activeTask {
            if success {
                activeTask.progress.totalUnitCount = Self.totalUnitCount
                activeTask.progress.completedUnitCount = Self.totalUnitCount
            }
            activeTask.setTaskCompleted(success: success)
            self.activeTask = nil
        }
        endImmediateBackgroundAssertionIfNeeded()
#endif
        clearActiveState()
    }

    private func clearActiveState() {
        activeContext = nil
        expirationHandler = nil
        latestTitle = AppLocalization.string(Self.defaultTitle, default: Self.defaultTitle)
        latestSubtitle = AppLocalization.string(Self.preparingSubtitle, default: Self.preparingSubtitle)
        latestCompletedUnitCount = 1
        isTransitioningToBackground = false
#if os(iOS) && !targetEnvironment(macCatalyst)
        activeTaskIdentifier = nil
#endif
    }

#if os(iOS) && !targetEnvironment(macCatalyst)
    private func observeApplicationLifecycle() {
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.publisher(for: UIApplication.willResignActiveNotification)
                .sink { [weak self] _ in
                    self?.isTransitioningToBackground = true
                },
            center.publisher(for: UIApplication.didEnterBackgroundNotification)
                .sink { [weak self] _ in
                    self?.isTransitioningToBackground = true
                },
            center.publisher(for: UIApplication.willEnterForegroundNotification)
                .sink { [weak self] _ in
                    self?.isTransitioningToBackground = false
                },
            center.publisher(for: UIApplication.didBecomeActiveNotification)
                .sink { [weak self] _ in
                    self?.isTransitioningToBackground = false
                }
        ]
    }

    private func beginImmediateBackgroundAssertionIfNeeded() {
        guard backgroundTaskIdentifier == .invalid else {
            return
        }

        backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask(withName: "NexusAIStreaming") { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }
                Self.logger.info("immediate background assertion expired")
                self.expirationHandler?()
                self.completeActiveTask(success: false)
            }
        }

        if backgroundTaskIdentifier == .invalid {
            Self.logger.error("failed to acquire immediate background assertion")
        } else {
            Self.logger.info("immediate background assertion acquired")
        }
    }

    private func endImmediateBackgroundAssertionIfNeeded() {
        guard backgroundTaskIdentifier != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
        backgroundTaskIdentifier = .invalid
        Self.logger.info("immediate background assertion ended")
    }
#endif
}
