import Foundation
import Combine

@MainActor
final class AppSetupStateStore: ObservableObject {
    enum Step: Int, CaseIterable, Identifiable {
        case welcome = 0
        case policies = 1
        case providerSource = 2
        case providerDetails = 3
        case assistantName = 4
        case userName = 5
        case sync = 6
        case behavior = 7
        case discover = 8
        case finish = 9

        var id: Int { rawValue }
    }

    static let isCompletedKey = "app-setup.completed"
    static let currentStepKey = "app-setup.current-step"
    static let policiesAcceptedKey = "app-setup.policies-accepted"
    static let providerSourceSelectedKey = "app-setup.provider-source-selected"
    static let debugUnlockedKey = "app-debug.unlocked"
    static let stepSchemaVersionKey = "app-setup.step-schema-version"
    static let currentStepSchemaVersion = 2

    @Published var isCompleted: Bool
    @Published var currentStep: Step
    @Published var policiesAccepted: Bool
    @Published var providerSourceSelected: Bool
    @Published var debugUnlocked: Bool

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrateStoredStepIfNeeded(defaults: defaults)
        isCompleted = defaults.bool(forKey: Self.isCompletedKey)
        currentStep = Step(rawValue: defaults.object(forKey: Self.currentStepKey) as? Int ?? Step.welcome.rawValue) ?? .welcome
        policiesAccepted = defaults.bool(forKey: Self.policiesAcceptedKey)
        providerSourceSelected = defaults.bool(forKey: Self.providerSourceSelectedKey)
        debugUnlocked = defaults.bool(forKey: Self.debugUnlockedKey)

        if isCompleted {
            currentStep = .finish
        }
    }

    var canMoveBackward: Bool {
        currentStep != .welcome
    }

    func moveToNextStep() {
        guard let nextStep = Step(rawValue: currentStep.rawValue + 1) else {
            return
        }
        setCurrentStep(nextStep)
    }

    func moveToPreviousStep() {
        guard let previousStep = Step(rawValue: currentStep.rawValue - 1) else {
            return
        }
        setCurrentStep(previousStep)
    }

    func setPoliciesAccepted(_ accepted: Bool) {
        policiesAccepted = accepted
        defaults.set(accepted, forKey: Self.policiesAcceptedKey)
    }

    func setProviderSourceSelected(_ selected: Bool) {
        providerSourceSelected = selected
        defaults.set(selected, forKey: Self.providerSourceSelectedKey)
    }

    func setCurrentStep(_ step: Step) {
        currentStep = step
        defaults.set(step.rawValue, forKey: Self.currentStepKey)
    }

    func completeSetup() {
        isCompleted = true
        currentStep = .finish
        defaults.set(true, forKey: Self.isCompletedKey)
        defaults.set(Step.finish.rawValue, forKey: Self.currentStepKey)
    }

    func restartSetup(clearDebugUnlock: Bool = false) {
        isCompleted = false
        currentStep = .welcome
        policiesAccepted = false
        providerSourceSelected = false
        defaults.set(false, forKey: Self.isCompletedKey)
        defaults.set(Step.welcome.rawValue, forKey: Self.currentStepKey)
        defaults.set(false, forKey: Self.policiesAcceptedKey)
        defaults.set(false, forKey: Self.providerSourceSelectedKey)

        if clearDebugUnlock {
            debugUnlocked = false
            defaults.set(false, forKey: Self.debugUnlockedKey)
        }
    }

    func unlockDebug() {
        guard debugUnlocked == false else {
            return
        }

        debugUnlocked = true
        defaults.set(true, forKey: Self.debugUnlockedKey)
    }

    func reloadFromDefaults() {
        Self.migrateStoredStepIfNeeded(defaults: defaults)
        isCompleted = defaults.bool(forKey: Self.isCompletedKey)
        currentStep = Step(rawValue: defaults.object(forKey: Self.currentStepKey) as? Int ?? Step.welcome.rawValue) ?? .welcome
        policiesAccepted = defaults.bool(forKey: Self.policiesAcceptedKey)
        providerSourceSelected = defaults.bool(forKey: Self.providerSourceSelectedKey)
        debugUnlocked = defaults.bool(forKey: Self.debugUnlockedKey)

        if isCompleted {
            currentStep = .finish
        }
    }

    private static func migrateStoredStepIfNeeded(defaults: UserDefaults) {
        let storedVersion = defaults.object(forKey: Self.stepSchemaVersionKey) as? Int ?? 1
        guard storedVersion < Self.currentStepSchemaVersion else {
            return
        }

        if let storedRawStep = defaults.object(forKey: Self.currentStepKey) as? Int, storedRawStep >= Step.assistantName.rawValue - 1 {
            defaults.set(storedRawStep + 1, forKey: Self.currentStepKey)
        }

        defaults.set(Self.currentStepSchemaVersion, forKey: Self.stepSchemaVersionKey)
    }
}
