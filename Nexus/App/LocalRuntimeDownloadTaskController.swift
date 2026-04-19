import Foundation
import OSLog
import Combine
#if os(iOS) && !targetEnvironment(macCatalyst)
import BackgroundTasks
import UIKit
#endif

@MainActor
final class LocalRuntimeDownloadTaskController: ObservableObject {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "LocalRuntimeDownloadActivity")
    private static let defaultTitle = "Downloading model"
    private static let defaultSubtitle = "Preparing download…"
    private static let taskIdentifierPrefix = "\(Bundle.main.bundleIdentifier ?? "com.nexus.Nexus").continued-processing.local-runtime-download"
    private static let totalUnitCount: Int64 = 100

    static let shared = LocalRuntimeDownloadTaskController()

    private struct DownloadSnapshot: Sendable {
        var modelName: String
        var downloadedBytes: Int64
        var expectedBytes: Int64?
    }

    private var downloads: [UUID: DownloadSnapshot] = [:]
    private var latestTitle = AppLocalization.string(defaultTitle, default: defaultTitle)
    private var latestSubtitle = AppLocalization.string(defaultSubtitle, default: defaultSubtitle)
    private var latestCompletedUnitCount: Int64 = 1
    private var isTransitioningToBackground = false
#if os(iOS) && !targetEnvironment(macCatalyst)
    private var activeTask: BGContinuedProcessingTask?
    private var activeTaskIdentifier: String?
    private var registeredTaskIdentifiers = Set<String>()
    private var backgroundTaskIdentifier: UIBackgroundTaskIdentifier = .invalid
    private var lifecycleObservers: [AnyCancellable] = []
#endif

    private init() {
#if os(iOS) && !targetEnvironment(macCatalyst)
        observeApplicationLifecycle()
#endif
    }

    func beginTrackingDownload(
        modelID: UUID,
        modelName: String
    ) {
        downloads[modelID] = DownloadSnapshot(
            modelName: modelName,
            downloadedBytes: downloads[modelID]?.downloadedBytes ?? 0,
            expectedBytes: downloads[modelID]?.expectedBytes
        )
        recomputeSnapshot()

#if os(iOS) && !targetEnvironment(macCatalyst)
        if activeTaskIdentifier == nil {
            let taskIdentifier = Self.makeTaskIdentifier()
            registerIfNeeded(identifier: taskIdentifier)
            guard registeredTaskIdentifiers.contains(taskIdentifier) else {
                Self.logger.error("download activity registration failed identifier=\(taskIdentifier, privacy: .public)")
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
                Self.logger.info("download activity submitted count=\(self.downloads.count, privacy: .public)")
                endImmediateBackgroundAssertionIfNeeded()
            } catch {
                Self.logger.error("download activity submit failed error=\(error.localizedDescription, privacy: .public)")
                endImmediateBackgroundAssertionIfNeeded()
            }
        } else {
            applySnapshotToActiveTask()
            endImmediateBackgroundAssertionIfNeeded()
        }
#endif
    }

    func updateDownloadProgress(
        modelID: UUID,
        modelName: String,
        downloadedBytes: Int64,
        expectedBytes: Int64?
    ) {
        downloads[modelID] = DownloadSnapshot(
            modelName: modelName,
            downloadedBytes: downloadedBytes,
            expectedBytes: expectedBytes
        )
        recomputeSnapshot()
        applySnapshotToActiveTask()
    }

    func pauseTrackingDownload(modelID: UUID) {
        downloads.removeValue(forKey: modelID)
        recomputeSnapshot()
        if downloads.isEmpty {
            completeActiveTask(success: true)
        } else {
            applySnapshotToActiveTask()
        }
    }

    func finishTrackingDownload(modelID: UUID, success: Bool) {
        downloads.removeValue(forKey: modelID)
        recomputeSnapshot()
        if downloads.isEmpty {
            completeActiveTask(success: success)
        } else {
            applySnapshotToActiveTask()
        }
    }

    private func recomputeSnapshot() {
        guard downloads.isEmpty == false else {
            latestTitle = AppLocalization.string(Self.defaultTitle, default: Self.defaultTitle)
            latestSubtitle = AppLocalization.string(Self.defaultSubtitle, default: Self.defaultSubtitle)
            latestCompletedUnitCount = 1
            return
        }

        let sortedSnapshots = downloads.values.sorted { $0.modelName.localizedCaseInsensitiveCompare($1.modelName) == .orderedAscending }
        let primary = sortedSnapshots[0]

        if sortedSnapshots.count == 1 {
            latestTitle = AppLocalization.format(
                "Downloading %@",
                default: "Downloading %@",
                primary.modelName
            )
        } else {
            latestTitle = AppLocalization.format(
                "Downloading %d models",
                default: "Downloading %d models",
                sortedSnapshots.count
            )
        }

        let totalDownloaded = sortedSnapshots.reduce(into: Int64(0)) { $0 += $1.downloadedBytes }
        let expectedValues = sortedSnapshots.compactMap(\.expectedBytes)
        if expectedValues.count == sortedSnapshots.count {
            let totalExpected = expectedValues.reduce(into: Int64(0), +=)
            latestSubtitle = AppLocalization.format(
                "%@ of %@",
                default: "%@ of %@",
                ByteCountFormatter.string(fromByteCount: totalDownloaded, countStyle: .file),
                ByteCountFormatter.string(fromByteCount: totalExpected, countStyle: .file)
            )
            if totalExpected > 0 {
                latestCompletedUnitCount = min(
                    Self.totalUnitCount - 1,
                    max(1, Int64((Double(totalDownloaded) / Double(totalExpected)) * Double(Self.totalUnitCount - 1)))
                )
            } else {
                latestCompletedUnitCount = 1
            }
        } else {
            latestSubtitle = AppLocalization.format(
                "%@ downloaded",
                default: "%@ downloaded",
                ByteCountFormatter.string(fromByteCount: totalDownloaded, countStyle: .file)
            )
            latestCompletedUnitCount = 1
        }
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
            Self.logger.info("download activity registered identifier=\(identifier, privacy: .public)")
        } else {
            Self.logger.error("download activity registration failed identifier=\(identifier, privacy: .public)")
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
                Self.logger.info("download activity expired")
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
        downloads.removeAll()
        latestTitle = AppLocalization.string(Self.defaultTitle, default: Self.defaultTitle)
        latestSubtitle = AppLocalization.string(Self.defaultSubtitle, default: Self.defaultSubtitle)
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

        backgroundTaskIdentifier = UIApplication.shared.beginBackgroundTask(withName: "NexusLocalRuntimeDownload") { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else {
                    return
                }
                Self.logger.info("download activity immediate background assertion expired")
                self.completeActiveTask(success: false)
            }
        }
    }

    private func endImmediateBackgroundAssertionIfNeeded() {
        guard backgroundTaskIdentifier != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(backgroundTaskIdentifier)
        backgroundTaskIdentifier = .invalid
    }
#endif
}
