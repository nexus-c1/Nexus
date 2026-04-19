import SwiftUI
import SwiftData

struct ToolSettingsDetailPage: View {
    let toolName: AgentToolName

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("Overview", default: "Overview")) {
                        LabeledContent(AppLocalization.string("Tool", default: "Tool"), value: toolName.displayName)
                        Text(toolName.longDescription)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Toggle(AppLocalization.string("Enabled", default: "Enabled"), isOn: toolEnabledBinding(for: settings))
                    }

                    if toolName.hasAdjustableSettings {
                        Section(AppLocalization.string("Settings", default: "Settings")) {
                            detailControls(for: settings)
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Tool Settings Unavailable", default: "Tool Settings Unavailable"),
                    systemImage: "wrench.adjustable",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(toolName.displayName)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    @ViewBuilder
    private func detailControls(for settings: ModelServiceSettings) -> some View {
        switch toolName {
        case .deviceStatus:
            Toggle(AppLocalization.string("General Device Info", default: "General Device Info"), isOn: booleanBinding(settings, \.deviceStatusIncludeGeneralSection, default: true))
            Toggle(AppLocalization.string("Power and Thermal", default: "Power and Thermal"), isOn: booleanBinding(settings, \.deviceStatusIncludePowerSection, default: true))
            Toggle(AppLocalization.string("Display Info", default: "Display Info"), isOn: booleanBinding(settings, \.deviceStatusIncludeDisplaySection, default: true))
            Toggle(AppLocalization.string("Audio Info", default: "Audio Info"), isOn: booleanBinding(settings, \.deviceStatusIncludeAudioSection, default: true))
            Toggle(AppLocalization.string("Storage Info", default: "Storage Info"), isOn: booleanBinding(settings, \.deviceStatusIncludeStorageSection, default: true))
            Toggle(AppLocalization.string("Locale and Language", default: "Locale and Language"), isOn: booleanBinding(settings, \.deviceStatusIncludeLocaleSection, default: true))

        case .memory:
            Text(AppLocalization.string("Memory is automatically sent as separate contextual messages at request time. This toggle controls whether the model can also manually list, inspect, add, or delete memory entries through tool calls.", default: "Memory is automatically sent as separate contextual messages at request time. This toggle controls whether the model can also manually list, inspect, add, or delete memory entries through tool calls."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .projectContext:
            Toggle(
                AppLocalization.string("Include Project Summary", default: "Include Project Summary"),
                isOn: booleanBinding(settings, \.projectContextIncludeSummaryByDefault, default: true)
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Workspace File Limit", default: "Workspace File Limit"),
                value: optionalIntBinding(settings, \.projectContextDefaultFileLimit, default: 12, minimum: 1),
                range: 1...60,
                step: 1,
                suffix: nil
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Conversation Limit", default: "Conversation Limit"),
                value: optionalIntBinding(settings, \.projectContextDefaultConversationLimit, default: 8, minimum: 1),
                range: 1...30,
                step: 1,
                suffix: nil
            )
            Text(AppLocalization.string("Controls how much of the current project's summary, workspace files, and linked conversations the tool returns by default.", default: "Controls how much of the current project's summary, workspace files, and linked conversations the tool returns by default."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .workspaceBrowser:
            Text(AppLocalization.string("Use this tool to browse other projects and conversations in the app workspace without switching away from the current chat.", default: "Use this tool to browse other projects and conversations in the app workspace without switching away from the current chat."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .workspaceFileLink:
            Text(AppLocalization.string("Lets the model surface a compact open-file widget for a valid file path so users can jump directly to created or modified files.", default: "Lets the model surface a compact open-file widget for a valid file path so users can jump directly to created or modified files."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .renderMarkdownPDF:
            Picker(
                AppLocalization.string("Paper Size", default: "Paper Size"),
                selection: markdownPDFPaperSizeBinding(settings)
            ) {
                ForEach(MarkdownPDFPaperSize.allCases, id: \.rawValue) { pageSize in
                    Text(pageSize.displayName).tag(pageSize)
                }
            }
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Top Margin", default: "Top Margin"),
                value: optionalIntBinding(settings, \.markdownPDFTopMarginPoints, default: 56, minimum: 12),
                range: 12...144,
                step: 2,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Left Margin", default: "Left Margin"),
                value: optionalIntBinding(settings, \.markdownPDFLeftMarginPoints, default: 52, minimum: 12),
                range: 12...144,
                step: 2,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Right Margin", default: "Right Margin"),
                value: optionalIntBinding(settings, \.markdownPDFRightMarginPoints, default: 52, minimum: 12),
                range: 12...144,
                step: 2,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Bottom Margin", default: "Bottom Margin"),
                value: optionalIntBinding(settings, \.markdownPDFBottomMarginPoints, default: 64, minimum: 12),
                range: 12...180,
                step: 2,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Base Font Size", default: "Base Font Size"),
                value: optionalIntBinding(settings, \.markdownPDFBaseFontSizePoints, default: 14, minimum: 10),
                range: 10...24,
                step: 1,
                suffix: " pt"
            )
            Toggle(
                AppLocalization.string("Show Page Numbers", default: "Show Page Numbers"),
                isOn: booleanBinding(settings, \.markdownPDFPageNumberEnabled, default: true)
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Page Number Font Size", default: "Page Number Font Size"),
                value: optionalIntBinding(settings, \.markdownPDFPageNumberFontSizePoints, default: 11, minimum: 8),
                range: 8...20,
                step: 1,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Page Number Horizontal Offset", default: "Page Number Horizontal Offset"),
                value: optionalIntBinding(settings, \.markdownPDFPageNumberHorizontalOffsetPoints, default: 0),
                range: -120...120,
                step: 2,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Page Number Vertical Offset", default: "Page Number Vertical Offset"),
                value: optionalIntBinding(settings, \.markdownPDFPageNumberVerticalOffsetPoints, default: 0),
                range: -80...80,
                step: 2,
                suffix: " pt"
            )
            Toggle(
                AppLocalization.string("Show Page Border", default: "Show Page Border"),
                isOn: booleanBinding(settings, \.markdownPDFPageBorderEnabled, default: true)
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Page Border Width", default: "Page Border Width"),
                value: optionalIntBinding(settings, \.markdownPDFPageBorderWidthPoints, default: 1, minimum: 0),
                range: 0...8,
                step: 1,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Page Border Inset", default: "Page Border Inset"),
                value: optionalIntBinding(settings, \.markdownPDFPageBorderInsetPoints, default: 18, minimum: 0),
                range: 0...72,
                step: 2,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Line Height", default: "Line Height"),
                value: optionalIntBinding(settings, \.markdownPDFLineHeightPercent, default: 145, minimum: 110),
                range: 110...220,
                step: 5,
                suffix: "%"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Paragraph Spacing", default: "Paragraph Spacing"),
                value: optionalIntBinding(settings, \.markdownPDFParagraphSpacingPoints, default: 10, minimum: 0),
                range: 0...36,
                step: 1,
                suffix: " pt"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Code Font Size", default: "Code Font Size"),
                value: optionalIntBinding(settings, \.markdownPDFCodeBlockFontSizePoints, default: 13, minimum: 8),
                range: 8...24,
                step: 1,
                suffix: " pt"
            )
            Text(AppLocalization.string("Renders Markdown directly into a PDF file inside the active project's workspace. The model can either pass Markdown text inline or point to a project-relative Markdown file so linked images resolve from disk. Page size, margins, and footer numbering come from this tool's settings.", default: "Renders Markdown directly into a PDF file inside the active project's workspace. The model can either pass Markdown text inline or point to a project-relative Markdown file so linked images resolve from disk. Page size, margins, and footer numbering come from this tool's settings."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .listDirectory:
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Default Entry Limit", default: "Default Entry Limit"),
                value: optionalIntBinding(settings, \.projectFileDirectoryDefaultResultLimit, default: 40, minimum: 1),
                range: 1...200,
                step: 1,
                suffix: nil
            )
            Text(AppLocalization.string("Controls how many files and folders the directory listing tool returns by default from the active project root or a selected project subfolder.", default: "Controls how many files and folders the directory listing tool returns by default from the active project root or a selected project subfolder."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .findFiles, .findTextInFiles:
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Default Result Limit", default: "Default Result Limit"),
                value: optionalIntBinding(settings, \.projectFileSearchDefaultResultLimit, default: 20, minimum: 1),
                range: 1...200,
                step: 1,
                suffix: nil
            )
            Text(AppLocalization.string("Used when the model searches file names or file contents inside the active project and omits an explicit limit.", default: "Used when the model searches file names or file contents inside the active project and omits an explicit limit."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .readFile:
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Default Line Limit", default: "Default Line Limit"),
                value: optionalIntBinding(settings, \.projectFileReadDefaultLineLimit, default: 200, minimum: 1),
                range: 1...1000,
                step: 10,
                suffix: nil
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Character Limit", default: "Character Limit"),
                value: optionalIntBinding(settings, \.projectFileReadMaxCharacterLimit, default: 12000, minimum: 500),
                range: 500...40000,
                step: 500,
                suffix: " chars"
            )
            Text(AppLocalization.string("Controls the default line window and truncation cap when the model reads a file from the active project.", default: "Controls the default line window and truncation cap when the model reads a file from the active project."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
            Text(AppLocalization.string("These tools can create or modify files only inside the active conversation's project folder. They cannot write outside the current project.", default: "These tools can create or modify files only inside the active conversation's project folder. They cannot write outside the current project."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .searchConversation:
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Default Result Limit", default: "Default Result Limit"),
                value: optionalIntBinding(settings, \.conversationSearchDefaultLimit, default: 4, minimum: 1),
                range: 1...20,
                step: 1,
                suffix: nil
            )
            Text(AppLocalization.string("Used when the model omits the optional limit argument for transcript search.", default: "Used when the model omits the optional limit argument for transcript search."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .conversationContext:
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Default Turn Count", default: "Default Turn Count"),
                value: optionalIntBinding(settings, \.conversationContextDefaultTurnCount, default: 6, minimum: 1),
                range: 1...24,
                step: 1,
                suffix: nil
            )
            Text(AppLocalization.string("Controls how many recent turns are included when the model does not provide a turn count.", default: "Controls how many recent turns are included when the model does not provide a turn count."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .webRequest:
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Timeout", default: "Timeout"),
                value: optionalIntBinding(settings, \.webRequestTimeoutSeconds, default: 20, minimum: 5),
                range: 5...120,
                step: 5,
                suffix: "s"
            )
            ToolIntegerAdjustmentRow(
                title: AppLocalization.string("Response Limit", default: "Response Limit"),
                value: optionalIntBinding(settings, \.webRequestMaxResponseCharacters, default: 4000, minimum: 200),
                range: 200...16000,
                step: 200,
                suffix: " chars"
            )
            Text(AppLocalization.string("These values cap the request duration and how much response text is returned to the model.", default: "These values cap the request duration and how much response text is returned to the model."))
                .font(.caption)
                .foregroundStyle(.secondary)

        case .localShellRuntime:
            NavigationLink {
                LocalShellRuntimeSettingsPage()
            } label: {
                Label(
                    AppLocalization.string("Open Local Shell Runtime Settings", default: "Open Local Shell Runtime Settings"),
                    systemImage: "terminal"
                )
            }

        case .appleReminders:
            AppleRemindersToolSettingsSection(settings: settings)
        case .appleCalendar:
            AppleCalendarToolSettingsSection(settings: settings)
        case .appleWallet:
            AppleWalletToolSettingsSection(settings: settings)
        case .divingFishMaimai:
            DivingFishMaimaiToolSettingsSection(settings: settings)

        case .currentDateTime, .currentLocation, .renameConversationTitle:
            EmptyView()
        }
    }

    private func toolEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        let keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?> = switch toolName {
        case .currentDateTime:
            \.currentDateTimeToolEnabled
        case .currentLocation:
            \.currentLocationToolEnabled
        case .deviceStatus:
            \.deviceStatusToolEnabled
        case .memory:
            \.memoryToolEnabled
        case .projectContext:
            \.projectContextToolEnabled
        case .workspaceBrowser:
            \.workspaceBrowserToolEnabled
        case .workspaceFileLink:
            \.workspaceFileLinkToolEnabled
        case .renderMarkdownPDF:
            \.renderMarkdownPDFToolEnabled
        case .searchConversation:
            \.searchConversationToolEnabled
        case .conversationContext:
            \.conversationContextToolEnabled
        case .renameConversationTitle:
            \.renameConversationTitleToolEnabled
        case .webRequest:
            \.webRequestToolEnabled
        case .localShellRuntime:
            \.localShellRuntimeToolEnabled
        case .appleReminders:
            \.appleRemindersToolEnabled
        case .appleCalendar:
            \.appleCalendarToolEnabled
        case .appleWallet:
            \.appleWalletToolEnabled
        case .divingFishMaimai:
            \.divingFishMaimaiToolEnabled
        case .listDirectory:
            \.listDirectoryToolEnabled
        case .findFiles:
            \.findFilesToolEnabled
        case .findTextInFiles:
            \.findTextInFilesToolEnabled
        case .readFile:
            \.readFileToolEnabled
        case .createFolder:
            \.createFolderToolEnabled
        case .createFile:
            \.createFileToolEnabled
        case .editFile:
            \.editFileToolEnabled
        case .replaceString:
            \.replaceStringToolEnabled
        case .applyPatch:
            \.applyPatchToolEnabled
        }

        return Binding(
            get: { settings[keyPath: keyPath] ?? defaultToolEnabledValue(toolName) },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func optionalIntBinding(
        _ settings: ModelServiceSettings,
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Int?>,
        default defaultValue: Int,
        minimum minimumValue: Int = .min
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

    private func markdownPDFPaperSizeBinding(_ settings: ModelServiceSettings) -> Binding<MarkdownPDFPaperSize> {
        Binding(
            get: {
                settings.markdownPDFPaperSizeRawValue
                    .flatMap(MarkdownPDFPaperSize.init(rawValue:))
                    ?? .a4
            },
            set: { newValue in
                settings.markdownPDFPaperSizeRawValue = newValue.rawValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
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
}

#if os(macOS)
struct ToolSettingsDetailWindowView: View {
    let toolRawValue: String

    var body: some View {
        if let toolName = AgentToolName.resolve(toolRawValue) {
            NavigationStack {
                if toolName == .localShellRuntime {
                    LocalShellRuntimeSettingsPage()
                } else {
                    ToolSettingsDetailPage(toolName: toolName)
                }
            }
        } else {
            ContentUnavailableView(
                AppLocalization.string("Tool Unavailable", default: "Tool Unavailable"),
                systemImage: "wrench.adjustable",
                description: Text(AppLocalization.string("This tool could not be resolved.", default: "This tool could not be resolved."))
            )
        }
    }
}
#endif
