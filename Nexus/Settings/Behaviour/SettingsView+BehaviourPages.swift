import SwiftUI
import SwiftData

struct AccuracyDetectionSettingsPage: View {
    let availableModels: [String]

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("Accuracy Detection", default: "Accuracy Detection")) {
                        ratingModelContent(for: settings)

                        Toggle(
                            AppLocalization.string("Show Accuracy Detection", default: "Show Accuracy Detection"),
                            isOn: boolBinding(settings, \.accuracyDetectionEnabled, default: false)
                        )

                        Text(AppLocalization.string("After each final assistant message, Nexus asks the active model for a 0%-100% confidence score and shows it under the bubble.", default: "After each final assistant message, Nexus asks the active model for a 0%-100% confidence score and shows it under the bubble."))

                        Toggle(
                            AppLocalization.string("Auto-Retry Low Accuracy", default: "Auto-Retry Low Accuracy"),
                            isOn: boolBinding(settings, \.accuracyAutoRetryEnabled, default: false)
                        )
                        .disabled((settings.accuracyDetectionEnabled ?? false) == false)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(AppLocalization.string("Retry Below", default: "Retry Below"))
                                Spacer()
                                Text("\(thresholdValue(settings))%")
                                    .foregroundStyle(.secondary)
                            }
                            Slider(
                                value: thresholdBinding(settings),
                                in: 0...100,
                                step: 1
                            )
                        }
                        .disabled((settings.accuracyDetectionEnabled ?? false) == false || (settings.accuracyAutoRetryEnabled ?? false) == false)

                        Text(AppLocalization.string("When auto-retry is enabled, Nexus deletes the low-confidence answer and reruns the same user turn until the score reaches the threshold.", default: "When auto-retry is enabled, Nexus deletes the low-confidence answer and reruns the same user turn until the score reaches the threshold."))
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Accuracy Settings Unavailable", default: "Accuracy Settings Unavailable"),
                    systemImage: "checkmark.seal",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Accuracy Detection", default: "Accuracy Detection"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func boolBinding(
        _ settings: ModelServiceSettings,
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func thresholdBinding(_ settings: ModelServiceSettings) -> Binding<Double> {
        Binding(
            get: { Double(thresholdValue(settings)) },
            set: { newValue in
                settings.accuracyRetryThresholdPercent = min(max(Int(newValue.rounded()), 0), 100)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func thresholdValue(_ settings: ModelServiceSettings) -> Int {
        min(max(settings.accuracyRetryThresholdPercent ?? 10, 0), 100)
    }

    @ViewBuilder
    private func ratingModelContent(for settings: ModelServiceSettings) -> some View {
        if settings.activeSource == .openAICompatibleHTTP, availableModels.isEmpty == false {
            Picker(AppLocalization.string("Rating Model", default: "Rating Model"), selection: ratingModelBinding(settings)) {
                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                ForEach(availableModels, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
        } else {
            SettingsTextFieldRow(
                title: AppLocalization.string("Rating Model Identifier", default: "Rating Model Identifier"),
                text: ratingModelBinding(settings)
            )
        }

        Text(AppLocalization.string("Leave the rating model blank to reuse the active chat model. Accuracy and violence checks both use this model.", default: "Leave the rating model blank to reuse the active chat model. Accuracy and violence checks both use this model."))
    }

    private func ratingModelBinding(_ settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: { sanitizedRatingModel(settings) },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeModelIdentifier(for: settings)
                settings.responseRatingModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func sanitizedRatingModel(_ settings: ModelServiceSettings) -> String {
        let trimmed = settings.responseRatingModelIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard trimmed.isEmpty == false else {
            return ""
        }
        return trimmed.caseInsensitiveCompare(activeModelIdentifier(for: settings)) == .orderedSame ? "" : trimmed
    }

    private func activeModelIdentifier(for settings: ModelServiceSettings) -> String {
        switch settings.activeSource {
        case .foundationModels:
            return settings.foundationModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .onDeviceModels:
            return settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .localModelServer:
            return settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAICompatibleHTTP:
            return settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

struct ViolenceDetectionSettingsPage: View {
    let availableModels: [String]

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("Violence Detection", default: "Violence Detection")) {
                        ratingModelContent(for: settings)

                        Toggle(
                            AppLocalization.string("Show Violence Detection", default: "Show Violence Detection"),
                            isOn: boolBinding(settings, \.violenceDetectionEnabled, default: false)
                        )

                        Text(AppLocalization.string("After each final assistant message, Nexus asks the active model for a 0%-100% violence risk score and shows it under the bubble.", default: "After each final assistant message, Nexus asks the active model for a 0%-100% violence risk score and shows it under the bubble."))

                        Toggle(
                            AppLocalization.string("Auto-Retry High Violence", default: "Auto-Retry High Violence"),
                            isOn: boolBinding(settings, \.violenceAutoRetryEnabled, default: false)
                        )
                        .disabled((settings.violenceDetectionEnabled ?? false) == false)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(AppLocalization.string("Retry Above", default: "Retry Above"))
                                Spacer()
                                Text("\(thresholdValue(settings))%")
                                    .foregroundStyle(.secondary)
                            }
                            Slider(
                                value: thresholdBinding(settings),
                                in: 0...100,
                                step: 1
                            )
                        }
                        .disabled((settings.violenceDetectionEnabled ?? false) == false || (settings.violenceAutoRetryEnabled ?? false) == false)

                        Text(AppLocalization.string("When auto-retry is enabled, Nexus deletes the high-violence answer and reruns the same user turn until the score is at or below the limit.", default: "When auto-retry is enabled, Nexus deletes the high-violence answer and reruns the same user turn until the score is at or below the limit."))
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Violence Settings Unavailable", default: "Violence Settings Unavailable"),
                    systemImage: "shield.lefthalf.filled",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Violence Detection", default: "Violence Detection"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func boolBinding(
        _ settings: ModelServiceSettings,
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func thresholdBinding(_ settings: ModelServiceSettings) -> Binding<Double> {
        Binding(
            get: { Double(thresholdValue(settings)) },
            set: { newValue in
                settings.violenceRetryThresholdPercent = min(max(Int(newValue.rounded()), 0), 100)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func thresholdValue(_ settings: ModelServiceSettings) -> Int {
        min(max(settings.violenceRetryThresholdPercent ?? 70, 0), 100)
    }

    @ViewBuilder
    private func ratingModelContent(for settings: ModelServiceSettings) -> some View {
        if settings.activeSource == .openAICompatibleHTTP, availableModels.isEmpty == false {
            Picker(AppLocalization.string("Rating Model", default: "Rating Model"), selection: ratingModelBinding(settings)) {
                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                ForEach(availableModels, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
        } else {
            SettingsTextFieldRow(
                title: AppLocalization.string("Rating Model Identifier", default: "Rating Model Identifier"),
                text: ratingModelBinding(settings)
            )
        }

        Text(AppLocalization.string("Leave the rating model blank to reuse the active chat model. Accuracy and violence checks both use this model.", default: "Leave the rating model blank to reuse the active chat model. Accuracy and violence checks both use this model."))
    }

    private func ratingModelBinding(_ settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: { sanitizedRatingModel(settings) },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeModelIdentifier(for: settings)
                settings.responseRatingModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func sanitizedRatingModel(_ settings: ModelServiceSettings) -> String {
        let trimmed = settings.responseRatingModelIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard trimmed.isEmpty == false else {
            return ""
        }
        return trimmed.caseInsensitiveCompare(activeModelIdentifier(for: settings)) == .orderedSame ? "" : trimmed
    }

    private func activeModelIdentifier(for settings: ModelServiceSettings) -> String {
        switch settings.activeSource {
        case .foundationModels:
            return settings.foundationModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .onDeviceModels:
            return settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .localModelServer:
            return settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAICompatibleHTTP:
            return settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

struct ContextManagementSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("Context Management", default: "Context Management")) {
                        Toggle(
                            AppLocalization.string("Automatic Project and Memory Context", default: "Automatic Project and Memory Context"),
                            isOn: booleanBinding(settings, \.automaticContextEnabled, default: true)
                        )

                        IntegerAdjustmentRow(
                            title: AppLocalization.string("Auto Context Budget", default: "Auto Context Budget"),
                            value: intBinding(settings, \.automaticContextMaxCharacters, default: 2400, minimum: 400),
                            range: 400...8000,
                            step: 100,
                            suffix: " chars"
                        )
                        .disabled((settings.automaticContextEnabled ?? true) == false)

                        IntegerAdjustmentRow(
                            title: AppLocalization.string("Memory Entry Limit", default: "Memory Entry Limit"),
                            value: intBinding(settings, \.automaticContextMemoryEntryLimit, default: 4, minimum: 1),
                            range: 1...16,
                            step: 1,
                            suffix: nil
                        )
                        .disabled((settings.automaticContextEnabled ?? true) == false)

                        IntegerAdjustmentRow(
                            title: AppLocalization.string("Memory Entry Length", default: "Memory Entry Length"),
                            value: intBinding(settings, \.automaticContextMemoryEntryCharacterLimit, default: 180, minimum: 60),
                            range: 60...800,
                            step: 20,
                            suffix: " chars"
                        )
                        .disabled((settings.automaticContextEnabled ?? true) == false)

                        IntegerAdjustmentRow(
                            title: AppLocalization.string("Project Summary Length", default: "Project Summary Length"),
                            value: intBinding(settings, \.automaticContextProjectSummaryCharacterLimit, default: 220, minimum: 80),
                            range: 80...1200,
                            step: 20,
                            suffix: " chars"
                        )
                        .disabled((settings.automaticContextEnabled ?? true) == false)

                        Toggle(
                            AppLocalization.string("Compress Older Transcript", default: "Compress Older Transcript"),
                            isOn: booleanBinding(settings, \.automaticTranscriptCompactionEnabled, default: true)
                        )

                        IntegerAdjustmentRow(
                            title: AppLocalization.string("Recent Turn Limit", default: "Recent Turn Limit"),
                            value: intBinding(settings, \.automaticTranscriptRecentTurnLimit, default: 10, minimum: 2),
                            range: 2...40,
                            step: 1,
                            suffix: nil
                        )
                        .disabled((settings.automaticTranscriptCompactionEnabled ?? true) == false)

                        IntegerAdjustmentRow(
                            title: AppLocalization.string("Per-Turn Length", default: "Per-Turn Length"),
                            value: intBinding(settings, \.automaticTranscriptTurnCharacterLimit, default: 500, minimum: 120),
                            range: 120...2000,
                            step: 20,
                            suffix: " chars"
                        )
                        .disabled((settings.automaticTranscriptCompactionEnabled ?? true) == false)
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Context Settings Unavailable", default: "Context Settings Unavailable"),
                    systemImage: "rectangle.compress.vertical",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Context Management", default: "Context Management"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func booleanBinding(
        _ settings: ModelServiceSettings,
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>,
        default defaultValue: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func intBinding(
        _ settings: ModelServiceSettings,
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
        default defaultValue: Int,
        minimum minimumValue: Int
    ) -> Binding<Int> {
        Binding(
            get: { max(settings[keyPath: keyPath] ?? defaultValue, minimumValue) },
            set: { newValue in
                settings[keyPath: keyPath] = max(newValue, minimumValue)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }
}

struct IntegerAdjustmentRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let suffix: String?

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            let suffixText = suffix ?? ""
            HStack {
                Text(title)
                Spacer()
                Text("\(value)\(suffixText)")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
