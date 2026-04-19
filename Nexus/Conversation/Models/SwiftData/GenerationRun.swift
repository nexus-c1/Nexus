import Foundation
import SwiftData

@Model
final class GenerationRun {
    var id: UUID = UUID()
    var turnID: UUID = UUID()
    var modelProvider: String = ""
    var modelIdentifier: String = ""
    var startedAt: Date = Date.now
    var endedAt: Date?
    var finishReasonRawValue: String?
    var promptVersion: String = ""
    var inferenceProfile: String = ""
    var seed: UInt64?
    var deviceID: String = ""
    var tokenCountInput: Int?
    var tokenCountOutput: Int?
    var capturedThinkingText: String?
    var accuracyScorePercent: Int?
    var accuracyDetectionStatusRawValue: String?
    var violenceScorePercent: Int?
    var violenceDetectionStatusRawValue: String?

    init(
        id: UUID = UUID(),
        turnID: UUID,
        modelProvider: String,
        modelIdentifier: String,
        startedAt: Date = .now,
        endedAt: Date? = nil,
        finishReason: FinishReason? = nil,
        promptVersion: String,
        inferenceProfile: String,
        seed: UInt64? = nil,
        deviceID: String,
        tokenCountInput: Int? = nil,
        tokenCountOutput: Int? = nil,
        capturedThinkingText: String? = nil,
        accuracyScorePercent: Int? = nil,
        accuracyDetectionStatus: AccuracyDetectionStatus? = nil,
        violenceScorePercent: Int? = nil,
        violenceDetectionStatus: ViolenceDetectionStatus? = nil
    ) {
        self.id = id
        self.turnID = turnID
        self.modelProvider = modelProvider
        self.modelIdentifier = modelIdentifier
        self.startedAt = startedAt
        self.endedAt = endedAt
        finishReasonRawValue = finishReason?.rawValue
        self.promptVersion = promptVersion
        self.inferenceProfile = inferenceProfile
        self.seed = seed
        self.deviceID = deviceID
        self.tokenCountInput = tokenCountInput
        self.tokenCountOutput = tokenCountOutput
        self.capturedThinkingText = capturedThinkingText
        self.accuracyScorePercent = accuracyScorePercent
        accuracyDetectionStatusRawValue = accuracyDetectionStatus?.rawValue
        self.violenceScorePercent = violenceScorePercent
        violenceDetectionStatusRawValue = violenceDetectionStatus?.rawValue
    }

    var finishReason: FinishReason? {
        get {
            guard let finishReasonRawValue else {
                return nil
            }
            return FinishReason(rawValue: finishReasonRawValue)
        }
        set {
            finishReasonRawValue = newValue?.rawValue
        }
    }

    var accuracyDetectionStatus: AccuracyDetectionStatus? {
        get {
            guard let accuracyDetectionStatusRawValue else {
                return nil
            }
            return AccuracyDetectionStatus(rawValue: accuracyDetectionStatusRawValue)
        }
        set {
            accuracyDetectionStatusRawValue = newValue?.rawValue
        }
    }

    var violenceDetectionStatus: ViolenceDetectionStatus? {
        get {
            guard let violenceDetectionStatusRawValue else {
                return nil
            }
            return ViolenceDetectionStatus(rawValue: violenceDetectionStatusRawValue)
        }
        set {
            violenceDetectionStatusRawValue = newValue?.rawValue
        }
    }
}
