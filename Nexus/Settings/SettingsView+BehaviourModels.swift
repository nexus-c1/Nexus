import SwiftUI
import SwiftData
import AcknowList

extension SettingsView {
    @ViewBuilder
    func chatNamingContent(for settings: ModelServiceSettings) -> some View {
        Picker(AppLocalization.string("Naming Style", default: "Naming Style"), selection: chatNamingModeBinding(for: settings)) {
            ForEach(ChatNamingMode.allCases, id: \.rawValue) { mode in
                Text(mode.displayName).tag(mode)
            }
        }
        .pickerStyle(.menu)

        Text(chatNamingModeBinding(for: settings).wrappedValue.description)
            .font(.caption)
            .foregroundStyle(.secondary)

        if settings.activeSource == .openAICompatibleHTTP, availableOpenAIModels.isEmpty == false {
            Picker(AppLocalization.string("Title Model", default: "Title Model"), selection: chatNamingModelSelectionBinding(for: settings)) {
                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                ForEach(availableOpenAIModels, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .pickerStyle(.menu)
        } else {
            SettingsTextFieldRow(
                title: AppLocalization.string("Title Model Identifier", default: "Title Model Identifier"),
                text: chatNamingModelSelectionBinding(for: settings)
            )
            Text(activeBehaviorModelHint(for: settings))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Text(AppLocalization.string("Leave the title model blank to reuse the active chat model. Pick a smaller model if you want faster, cheaper renaming.", default: "Leave the title model blank to reuse the active chat model. Pick a smaller model if you want faster, cheaper renaming."))
            .font(.caption)
            .foregroundStyle(.secondary)

        TemperatureStepperRow(
            title: AppLocalization.string("Title Temperature", default: "Title Temperature"),
            value: temperatureBinding(\.chatTitleTemperature, default: 0.3)
        )

        Text(AppLocalization.string("Controls chat title generation and periodic title review.", default: "Controls chat title generation and periodic title review."))
            .font(.caption)
            .foregroundStyle(.secondary)

        Toggle(AppLocalization.string("Suggest Better Titles Periodically", default: "Suggest Better Titles Periodically"), isOn: periodicChatNamingEnabledBinding(for: settings))

        if periodicChatNamingEnabledBinding(for: settings).wrappedValue {
            Stepper(value: periodicChatNamingIntervalBinding(for: settings), in: 2...20) {
                Text(
                    AppLocalization.format(
                        "Review Interval: %lld rounds",
                        default: "Review Interval: %lld rounds",
                        periodicChatNamingIntervalBinding(for: settings).wrappedValue
                    )
                )
            }

            Text(AppLocalization.string("After each interval, Nexus will suggest a refreshed title and ask whether to keep it, accept it, or enter your own.", default: "After each interval, Nexus will suggest a refreshed title and ask whether to keep it, accept it, or enter your own."))
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(
                AppLocalization.string("Reset Review Counter After Tool Rename", default: "Reset Review Counter After Tool Rename"),
                isOn: resetAutoRenameCountOnToolRenameBinding(for: settings)
            )

            Text(AppLocalization.string("If the model renames a chat with the rename tool, restart the periodic title review counter from zero.", default: "If the model renames a chat with the rename tool, restart the periodic title review counter from zero."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Divider()
            .padding(.vertical, 4)

        Toggle(AppLocalization.string("Node Naming", default: "Node Naming"), isOn: nodeNamingEnabledBinding(for: settings))

        if nodeNamingEnabledBinding(for: settings).wrappedValue {
            if settings.activeSource == .openAICompatibleHTTP, availableOpenAIModels.isEmpty == false {
                Picker(AppLocalization.string("Node Naming Model", default: "Node Naming Model"), selection: nodeNamingModelSelectionBinding(for: settings)) {
                    Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                    ForEach(availableOpenAIModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
                .pickerStyle(.menu)
            } else {
                SettingsTextFieldRow(
                    title: AppLocalization.string("Node Naming Model Identifier", default: "Node Naming Model Identifier"),
                    text: nodeNamingModelSelectionBinding(for: settings)
                )
                Text(activeBehaviorModelHint(for: settings))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(AppLocalization.string("Generate short map labels for each user and assistant node. This changes only the graph preview text, not the actual transcript.", default: "Generate short map labels for each user and assistant node. This changes only the graph preview text, not the actual transcript."))
                .font(.caption)
                .foregroundStyle(.secondary)

            TemperatureStepperRow(
                title: AppLocalization.string("Node Title Temperature", default: "Node Title Temperature"),
                value: temperatureBinding(\.nodeTitleTemperature, default: 0.3)
            )

            Text(AppLocalization.string("Controls node title generation for the conversation graph.", default: "Controls node title generation for the conversation graph."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Divider()
            .padding(.vertical, 4)

        Text(AppLocalization.string("Response Temperature", default: "Response Temperature"))
            .font(.subheadline.weight(.semibold))

        TemperatureStepperRow(
            title: AppLocalization.string("Normal Response Temperature", default: "Normal Response Temperature"),
            value: temperatureBinding(\.normalResponseTemperature, default: 0.3)
        )

        Text(AppLocalization.string("Controls standard assistant generation, including agentic responses after tool use.", default: "Controls standard assistant generation, including agentic responses after tool use."))
            .font(.caption)
            .foregroundStyle(.secondary)

        Text(AppLocalization.string("Chat Merge", default: "Chat Merge"))
            .font(.subheadline.weight(.semibold))

        if settings.activeSource == .openAICompatibleHTTP, availableOpenAIModels.isEmpty == false {
            Picker(AppLocalization.string("Merge Model", default: "Merge Model"), selection: mergeModelSelectionBinding(for: settings)) {
                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                ForEach(availableOpenAIModels, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .pickerStyle(.menu)
        } else {
            SettingsTextFieldRow(
                title: AppLocalization.string("Merge Model Identifier", default: "Merge Model Identifier"),
                text: mergeModelSelectionBinding(for: settings)
            )
            Text(activeBehaviorModelHint(for: settings))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Text(AppLocalization.string("Leave the merge model blank to reuse the active chat model. Pick a stronger model if you want better branch reconciliation.", default: "Leave the merge model blank to reuse the active chat model. Pick a stronger model if you want better branch reconciliation."))
            .font(.caption)
            .foregroundStyle(.secondary)

        TemperatureStepperRow(
            title: AppLocalization.string("Merge Temperature", default: "Merge Temperature"),
            value: temperatureBinding(\.mergeTemperature, default: 0.3)
        )

        Text(AppLocalization.string("Controls merged branch continuation generation.", default: "Controls merged branch continuation generation."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    func binding<Value>(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Value>,
        default defaultValue: Value
    ) -> Binding<Value> {
        Binding(
            get: { settings?[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                guard let settings else {
                    return
                }
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }


    func optionalStringBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>
    ) -> Binding<String> {
        Binding(
            get: { settings?[keyPath: keyPath] ?? "" },
            set: { newValue in
                guard let settings else {
                    return
                }
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                settings[keyPath: keyPath] = trimmed.isEmpty ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func chatNamingModeBinding(for settings: ModelServiceSettings) -> Binding<ChatNamingMode> {
        Binding(
            get: {
                ChatNamingMode(rawValue: settings.chatNamingModeRawValue ?? "") ?? .afterFirstMessage
            },
            set: { newValue in
                settings.chatNamingModeRawValue = newValue.rawValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func chatNamingModelSelectionBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                sanitizedBehaviorModelOverride(
                    settings.chatNamingModelIdentifier,
                    settings: settings
                )
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeBehaviorModelIdentifier(for: settings)
                settings.chatNamingModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func periodicChatNamingEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.periodicChatNamingEnabled ?? false },
            set: { newValue in
                settings.periodicChatNamingEnabled = newValue
                if newValue, (settings.periodicChatNamingInterval ?? 0) < 2 {
                    settings.periodicChatNamingInterval = 5
                }
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func periodicChatNamingIntervalBinding(for settings: ModelServiceSettings) -> Binding<Int> {
        Binding(
            get: { max(settings.periodicChatNamingInterval ?? 5, 2) },
            set: { newValue in
                settings.periodicChatNamingInterval = max(newValue, 2)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func autoApprovePeriodicChatRenameBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.autoApprovePeriodicChatRename ?? false },
            set: { newValue in
                settings.autoApprovePeriodicChatRename = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func resetAutoRenameCountOnToolRenameBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.resetAutoRenameCountOnToolRename ?? false },
            set: { newValue in
                settings.resetAutoRenameCountOnToolRename = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func nodeNamingEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.nodeNamingEnabled ?? false },
            set: { newValue in
                settings.nodeNamingEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func nodeNamingModelSelectionBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                sanitizedBehaviorModelOverride(
                    settings.nodeNamingModelIdentifier,
                    settings: settings
                )
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeBehaviorModelIdentifier(for: settings)
                settings.nodeNamingModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func mergeModelSelectionBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                sanitizedBehaviorModelOverride(
                    settings.mergeModelIdentifier,
                    settings: settings
                )
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeBehaviorModelIdentifier(for: settings)
                settings.mergeModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func accuracyDetectionEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.accuracyDetectionEnabled ?? false },
            set: { newValue in
                settings.accuracyDetectionEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func accuracyAutoRetryEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.accuracyAutoRetryEnabled ?? false },
            set: { newValue in
                settings.accuracyAutoRetryEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func accuracyRetryThresholdBinding(for settings: ModelServiceSettings) -> Binding<Double> {
        Binding(
            get: { Double(min(max(settings.accuracyRetryThresholdPercent ?? 10, 0), 100)) },
            set: { newValue in
                settings.accuracyRetryThresholdPercent = min(max(Int(newValue.rounded()), 0), 100)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func violenceDetectionEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.violenceDetectionEnabled ?? false },
            set: { newValue in
                settings.violenceDetectionEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func violenceAutoRetryEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.violenceAutoRetryEnabled ?? false },
            set: { newValue in
                settings.violenceAutoRetryEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func violenceRetryThresholdBinding(for settings: ModelServiceSettings) -> Binding<Double> {
        Binding(
            get: { Double(min(max(settings.violenceRetryThresholdPercent ?? 70, 0), 100)) },
            set: { newValue in
                settings.violenceRetryThresholdPercent = min(max(Int(newValue.rounded()), 0), 100)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func responseRatingModelSelectionBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                sanitizedBehaviorModelOverride(
                    settings.responseRatingModelIdentifier,
                    settings: settings
                )
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeBehaviorModelIdentifier(for: settings)
                settings.responseRatingModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func normalResponseModelSelectionBinding(for settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                sanitizedBehaviorModelOverride(
                    settings.normalResponseModelIdentifier,
                    settings: settings
                )
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let activeModel = activeBehaviorModelIdentifier(for: settings)
                settings.normalResponseModelIdentifier = trimmed.isEmpty || trimmed == activeModel ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func automaticContextEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.automaticContextEnabled ?? true },
            set: { newValue in
                settings.automaticContextEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func automaticTranscriptCompactionEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.automaticTranscriptCompactionEnabled ?? true },
            set: { newValue in
                settings.automaticTranscriptCompactionEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    func integerBehaviorBinding(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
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

    func activeBehaviorModelIdentifier(for settings: ModelServiceSettings) -> String {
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

    func sanitizedBehaviorModelOverride(
        _ rawValue: String?,
        settings: ModelServiceSettings
    ) -> String {
        let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard trimmed.isEmpty == false else {
            return ""
        }

        let activeModel = activeBehaviorModelIdentifier(for: settings)
        if trimmed.caseInsensitiveCompare(activeModel) == .orderedSame {
            return ""
        }

        let openAIModel = settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.activeSource != .openAICompatibleHTTP,
           openAIModel.isEmpty == false,
           trimmed.caseInsensitiveCompare(openAIModel) == .orderedSame {
            return ""
        }

        return trimmed
    }

    func activeBehaviorModelHint(for settings: ModelServiceSettings) -> String {
        let activeModel = activeBehaviorModelIdentifier(for: settings)
        guard activeModel.isEmpty == false else {
            return AppLocalization.string(
                "Leave this blank to reuse the active chat model.",
                default: "Leave this blank to reuse the active chat model."
            )
        }
        return AppLocalization.format(
            "Leave this blank to reuse the active chat model (%@).",
            default: "Leave this blank to reuse the active chat model (%@).",
            activeModel
        )
    }

    func temperatureBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Double?>,
        default defaultValue: Double
    ) -> Binding<Double> {
        Binding(
            get: { min(max(settings?[keyPath: keyPath] ?? defaultValue, 0), 2) },
            set: { newValue in
                guard let settings else {
                    return
                }
                settings[keyPath: keyPath] = min(max((newValue * 10).rounded() / 10, 0), 2)
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }
}
