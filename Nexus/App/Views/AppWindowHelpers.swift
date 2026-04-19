import SwiftUI
import SwiftData
import Combine
#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
import WatchConnectivity
#endif
#if os(macOS)
import AppKit
#endif

#if os(macOS)
@MainActor
final class SettingsWindowFocusCoordinator: ObservableObject {
    static let shared = SettingsWindowFocusCoordinator()

    weak var settingsWindow: NSWindow?

    func registerSettingsWindow(_ window: NSWindow) {
        settingsWindow = window
    }

    func restoreSettingsWindowFocus() {
        guard let settingsWindow else {
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow.makeKeyAndOrderFront(nil)
    }
}

struct SettingsWindowRegistrationModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.background(WindowObserverView { window in
            SettingsWindowFocusCoordinator.shared.registerSettingsWindow(window)
        })
    }
}

struct RestoreSettingsWindowFocusOnDisappearModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.onDisappear {
            SettingsWindowFocusCoordinator.shared.restoreSettingsWindowFocus()
        }
    }
}

struct WindowObserverView: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                onResolve(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                onResolve(window)
            }
        }
    }
}

struct WindowToolbarConfigurationModifier: ViewModifier {
    let toolbarIdentifier: String

    func body(content: Content) -> some View {
        content.background(
            WindowObserverView { window in
                guard let toolbar = window.toolbar else {
                    return
                }

                toolbar.allowsUserCustomization = true
                toolbar.autosavesConfiguration = true
            }
        )
    }
}
#endif

#if !os(macOS)
struct SetupCompletionTransitionHost<MainContent: View, SetupContent: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    let isCompleted: Bool
    @ViewBuilder let mainContent: () -> MainContent
    @ViewBuilder let setupContent: () -> SetupContent

    @State private var showsMainContent = false
    @State private var keepsSetupVisible = false
    @State private var whiteFlashOpacity = 0.0

    var body: some View {
        ZStack {
            if showsMainContent {
                mainContent()
            }

            if showsSetupLayer {
                setupContent()
                    .zIndex(1)
            }

            flashColor
                .ignoresSafeArea()
                .opacity(whiteFlashOpacity)
                .allowsHitTesting(false)
                .zIndex(2)
        }
        .onAppear {
            configureInitialState()
        }
        .onChange(of: isCompleted) { _, completed in
            if completed {
                startCompletionFlash()
            } else {
                resetToSetupState()
            }
        }
    }

    private var showsSetupLayer: Bool {
        isCompleted == false || keepsSetupVisible
    }

    private func configureInitialState() {
        if isCompleted {
            showsMainContent = true
            keepsSetupVisible = false
            whiteFlashOpacity = 0
        } else {
            resetToSetupState()
        }
    }

    private func resetToSetupState() {
        showsMainContent = false
        keepsSetupVisible = true
        whiteFlashOpacity = 0
    }

    private func startCompletionFlash() {
        keepsSetupVisible = true
        showsMainContent = false
        whiteFlashOpacity = 0

        withAnimation(.easeIn(duration: 0.18)) {
            whiteFlashOpacity = 1
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard isCompleted else { return }

            showsMainContent = true
            keepsSetupVisible = false

            withAnimation(.easeOut(duration: 0.26)) {
                whiteFlashOpacity = 0
            }
        }
    }

    private var flashColor: Color {
        colorScheme == .dark ? .black : .white
    }
}
#endif

struct SharedAppEnvironmentModifier: ViewModifier {
    let chatTransferController: ChatTransferController
    let appSetupStateStore: AppSetupStateStore
    let appIntentRoutingController: NexusAppIntentRoutingController
    let conversationCommandController: ConversationCommandController
    let conversationSessionController: ConversationSessionController
    let continuitySettingsStore: ContinuitySettingsStore
    let nearbyLiveStateService: NearbyLiveStateService
    let iCloudDriveSyncService: ICloudDriveSyncService
    let shellCommandApprovalStore: ShellCommandApprovalStore
    let continuedProcessingTaskController: ContinuedProcessingTaskController
    let localRuntimeResidencyController: OnDeviceModelResidencyController
    let locale: Locale

    func body(content: Content) -> some View {
        content
            .environmentObject(chatTransferController)
            .environmentObject(appSetupStateStore)
            .environmentObject(appIntentRoutingController)
            .environmentObject(conversationCommandController)
            .environmentObject(conversationSessionController)
            .environmentObject(continuitySettingsStore)
            .environmentObject(nearbyLiveStateService)
            .environmentObject(iCloudDriveSyncService)
            .environmentObject(shellCommandApprovalStore)
            .environmentObject(continuedProcessingTaskController)
            .environmentObject(localRuntimeResidencyController)
            .environment(\.locale, locale)
    }
}

struct SetupRequiredPlaceholderView: View {
    var body: some View {
        ContentUnavailableView(
            AppLocalization.string("Finish Setup First", default: "Finish Setup First"),
            systemImage: "sparkles.rectangle.stack",
            description: Text(AppLocalization.string("Complete the Nexus setup flow before opening this part of the app.", default: "Complete the Nexus setup flow before opening this part of the app."))
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if os(macOS)
@available(macOS 14.0, *)
struct AboutMenuCommands: Commands {
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button {
                UserDefaults.standard.set(
                    SettingsView.MacSettingsTab.about.rawValue,
                    forKey: SettingsView.macSettingsTabStorageKey
                )
                openSettings()
            } label: {
                Label("About Nexus", systemImage: "info.circle")
            }
        }
    }
}
#endif
