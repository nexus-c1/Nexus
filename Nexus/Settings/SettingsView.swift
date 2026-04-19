import SwiftUI
import SwiftData
import OSLog
import AcknowList
#if canImport(FoundationModels)
import FoundationModels
#endif

struct SettingsView: View {
    static let logger = Logger(subsystem: "com.nexus.NexusClientSoftware", category: "OpenAIModelFetch")

#if os(macOS)
    enum MacSettingsTab: String, Hashable {
        case general
        case behaviour
        case skills
        case workshop
        case archive
        case storage
        case continuity
        case tools
        case history
        case provider
        case localRuntime
        case about
    }
#endif

    @AppStorage(AppLanguage.storageKey) var selectedAppLanguageCode = AppLanguage.system.rawValue
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var continuitySettingsStore: ContinuitySettingsStore
    @EnvironmentObject var iCloudDriveSyncService: ICloudDriveSyncService
    @EnvironmentObject var nearbyLiveStateService: NearbyLiveStateService
#if os(macOS)
    @Environment(\.openWindow) var openWindow
#endif
#if !os(macOS)
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
#endif
    @Query var records: [ModelServiceSettings]
    @Query(sort: \DevicePeerState.lastSeenAt, order: .reverse) private var devicePeerStates: [DevicePeerState]
    @Query var workshopPromptPackages: [WorkshopPromptPackage]
    @Query(sort: [SortDescriptor(\LocalRuntimeProviderSource.sortOrder), SortDescriptor(\LocalRuntimeProviderSource.createdAt)]) var localRuntimeSources: [LocalRuntimeProviderSource]
    @Query(sort: [SortDescriptor(\LocalRuntimeModelAsset.updatedAt, order: .reverse)]) var localRuntimeModels: [LocalRuntimeModelAsset]

    @State var loadError: String?
    @State var availableOpenAIModels: [String] = []
    @State var isLoadingOpenAIModels = false
    @State var openAIModelLoadError: String?
    @State var providerVerificationState: ProviderVerificationState = .idle
    @State var lastVerifiedProviderSignature: String?
    @State private var isShowingDebugSettings = false
#if os(macOS)
    static let macSettingsTabStorageKey = "selected-mac-settings-tab"
    @AppStorage(Self.macSettingsTabStorageKey) var selectedMacSettingsTabRawValue = MacSettingsTab.general.rawValue
    @State var isSystemPromptEditorOpen = false
    @State var isChatNamingPromptEditorOpen = false
    @State var isNodeNamingPromptEditorOpen = false
#endif

    var body: some View {
#if os(macOS)
        macOSSettingsContent
            .task {
                ensureSettings()
            }
            .task(id: openAIModelFetchKey) {
                await refreshOpenAIModelsIfNeeded()
            }
#else
        iosSettingsContent
            .task {
                ensureSettings()
            }
            .task(id: openAIModelFetchKey) {
                await refreshOpenAIModelsIfNeeded()
            }
#endif
    }

#if os(macOS)
    private var macOSSettingsContent: some View {
        TabView(selection: selectedMacSettingsTabBinding) {
            macOSGeneralTab
                .tabItem {
                    Label(AppLocalization.string("General", default: "General"), systemImage: "gearshape")
                }
                .tag(MacSettingsTab.general)

            macOSBehaviourTab
                .tabItem {
                    Label(AppLocalization.string("Behaviour", default: "Behaviour"), systemImage: "slider.horizontal.3")
                }
                .tag(MacSettingsTab.behaviour)

            SkillSettingsPage(wrapsInNavigationStack: true)
                .tabItem {
                    Label(AppLocalization.string("Skills", default: "Skills"), systemImage: "sparkles")
                }
                .tag(MacSettingsTab.skills)

            WorkshopSettingsPage()
                .tabItem {
                    Label(AppLocalization.string("Workshop", default: "Workshop"), systemImage: "shippingbox")
                }
                .tag(MacSettingsTab.workshop)

            ArchiveSettingsPage(wrapsInNavigationStack: true)
                .tabItem {
                    Label(AppLocalization.string("Archive", default: "Archive"), systemImage: "archivebox")
                }
                .tag(MacSettingsTab.archive)

            StorageSettingsPage(wrapsInNavigationStack: true)
                .tabItem {
                    Label(AppLocalization.string("Storage", default: "Storage"), systemImage: "internaldrive")
                }
                .tag(MacSettingsTab.storage)

            macOSContinuityTab
                .tabItem {
                    Label(AppLocalization.string("Continuity", default: "Continuity"), systemImage: "arrow.trianglehead.2.clockwise.rotate.90.icloud")
                }
                .tag(MacSettingsTab.continuity)

            ToolSettingsPage(wrapsInNavigationStack: false)
                .tabItem {
                    Label(AppLocalization.string("Tools", default: "Tools"), systemImage: "wrench.and.screwdriver")
                }
                .tag(MacSettingsTab.tools)

            HistorySettingsPage(wrapsInNavigationStack: true)
                .tabItem {
                    Label(AppLocalization.string("History", default: "History"), systemImage: "clock.arrow.circlepath")
                }
                .tag(MacSettingsTab.history)

            macOSProviderTab
                .tabItem {
                    Label(AppLocalization.string("LLM Provider", default: "LLM Provider"), systemImage: "brain.head.profile")
                }
                .tag(MacSettingsTab.provider)

            OnDeviceModelsSettingsPage(wrapsInNavigationStack: true)
                .tabItem {
                    Label(AppLocalization.string("On-Device Models", default: "On-Device Models"), systemImage: "cpu")
                }
                .tag(MacSettingsTab.localRuntime)

            macOSAboutTab
                .tabItem {
                    Label(AppLocalization.string("About", default: "About"), systemImage: "info.circle")
                }
                .tag(MacSettingsTab.about)

        }
        .scenePadding()
        .frame(minWidth: 640, idealWidth: 720, minHeight: 420, idealHeight: 520)
    }

    private var selectedMacSettingsTabBinding: Binding<MacSettingsTab> {
        Binding(
            get: { MacSettingsTab(rawValue: selectedMacSettingsTabRawValue) ?? .general },
            set: { selectedMacSettingsTabRawValue = $0.rawValue }
        )
    }
    private var macOSAboutTab: some View {
        NavigationStack {
            AboutSettingsPage(
                acknowledgements: bundledAcknowledgements,
                onDebugUnlocked: {
                    openWindow(id: "debug-settings")
                }
            )
        }
    }


 #endif

#if os(macOS)
    private var isCompactIOSLayout: Bool {
        false
    }
#else
    private var isCompactIOSLayout: Bool {
        horizontalSizeClass == .compact
    }
#endif

#if !os(macOS)
    private var iosSettingsContent: some View {
        NavigationStack {
            Group {
                if let settings {
                    List {
                        Section {
                            NavigationLink {
                                iosGeneralPage
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("General", default: "General"),
                                    subtitle: AppLocalization.string(
                                        "Language and app presentation.",
                                        default: "Language and app presentation."
                                    )
                                )
                            }

                            NavigationLink {
                                iosContinuityPage
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Continuity", default: "Continuity"),
                                    subtitle: AppLocalization.string(
                                        "Handoff, nearby discovery, and iCloud sync.",
                                        default: "Handoff, nearby discovery, and iCloud sync."
                                    )
                                )
                            }

                            NavigationLink {
                                iosBehaviourPage(settings: settings)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Behaviour", default: "Behaviour"),
                                    subtitle: AppLocalization.string(
                                        "Prompt managers, naming behavior, and temperatures.",
                                        default: "Prompt managers, naming behavior, and temperatures."
                                    )
                                )
                            }

                            NavigationLink {
                                SkillSettingsPage(wrapsInNavigationStack: false)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Skills", default: "Skills"),
                                    subtitle: AppLocalization.string(
                                        "Download skills and choose which ones Nexus can use.",
                                        default: "Download skills and choose which ones Nexus can use."
                                    )
                                )
                            }

                            NavigationLink {
                                WorkshopSettingsPage()
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Workshop", default: "Workshop"),
                                    subtitle: AppLocalization.string(
                                        "Configure the Nexus Workshop feed URL.",
                                        default: "Configure the Nexus Workshop feed URL."
                                    )
                                )
                            }

                            NavigationLink {
                                ArchiveSettingsPage(wrapsInNavigationStack: false)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Archive", default: "Archive"),
                                    subtitle: AppLocalization.string(
                                        "Review chats you archived and move them back when needed.",
                                        default: "Review chats you archived and move them back when needed."
                                    )
                                )
                            }

                            NavigationLink {
                                StorageSettingsPage(wrapsInNavigationStack: false)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Storage", default: "Storage"),
                                    subtitle: AppLocalization.string(
                                        "See what is using local space, including chats, local models, cache, and downloads.",
                                        default: "See what is using local space, including chats, local models, cache, and downloads."
                                    )
                                )
                            }

                            NavigationLink {
                                iosProviderPage(settings: settings)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("LLM Provider", default: "LLM Provider"),
                                    subtitle: settings.activeSource.displayName
                                )
                            }

                            NavigationLink {
                                OnDeviceModelsSettingsPage(wrapsInNavigationStack: false)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("On-Device Models", default: "On-Device Models"),
                                    subtitle: AppLocalization.string(
                                        "Manage downloaded GGUF models and the in-app on-device models library.",
                                        default: "Manage downloaded GGUF models and the in-app on-device models library."
                                    )
                                )
                            }

                            NavigationLink {
                                ToolSettingsPage(wrapsInNavigationStack: false)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("Tools", default: "Tools"),
                                    subtitle: AppLocalization.string(
                                        "Enable tools, tune limits, or disable tool use entirely.",
                                        default: "Enable tools, tune limits, or disable tool use entirely."
                                    )
                                )
                            }

                            NavigationLink {
                                HistorySettingsPage(wrapsInNavigationStack: false)
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("History", default: "History"),
                                    subtitle: AppLocalization.string(
                                        "Audit trail for LLM calls and tool execution.",
                                        default: "Audit trail for LLM calls and tool execution."
                                    )
                                )
                            }

                            NavigationLink {
                                iosAboutPage
                            } label: {
                                iosSettingsRow(
                                    title: AppLocalization.string("About", default: "About"),
                                    subtitle: AppLocalization.string(
                                        "App information, policies, and acknowledgements.",
                                        default: "App information, policies, and acknowledgements."
                                    )
                                )
                            }
                        }
                    }
                } else {
                    unavailableSettingsContent
                }
            }
            .navigationTitle(AppLocalization.string("Settings", default: "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $isShowingDebugSettings) {
                NavigationStack {
                    DebugSettingsPage()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(AppLocalization.string("Close Settings", default: "Close Settings"))
                }
            }
        }
    }
    private var iosAboutPage: some View {
        AboutSettingsPage(
            acknowledgements: bundledAcknowledgements,
            onDebugUnlocked: {
                isShowingDebugSettings = true
            }
        )
    }

    func iosSettingsRow(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
#endif

    private var bundledAcknowledgements: [Acknow] {
        OpenSourceAcknowledgements.acknowledgements
    }

    static var bundledAcknowledgements: [Acknow] {
        OpenSourceAcknowledgements.acknowledgements
    }
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalization.string("Model Settings", default: "Model Settings"))
                    .font(.title3.weight(.semibold))
                Text(AppLocalization.string("Configure the active provider, credentials, base URL, and model selection.", default: "Configure the active provider, credentials, base URL, and model selection."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

#if !os(macOS)
            Spacer(minLength: 12)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassEffect()
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help(AppLocalization.string("Close Settings", default: "Close Settings"))
            .modifier(SettingsCircularButtonModifier(tint: .secondary))
#endif
        }
        .padding(.horizontal, isCompactIOSLayout ? 16 : 20)
        .padding(.vertical, isCompactIOSLayout ? 12 : 14)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var content: some View {
        if let settings {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    settingsCard(title: AppLocalization.string("Active Provider", default: "Active Provider"), description: activeProviderDescription(for: settings.activeSource)) {
                        Picker(AppLocalization.string("Source", default: "Source"), selection: binding(\.activeSource, default: .openAICompatibleHTTP)) {
                            ForEach(ModelServiceSource.allCases, id: \.rawValue) { source in
                                Text(source.displayName).tag(source)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    providerCard(for: settings)
                }
                .padding(isCompactIOSLayout ? 16 : 20)
            }
            .background(Color.secondary.opacity(0.06))
        } else {
            unavailableSettingsContent
        }
    }

    var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    var peerStatesExcludingCurrentDevice: [DevicePeerState] {
        devicePeerStates.filter { $0.deviceID != AppDevice.currentID }
    }

    private var selectedAppLanguage: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(rawValue: selectedAppLanguageCode) ?? .system },
            set: { selectedAppLanguageCode = $0.rawValue }
        )
    }

    var languagePicker: some View {
        Picker(AppLocalization.string("App Language", default: "App Language"), selection: selectedAppLanguage) {
            ForEach(AppLanguage.allCases) { language in
                Text(language.pickerDisplayName).tag(language)
            }
        }
    }

}
