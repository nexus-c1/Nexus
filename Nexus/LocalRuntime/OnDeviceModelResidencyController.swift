import Foundation
import SwiftData
import SwiftUI
import Combine

struct OnDeviceModelResidencySnapshot: Equatable {
    enum Stage: Equatable {
        case unloaded
        case loading
        case loaded
        case generating
        case unloading
        case failed
    }

    var stage: Stage = .unloaded
    var modelIdentifier: String?
    var modelDisplayName: String?
    var progress: Double?
    var estimatedRemaining: TimeInterval?
    var detail: String?
    var lastUpdatedAt: Date = .now

    var isLoading: Bool { stage == .loading }
    var isResident: Bool { stage == .loaded || stage == .generating }
}

@MainActor
final class OnDeviceModelResidencyController: ObservableObject {
    static let shared = OnDeviceModelResidencyController()

    @Published private(set) var snapshot = OnDeviceModelResidencySnapshot()

    private struct ModelSelection: Equatable {
        let identifier: String
        let displayName: String
        let filePath: String
    }

    private let postGenerationWarmInterval: TimeInterval = 180
    private let backgroundWarmInterval: TimeInterval = 45
    private let idleUnloadInterval: TimeInterval = 150
    private let defaultLoadEstimate: TimeInterval = 8

    private var visibleConversationIDs: Set<UUID> = []
    private var focusedConversationIDs: Set<UUID> = []
    private var draftConversationIDs: Set<UUID> = []
    private var generatingConversationIDs: Set<UUID> = []
    private var lastInteractionAtByConversationID: [UUID: Date] = [:]
    private var warmUntil: Date?
    private var currentScenePhase: ScenePhase = .active
    private var currentLoadTask: Task<Void, Never>?
    private var currentLoadTickerTask: Task<Void, Never>?
    private var currentLoadingPath: String?
    private var historicalLoadDurations: [String: TimeInterval] = [:]
    private var periodicEvaluationTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        SystemMemoryPressureMonitor.shared.$pressureLevel
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else {
                    return
                }
                Task { @MainActor in
                    self.evaluateResidencyIfPossible(reason: "memory-pressure")
                }
            }
            .store(in: &cancellables)

        periodicEvaluationTask = Task { @MainActor [weak self] in
            while Task.isCancelled == false {
                try? await Task.sleep(for: .seconds(10))
                guard let self, Task.isCancelled == false else {
                    return
                }
                self.evaluateResidencyIfPossible(reason: "periodic")
            }
        }
    }

    deinit {
        periodicEvaluationTask?.cancel()
        currentLoadTask?.cancel()
        currentLoadTickerTask?.cancel()
    }

    func conversationDidAppear(_ conversationID: UUID, modelContext: ModelContext) {
        visibleConversationIDs.insert(conversationID)
        noteInteraction(for: conversationID)
        evaluateResidency(modelContext: modelContext, reason: "conversation-appear")
    }

    func conversationDidDisappear(_ conversationID: UUID, modelContext: ModelContext) {
        visibleConversationIDs.remove(conversationID)
        focusedConversationIDs.remove(conversationID)
        draftConversationIDs.remove(conversationID)
        evaluateResidency(modelContext: modelContext, reason: "conversation-disappear")
    }

    func composerStateDidChange(
        conversationID: UUID,
        isFocused: Bool,
        hasDraftText: Bool,
        modelContext: ModelContext
    ) {
        if isFocused {
            focusedConversationIDs.insert(conversationID)
        } else {
            focusedConversationIDs.remove(conversationID)
        }

        if hasDraftText {
            draftConversationIDs.insert(conversationID)
        } else {
            draftConversationIDs.remove(conversationID)
        }

        if isFocused || hasDraftText {
            noteInteraction(for: conversationID)
        }
        evaluateResidency(modelContext: modelContext, reason: "composer")
    }

    func generationStateDidChange(conversationID: UUID, isGenerating: Bool, modelContext: ModelContext) {
        if isGenerating {
            generatingConversationIDs.insert(conversationID)
            noteInteraction(for: conversationID)
            warmUntil = Date().addingTimeInterval(postGenerationWarmInterval)
        } else {
            generatingConversationIDs.remove(conversationID)
            warmUntil = Date().addingTimeInterval(postGenerationWarmInterval)
        }
        evaluateResidency(modelContext: modelContext, reason: "generation")
    }

    func scenePhaseDidChange(_ scenePhase: ScenePhase, modelContext: ModelContext) {
        currentScenePhase = scenePhase
        if scenePhase != .active {
            warmUntil = Date().addingTimeInterval(backgroundWarmInterval)
        }
        evaluateResidency(modelContext: modelContext, reason: "scene-phase")
    }

    private func noteInteraction(for conversationID: UUID) {
        lastInteractionAtByConversationID[conversationID] = .now
    }

    private func evaluateResidencyIfPossible(reason: String) {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        evaluateResidency(modelContext: modelContext, reason: reason)
    }

    private func evaluateResidency(modelContext: ModelContext, reason: String) {
        let pressureLevel = SystemMemoryPressureMonitor.shared.pressureLevel
        let isGenerating = generatingConversationIDs.isEmpty == false

        guard let selection = currentAppleLocalModelSelection(modelContext: modelContext) else {
            if isGenerating == false {
                unloadCurrentModel(reason: "no-active-selection")
            }
            return
        }

        if pressureLevel == .critical, isGenerating == false {
            unloadCurrentModel(reason: "critical-pressure")
            return
        }

        if shouldKeepModelResident(for: selection, pressureLevel: pressureLevel, isGenerating: isGenerating) {
            preloadIfNeeded(selection: selection, isGenerating: isGenerating, reason: reason)
        } else {
            unloadCurrentModel(reason: "policy-\(reason)")
        }
    }

    private func shouldKeepModelResident(
        for selection: ModelSelection,
        pressureLevel: SystemMemoryPressureMonitor.PressureLevel,
        isGenerating: Bool
    ) -> Bool {
        if isGenerating {
            return true
        }

        if pressureLevel == .critical {
            return false
        }

        if currentScenePhase == .active {
            if visibleConversationIDs.isEmpty == false || focusedConversationIDs.isEmpty == false || draftConversationIDs.isEmpty == false {
                return true
            }
        }

        if let recentInteraction = lastInteractionAtByConversationID.values.max(),
           Date().timeIntervalSince(recentInteraction) < idleUnloadInterval {
            return true
        }

        if let warmUntil, warmUntil > .now {
            return true
        }

        return false
    }

    private func currentAppleLocalModelSelection(modelContext: ModelContext) -> ModelSelection? {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings(),
              settings.activeSource == .onDeviceModels else {
            return nil
        }

        let identifier = settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard identifier.isEmpty == false else {
            return nil
        }

        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
        let model = try? modelContext.fetch(descriptor).first(where: {
            $0.runtimeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(identifier) == .orderedSame
        })

        guard let model,
              let filePath = model.localFilePath?.trimmingCharacters(in: .whitespacesAndNewlines),
              filePath.isEmpty == false,
              FileManager.default.fileExists(atPath: filePath) else {
            return nil
        }

        return ModelSelection(
            identifier: identifier,
            displayName: model.displayName,
            filePath: filePath
        )
    }

    private func preloadIfNeeded(selection: ModelSelection, isGenerating: Bool, reason: String) {
        if snapshot.isResident,
           snapshot.modelIdentifier?.caseInsensitiveCompare(selection.identifier) == .orderedSame,
           currentLoadingPath == nil {
            snapshot.stage = isGenerating ? .generating : .loaded
            snapshot.modelDisplayName = selection.displayName
            snapshot.modelIdentifier = selection.identifier
            snapshot.detail = isGenerating ? AppLocalization.string("Generating with the model already in memory.", default: "Generating with the model already in memory.") : AppLocalization.string("Model is ready in memory.", default: "Model is ready in memory.")
            snapshot.lastUpdatedAt = .now
            return
        }

        if currentLoadingPath == selection.filePath {
            snapshot.stage = .loading
            snapshot.modelDisplayName = selection.displayName
            snapshot.modelIdentifier = selection.identifier
            snapshot.lastUpdatedAt = .now
            return
        }

        currentLoadTask?.cancel()
        currentLoadTickerTask?.cancel()
        currentLoadingPath = selection.filePath

        let expectedDuration = historicalLoadDurations[selection.filePath] ?? defaultLoadEstimate
        let startedAt = Date()
        snapshot = OnDeviceModelResidencySnapshot(
            stage: .loading,
            modelIdentifier: selection.identifier,
            modelDisplayName: selection.displayName,
            progress: 0.03,
            estimatedRemaining: expectedDuration,
            detail: AppLocalization.string("Checking the local model file…", default: "Checking the local model file…"),
            lastUpdatedAt: .now
        )

        currentLoadTickerTask = Task { @MainActor [weak self] in
            while Task.isCancelled == false {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, Task.isCancelled == false, self.currentLoadingPath == selection.filePath else {
                    return
                }
                let elapsed = Date().timeIntervalSince(startedAt)
                let progress = min(max(elapsed / max(expectedDuration, 1), 0.06), 0.94)
                self.snapshot.stage = .loading
                self.snapshot.modelIdentifier = selection.identifier
                self.snapshot.modelDisplayName = selection.displayName
                self.snapshot.progress = progress
                self.snapshot.estimatedRemaining = max(expectedDuration - elapsed, 0)
                self.snapshot.detail = self.loadingDetail(for: progress)
                self.snapshot.lastUpdatedAt = .now
            }
        }

        currentLoadTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }

            do {
                try await OnDeviceModelService.shared.preload(
                    modelIdentifier: selection.identifier,
                    modelFilePath: selection.filePath
                )

                let duration = Date().timeIntervalSince(startedAt)
                let prior = self.historicalLoadDurations[selection.filePath] ?? duration
                self.historicalLoadDurations[selection.filePath] = (prior * 0.65) + (duration * 0.35)
                self.currentLoadingPath = nil
                self.currentLoadTickerTask?.cancel()
                self.currentLoadTickerTask = nil
                self.snapshot = OnDeviceModelResidencySnapshot(
                    stage: isGenerating ? .generating : .loaded,
                    modelIdentifier: selection.identifier,
                    modelDisplayName: selection.displayName,
                    progress: 1,
                    estimatedRemaining: 0,
                    detail: isGenerating
                        ? AppLocalization.string("Model loaded and generating.", default: "Model loaded and generating.")
                        : AppLocalization.string("Model loaded and ready.", default: "Model loaded and ready."),
                    lastUpdatedAt: .now
                )
            } catch is CancellationError {
                self.currentLoadingPath = nil
            } catch {
                self.currentLoadingPath = nil
                self.currentLoadTickerTask?.cancel()
                self.currentLoadTickerTask = nil
                self.snapshot = OnDeviceModelResidencySnapshot(
                    stage: .failed,
                    modelIdentifier: selection.identifier,
                    modelDisplayName: selection.displayName,
                    progress: nil,
                    estimatedRemaining: nil,
                    detail: error.localizedDescription,
                    lastUpdatedAt: .now
                )
            }
        }
    }

    private func unloadCurrentModel(reason: String) {
        currentLoadTask?.cancel()
        currentLoadTask = nil
        currentLoadTickerTask?.cancel()
        currentLoadTickerTask = nil
        currentLoadingPath = nil

        guard snapshot.stage != .unloaded else {
            return
        }

        let previousModelIdentifier = snapshot.modelIdentifier
        let previousModelDisplayName = snapshot.modelDisplayName
        snapshot.stage = .unloading
        snapshot.detail = AppLocalization.string("Releasing the local model from memory…", default: "Releasing the local model from memory…")
        snapshot.lastUpdatedAt = .now

        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            await OnDeviceModelService.shared.unloadCurrentModel()
            self.snapshot = OnDeviceModelResidencySnapshot(
                stage: .unloaded,
                modelIdentifier: previousModelIdentifier,
                modelDisplayName: previousModelDisplayName,
                progress: nil,
                estimatedRemaining: nil,
                detail: AppLocalization.string("Model released from memory.", default: "Model released from memory."),
                lastUpdatedAt: .now
            )
        }
    }

    private func loadingDetail(for progress: Double) -> String {
        switch progress {
        case ..<0.2:
            AppLocalization.string("Checking the local model file…", default: "Checking the local model file…")
        case ..<0.55:
            AppLocalization.string("Preparing the runtime and opening model weights…", default: "Preparing the runtime and opening model weights…")
        case ..<0.85:
            AppLocalization.string("Mapping tensors into memory…", default: "Mapping tensors into memory…")
        default:
            AppLocalization.string("Finishing warmup and attaching the model…", default: "Finishing warmup and attaching the model…")
        }
    }
}
