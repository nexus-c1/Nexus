import SwiftUI
import SwiftData

struct ToolSettingsPage: View {
    let wrapsInNavigationStack: Bool

    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif

    var body: some View {
        Group {
            if wrapsInNavigationStack {
                NavigationStack {
                    pageContent
                }
            } else {
                pageContent
            }
        }
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private var pageContent: some View {
        Group {
            if let settings {
                List {
                    Section(AppLocalization.string("General", default: "General")) {
                        Toggle(AppLocalization.string("Enable Tools", default: "Enable Tools"), isOn: toolsEnabledBinding(for: settings))

                        Text(toolsEnabledBinding(for: settings).wrappedValue
                             ? AppLocalization.string(
                                "Tools are available to supported providers when individual toggles remain enabled.",
                                default: "Tools are available to supported providers when individual toggles remain enabled."
                             )
                             : AppLocalization.string(
                                "All tool calls are disabled. Nexus falls back to a pure model request.",
                                default: "All tool calls are disabled. Nexus falls back to a pure model request."
                             ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Section {
                        ForEach(visibleTools, id: \.rawValue) { toolName in
                            toolRow(for: settings, toolName: toolName)
                        }
                    } header: {
                        Text(AppLocalization.string("Tools", default: "Tools"))
                    } footer: {
                        Text(
                            AppLocalization.string(
                                "Open a tool’s detail page to manage its default arguments and behavior.",
                                default: "Open a tool’s detail page to manage its default arguments and behavior."
                            )
                        )
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Tools Unavailable", default: "Tools Unavailable"),
                    systemImage: "wrench.and.screwdriver",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Tools", default: "Tools"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var visibleTools: [AgentToolName] {
        AgentToolName.allCases.filter(\.isSupportedOnCurrentPlatform)
    }

    @ViewBuilder
    private func toolRow(for settings: ModelServiceSettings, toolName: AgentToolName) -> some View {
#if os(macOS)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(toolName.displayName)
                Text(toolName.shortDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Toggle(isOn: toolEnabledBinding(for: settings, toolName: toolName)) {
                EmptyView()
            }
                .labelsHidden()
                .disabled(toolsEnabledBinding(for: settings).wrappedValue == false)

            Button {
                if toolName == .localShellRuntime {
                    openWindow(id: "local-shell-runtime-settings")
                } else {
                    openWindow(id: "tool-settings-detail", value: toolName.rawValue)
                }
            } label: {
                Image(systemName: "arrow.up.right.square")
            }
            .buttonStyle(.borderless)
            .help(AppLocalization.string("Open Tool Settings", default: "Open Tool Settings"))
        }
        .padding(.vertical, 2)
#else
        NavigationLink {
            if toolName == .localShellRuntime {
                LocalShellRuntimeSettingsPage()
            } else {
                ToolSettingsDetailPage(toolName: toolName)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(toolName.displayName)
                    Text(toolName.shortDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Toggle(isOn: toolEnabledBinding(for: settings, toolName: toolName)) {
                    EmptyView()
                }
                    .labelsHidden()
                    .disabled(toolsEnabledBinding(for: settings).wrappedValue == false)
            }
            .padding(.vertical, 2)
        }
#endif
    }

    private func toolsEnabledBinding(for settings: ModelServiceSettings) -> Binding<Bool> {
        Binding(
            get: { settings.toolsEnabled ?? true },
            set: { newValue in
                settings.toolsEnabled = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func toolEnabledBinding(for settings: ModelServiceSettings, toolName: AgentToolName) -> Binding<Bool> {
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
}
