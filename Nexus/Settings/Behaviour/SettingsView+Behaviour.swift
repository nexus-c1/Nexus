import SwiftUI
import SwiftData

extension SettingsView {
#if os(macOS)
    @ViewBuilder
    var macOSBehaviourTab: some View {
        if let settings {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AppLocalization.string("Behaviour", default: "Behaviour"))
                            .font(.title3.weight(.semibold))
                        Text(
                            AppLocalization.string(
                                "Keep prompt editing, naming behavior, and temperature controls here. Open separate windows only for downloaded packages and workshop browsing.",
                                default: "Keep prompt editing, naming behavior, and temperature controls here. Open separate windows only for downloaded packages and workshop browsing."
                            )
                        )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    macOSSettingsSection(AppLocalization.string("Personalization", default: "Personalization")) {
                        personalizationContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("System Prompts", default: "System Prompts")) {
                        macOSPromptSourceSummary(kind: .systemPrompt, settings: settings)
                        macOSPromptWindowLinks(kind: .systemPrompt)
                        macOSInlinePromptEditor(
                            kind: .systemPrompt,
                            settings: settings,
                            isOpen: $isSystemPromptEditorOpen
                        )
                    }

                    macOSSettingsSection(AppLocalization.string("Chat Naming", default: "Chat Naming")) {
                        macOSPromptSourceSummary(kind: .chatNamingPrompt, settings: settings)
                        macOSPromptWindowLinks(kind: .chatNamingPrompt)
                        macOSInlinePromptEditor(
                            kind: .chatNamingPrompt,
                            settings: settings,
                            isOpen: $isChatNamingPromptEditorOpen
                        )
                        macOSChatNamingContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("Node Naming", default: "Node Naming")) {
                        macOSPromptSourceSummary(kind: .nodeNamingPrompt, settings: settings)
                        macOSPromptWindowLinks(kind: .nodeNamingPrompt)
                        macOSInlinePromptEditor(
                            kind: .nodeNamingPrompt,
                            settings: settings,
                            isOpen: $isNodeNamingPromptEditorOpen
                        )
                        macOSNodeNamingContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("Temperature", default: "Temperature")) {
                        macOSTemperatureContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("Accuracy Detection", default: "Accuracy Detection")) {
                        responseRatingModelContent(for: settings)
                        Divider()
                        accuracyDetectionContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("Violence Detection", default: "Violence Detection")) {
                        violenceDetectionContent(for: settings)
                    }

                    macOSSettingsSection(AppLocalization.string("Context Management", default: "Context Management")) {
                        contextManagementContent(for: settings)
                    }
                }
                .padding()
            }
        } else {
            unavailableSettingsContent
        }
    }
#endif

    #if !os(macOS)
    func iosBehaviourPage(settings _: ModelServiceSettings) -> some View {
        List {
            Section(AppLocalization.string("Personalization", default: "Personalization")) {
                NavigationLink {
                    PersonalizationSettingsPage()
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Personalization", default: "Personalization"),
                        subtitle: AppLocalization.string("Choose how Nexus refers to you and how you refer to the assistant.", default: "Choose how Nexus refers to you and how you refer to the assistant.")
                    )
                }
            }

            Section(AppLocalization.string("Behaviour Management", default: "Behaviour Management")) {
                NavigationLink {
                    PromptManagementPage(kind: .systemPrompt, availableModels: availableOpenAIModels, displayMode: .full)
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("System Prompts", default: "System Prompts"),
                        subtitle: AppLocalization.string("Current prompt, downloaded packages, and workshop browser.", default: "Current prompt, downloaded packages, and workshop browser.")
                    )
                }

                NavigationLink {
                    PromptManagementPage(kind: .chatNamingPrompt, availableModels: availableOpenAIModels, displayMode: .full)
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Chat Naming", default: "Chat Naming"),
                        subtitle: AppLocalization.string("Chat title prompt templates, naming behavior, and workshop downloads.", default: "Chat title prompt templates, naming behavior, and workshop downloads.")
                    )
                }

                NavigationLink {
                    PromptManagementPage(kind: .nodeNamingPrompt, availableModels: availableOpenAIModels, displayMode: .full)
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Node Naming", default: "Node Naming"),
                        subtitle: AppLocalization.string("Node naming prompt templates, enablement, and workshop downloads.", default: "Node naming prompt templates, enablement, and workshop downloads.")
                    )
                }
            }

            Section(AppLocalization.string("Temperature", default: "Temperature")) {
                NavigationLink {
                    TemperatureSettingsPage(availableModels: availableOpenAIModels)
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Temperature Adjustment", default: "Temperature Adjustment"),
                        subtitle: AppLocalization.string("Response, title, node, and merge temperature controls.", default: "Response, title, node, and merge temperature controls.")
                    )
                }
            }

            Section(AppLocalization.string("Accuracy Detection", default: "Accuracy Detection")) {
                NavigationLink {
                    AccuracyDetectionSettingsPage(availableModels: availableOpenAIModels)
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Accuracy Detection", default: "Accuracy Detection"),
                        subtitle: AppLocalization.string("Confidence widget, retry threshold, and automatic reruns.", default: "Confidence widget, retry threshold, and automatic reruns.")
                    )
                }
            }

            Section(AppLocalization.string("Violence Detection", default: "Violence Detection")) {
                NavigationLink {
                    ViolenceDetectionSettingsPage(availableModels: availableOpenAIModels)
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Violence Detection", default: "Violence Detection"),
                        subtitle: AppLocalization.string("Violence rating, retry limit, and automatic reruns.", default: "Violence rating, retry limit, and automatic reruns.")
                    )
                }
            }

            Section(AppLocalization.string("Context Management", default: "Context Management")) {
                NavigationLink {
                    ContextManagementSettingsPage()
                } label: {
                    iosSettingsRow(
                        title: AppLocalization.string("Context Management", default: "Context Management"),
                        subtitle: AppLocalization.string("Auto context budget, transcript compaction, and chat model override.", default: "Auto context budget, transcript compaction, and chat model override.")
                    )
                }
            }
        }
        .navigationTitle(AppLocalization.string("Behaviour", default: "Behaviour"))
        .navigationBarTitleDisplayMode(.inline)
    }
    #endif
#if os(macOS)
    func macOSSettingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(LocalizedStringKey(title))
                .font(.headline)
            VStack(alignment: .leading, spacing: 12) {
                content()
            }
            .padding(16)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    func macOSPromptSourceSummary(kind: WorkshopPromptKind, settings: ModelServiceSettings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(AppLocalization.string("Current Source", default: "Current Source"), value: macOSPromptSourceLabel(kind: kind, settings: settings))
            if let package = selectedWorkshopPackage(kind: kind, settings: settings) {
                LabeledContent(AppLocalization.string("Selected Package", default: "Selected Package"), value: package.nickname.isEmpty ? package.name : package.nickname)
            }
        }
    }

    @ViewBuilder
    func macOSPromptWindowLinks(kind: WorkshopPromptKind) -> some View {
        HStack(spacing: 12) {
            Button(AppLocalization.string("Downloaded Prompts", default: "Downloaded Prompts")) {
                openWindow(id: "downloaded-prompts", value: kind.rawValue)
            }
            .buttonStyle(.bordered)

            Button(AppLocalization.string("Open Workshop", default: "Open Workshop")) {
                openWindow(id: "prompt-workshop", value: kind.rawValue)
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    func macOSInlinePromptEditor(
        kind: WorkshopPromptKind,
        settings: ModelServiceSettings,
        isOpen: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            Button(isOpen.wrappedValue
                ? AppLocalization.string("Close Prompt Editor", default: "Close Prompt Editor")
                : AppLocalization.string("Edit Prompt", default: "Edit Prompt")) {
                isOpen.wrappedValue.toggle()
            }
            .buttonStyle(.borderedProminent)

            if macOSPromptIsCustom(kind: kind, settings: settings) {
                Button(AppLocalization.string("Restore Default", default: "Restore Default")) {
                    restorePromptDefault(kind: kind, settings: settings)
                }
                .buttonStyle(.bordered)
            }
        }

        if isOpen.wrappedValue {
            SettingsPromptEditor(
                title: kind.currentPromptTitle,
                prompt: promptBinding(kind: kind, settings: settings),
                footer: promptFooter(kind: kind),
                onRestoreDefault: {
                    restorePromptDefault(kind: kind, settings: settings)
                }
            )
        }
    }

    @ViewBuilder
    func macOSChatNamingContent(for settings: ModelServiceSettings) -> some View {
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
                title: "Title Model Identifier",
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

            Toggle(AppLocalization.string("Auto-Approve Suggested Titles", default: "Auto-Approve Suggested Titles"), isOn: autoApprovePeriodicChatRenameBinding(for: settings))

            Text(AppLocalization.string("When enabled, Nexus applies the refreshed title automatically instead of opening the title review sheet.", default: "When enabled, Nexus applies the refreshed title automatically instead of opening the title review sheet."))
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
    }

    @ViewBuilder
    func macOSNodeNamingContent(for settings: ModelServiceSettings) -> some View {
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
    }

    @ViewBuilder
    func macOSTemperatureContent(for settings: ModelServiceSettings) -> some View {
        if settings.activeSource == .openAICompatibleHTTP, availableOpenAIModels.isEmpty == false {
            Picker(AppLocalization.string("Response Model", default: "Response Model"), selection: normalResponseModelSelectionBinding(for: settings)) {
                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                ForEach(availableOpenAIModels, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .pickerStyle(.menu)
        } else {
            SettingsTextFieldRow(
                title: AppLocalization.string("Response Model Identifier", default: "Response Model Identifier"),
                text: normalResponseModelSelectionBinding(for: settings)
            )
            Text(activeBehaviorModelHint(for: settings))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Text(AppLocalization.string("Leave the response model blank to reuse the active provider model. Set an override here if chat responses should use a different model than the provider default.", default: "Leave the response model blank to reuse the active provider model. Set an override here if chat responses should use a different model than the provider default."))
            .font(.caption)
            .foregroundStyle(.secondary)

        TemperatureStepperRow(
            title: AppLocalization.string("Normal Response Temperature", default: "Normal Response Temperature"),
            value: temperatureBinding(\.normalResponseTemperature, default: 0.3)
        )

        Text(AppLocalization.string("Controls standard assistant generation, including agentic responses after tool use.", default: "Controls standard assistant generation, including agentic responses after tool use."))
            .font(.caption)
            .foregroundStyle(.secondary)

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

    @ViewBuilder
    func responseRatingModelContent(for settings: ModelServiceSettings) -> some View {
        if settings.activeSource == .openAICompatibleHTTP, availableOpenAIModels.isEmpty == false {
            Picker(AppLocalization.string("Rating Model", default: "Rating Model"), selection: responseRatingModelSelectionBinding(for: settings)) {
                Text(AppLocalization.string("Use Active Model", default: "Use Active Model")).tag("")
                ForEach(availableOpenAIModels, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .pickerStyle(.menu)
        } else {
            SettingsTextFieldRow(
                title: AppLocalization.string("Rating Model Identifier", default: "Rating Model Identifier"),
                text: responseRatingModelSelectionBinding(for: settings)
            )
            Text(activeBehaviorModelHint(for: settings))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Text(AppLocalization.string("Leave the rating model blank to reuse the active chat model. Accuracy and violence checks both use this model.", default: "Leave the rating model blank to reuse the active chat model. Accuracy and violence checks both use this model."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    func accuracyDetectionContent(for settings: ModelServiceSettings) -> some View {
        Toggle(
            AppLocalization.string("Show Accuracy Detection", default: "Show Accuracy Detection"),
            isOn: accuracyDetectionEnabledBinding(for: settings)
        )

        Text(AppLocalization.string("After each final assistant message, Nexus asks the active model for a 0%-100% confidence score and shows it under the bubble.", default: "After each final assistant message, Nexus asks the active model for a 0%-100% confidence score and shows it under the bubble."))
            .font(.caption)
            .foregroundStyle(.secondary)

        Toggle(
            AppLocalization.string("Auto-Retry Low Accuracy", default: "Auto-Retry Low Accuracy"),
            isOn: accuracyAutoRetryEnabledBinding(for: settings)
        )
        .disabled(accuracyDetectionEnabledBinding(for: settings).wrappedValue == false)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(AppLocalization.string("Retry Below", default: "Retry Below"))
                Spacer()
                Text("\(Int(accuracyRetryThresholdBinding(for: settings).wrappedValue))%")
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: accuracyRetryThresholdBinding(for: settings),
                in: 0...100,
                step: 1
            )
        }
        .disabled(accuracyDetectionEnabledBinding(for: settings).wrappedValue == false || accuracyAutoRetryEnabledBinding(for: settings).wrappedValue == false)

        Text(AppLocalization.string("When auto-retry is enabled, Nexus deletes the low-confidence answer and reruns the same user turn until the score reaches the threshold.", default: "When auto-retry is enabled, Nexus deletes the low-confidence answer and reruns the same user turn until the score reaches the threshold."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    func violenceDetectionContent(for settings: ModelServiceSettings) -> some View {
        Toggle(
            AppLocalization.string("Show Violence Detection", default: "Show Violence Detection"),
            isOn: violenceDetectionEnabledBinding(for: settings)
        )

        Text(AppLocalization.string("After each final assistant message, Nexus asks the active model for a 0%-100% violence risk score and shows it under the bubble.", default: "After each final assistant message, Nexus asks the active model for a 0%-100% violence risk score and shows it under the bubble."))
            .font(.caption)
            .foregroundStyle(.secondary)

        Toggle(
            AppLocalization.string("Auto-Retry High Violence", default: "Auto-Retry High Violence"),
            isOn: violenceAutoRetryEnabledBinding(for: settings)
        )
        .disabled(violenceDetectionEnabledBinding(for: settings).wrappedValue == false)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(AppLocalization.string("Retry Above", default: "Retry Above"))
                Spacer()
                Text("\(Int(violenceRetryThresholdBinding(for: settings).wrappedValue))%")
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: violenceRetryThresholdBinding(for: settings),
                in: 0...100,
                step: 1
            )
        }
        .disabled(violenceDetectionEnabledBinding(for: settings).wrappedValue == false || violenceAutoRetryEnabledBinding(for: settings).wrappedValue == false)

        Text(AppLocalization.string("When auto-retry is enabled, Nexus deletes the high-violence answer and reruns the same user turn until the score is at or below the limit.", default: "When auto-retry is enabled, Nexus deletes the high-violence answer and reruns the same user turn until the score is at or below the limit."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    func contextManagementContent(for settings: ModelServiceSettings) -> some View {
        Toggle(
            AppLocalization.string("Automatic Project and Memory Context", default: "Automatic Project and Memory Context"),
            isOn: automaticContextEnabledBinding(for: settings)
        )

        IntegerAdjustmentRow(
            title: AppLocalization.string("Auto Context Budget", default: "Auto Context Budget"),
            value: integerBehaviorBinding(for: settings, keyPath: \.automaticContextMaxCharacters, default: 2400, minimum: 400),
            range: 400...8000,
            step: 100,
            suffix: " chars"
        )
        .disabled(automaticContextEnabledBinding(for: settings).wrappedValue == false)

        IntegerAdjustmentRow(
            title: AppLocalization.string("Memory Entry Limit", default: "Memory Entry Limit"),
            value: integerBehaviorBinding(for: settings, keyPath: \.automaticContextMemoryEntryLimit, default: 4, minimum: 1),
            range: 1...16,
            step: 1,
            suffix: nil
        )
        .disabled(automaticContextEnabledBinding(for: settings).wrappedValue == false)

        IntegerAdjustmentRow(
            title: AppLocalization.string("Memory Entry Length", default: "Memory Entry Length"),
            value: integerBehaviorBinding(for: settings, keyPath: \.automaticContextMemoryEntryCharacterLimit, default: 180, minimum: 60),
            range: 60...800,
            step: 20,
            suffix: " chars"
        )
        .disabled(automaticContextEnabledBinding(for: settings).wrappedValue == false)

        IntegerAdjustmentRow(
            title: AppLocalization.string("Project Summary Length", default: "Project Summary Length"),
            value: integerBehaviorBinding(for: settings, keyPath: \.automaticContextProjectSummaryCharacterLimit, default: 220, minimum: 80),
            range: 80...1200,
            step: 20,
            suffix: " chars"
        )
        .disabled(automaticContextEnabledBinding(for: settings).wrappedValue == false)

        Text(AppLocalization.string("Compact project facts and memory are injected automatically before each request. When the budget is exceeded, Nexus trims them and leaves the full detail available through tools.", default: "Compact project facts and memory are injected automatically before each request. When the budget is exceeded, Nexus trims them and leaves the full detail available through tools."))
            .font(.caption)
            .foregroundStyle(.secondary)

        Divider()

        Toggle(
            AppLocalization.string("Compress Older Transcript", default: "Compress Older Transcript"),
            isOn: automaticTranscriptCompactionEnabledBinding(for: settings)
        )

        IntegerAdjustmentRow(
            title: AppLocalization.string("Recent Turn Limit", default: "Recent Turn Limit"),
            value: integerBehaviorBinding(for: settings, keyPath: \.automaticTranscriptRecentTurnLimit, default: 10, minimum: 2),
            range: 2...40,
            step: 1,
            suffix: nil
        )
        .disabled(automaticTranscriptCompactionEnabledBinding(for: settings).wrappedValue == false)

        IntegerAdjustmentRow(
            title: AppLocalization.string("Per-Turn Length", default: "Per-Turn Length"),
            value: integerBehaviorBinding(for: settings, keyPath: \.automaticTranscriptTurnCharacterLimit, default: 500, minimum: 120),
            range: 120...2000,
            step: 20,
            suffix: " chars"
        )
        .disabled(automaticTranscriptCompactionEnabledBinding(for: settings).wrappedValue == false)

        Text(AppLocalization.string("Older turns are collapsed into a short continuation summary and only the most recent turns are sent in full. This keeps long tool outputs and earlier back-and-forth from dominating every request.", default: "Older turns are collapsed into a short continuation summary and only the most recent turns are sent in full. This keeps long tool outputs and earlier back-and-forth from dominating every request."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    func personalizationContent(for settings: ModelServiceSettings) -> some View {
        SettingsTextFieldRow(
            title: AppLocalization.string("Assistant Name", default: "Assistant Name"),
            text: optionalStringBinding(\.preferredAssistantName)
        )

        SettingsTextFieldRow(
            title: AppLocalization.string("Your Name", default: "Your Name"),
            text: optionalStringBinding(\.preferredUserName)
        )

        Text(AppLocalization.string("These names are added to the beginning of the system prompt so Nexus can address both sides consistently.", default: "These names are added to the beginning of the system prompt so Nexus can address both sides consistently."))
            .font(.caption)
            .foregroundStyle(.secondary)
    }
#endif

    func selectedWorkshopPackage(kind: WorkshopPromptKind, settings: ModelServiceSettings) -> WorkshopPromptPackage? {
        let identifier = switch kind {
        case .systemPrompt:
            settings.selectedSystemPromptPackageIdentifier
        case .chatNamingPrompt:
            settings.selectedChatNamingPromptPackageIdentifier
        case .nodeNamingPrompt:
            settings.selectedNodeNamingPromptPackageIdentifier
        }

        guard let identifier else {
            return nil
        }

        return workshopPromptPackages.first { $0.packageIdentifier == identifier }
    }

    func macOSPromptSourceLabel(kind: WorkshopPromptKind, settings: ModelServiceSettings) -> String {
        if let package = selectedWorkshopPackage(kind: kind, settings: settings) {
            return "Workshop: \(package.nickname.isEmpty ? package.name : package.nickname)"
        }

        return macOSPromptIsCustom(kind: kind, settings: settings) ? "Custom" : "Default Nexus"
    }

    func macOSPromptIsCustom(kind: WorkshopPromptKind, settings: ModelServiceSettings) -> Bool {
        resolvedPromptText(kind: kind, settings: settings)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false
    }

    func promptBinding(kind: WorkshopPromptKind, settings: ModelServiceSettings) -> Binding<String> {
        Binding(
            get: {
                let stored = resolvedPromptText(kind: kind, settings: settings).trimmingCharacters(in: .whitespacesAndNewlines)
                return stored.isEmpty ? promptDefaultText(kind: kind) : resolvedPromptText(kind: kind, settings: settings)
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let defaultTrimmed = promptDefaultText(kind: kind).trimmingCharacters(in: .whitespacesAndNewlines)
                setPromptText(
                    kind: kind,
                    settings: settings,
                    value: trimmed.isEmpty || trimmed == defaultTrimmed ? nil : newValue
                )
            }
        )
    }

    func promptDefaultText(kind: WorkshopPromptKind) -> String {
        switch kind {
        case .systemPrompt:
            LocalAgentPlanner.defaultSystemPrompt
        case .chatNamingPrompt:
            ConversationTitleService.defaultChatNamingPrompt
        case .nodeNamingPrompt:
            ConversationNodeNamingService.defaultNodeNamingPrompt
        }
    }

    func promptFooter(kind: WorkshopPromptKind) -> String {
        switch kind {
        case .systemPrompt:
            "Leave blank to use the default Nexus system prompt. Nexus always appends a non-editable runtime policy for visible responses and tool-call behavior."
        case .chatNamingPrompt:
            "Leave blank to use the default Nexus chat naming prompt."
        case .nodeNamingPrompt:
            "Leave blank to use the default Nexus node naming prompt."
        }
    }

    func resolvedPromptText(kind: WorkshopPromptKind, settings: ModelServiceSettings) -> String {
        switch kind {
        case .systemPrompt:
            settings.customSystemPrompt ?? ""
        case .chatNamingPrompt:
            settings.customChatNamingPrompt ?? ""
        case .nodeNamingPrompt:
            settings.customNodeNamingPrompt ?? ""
        }
    }

    func setPromptText(kind: WorkshopPromptKind, settings: ModelServiceSettings, value: String?) {
        switch kind {
        case .systemPrompt:
            settings.customSystemPrompt = value
        case .chatNamingPrompt:
            settings.customChatNamingPrompt = value
        case .nodeNamingPrompt:
            settings.customNodeNamingPrompt = value
        }
        settings.updatedAt = .now
        try? modelContext.save()
    }

    private func restorePromptDefault(kind: WorkshopPromptKind, settings: ModelServiceSettings) {
        switch kind {
        case .systemPrompt:
            settings.selectedSystemPromptPackageIdentifier = nil
        case .chatNamingPrompt:
            settings.selectedChatNamingPromptPackageIdentifier = nil
        case .nodeNamingPrompt:
            settings.selectedNodeNamingPromptPackageIdentifier = nil
        }
        setPromptText(kind: kind, settings: settings, value: nil)
    }
}

