import SwiftUI

struct OOBEWelcomePage: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var appSetupStateStore: AppSetupStateStore
    @State private var debugTapCount = 0

    var body: some View {
        OOBEPageContainer(
            icon: .appIcon,
            title: AppLocalization.string("Welcome to Nexus", default: "Welcome to Nexus"),
            subtitle: AppLocalization.string("Nexus brings local and cloud LLM providers, skills, tools, history, and cross-device conversation workflows into one app.", default: "Nexus brings local and cloud LLM providers, skills, tools, history, and cross-device conversation workflows into one app."),
            onIconTap: handleIconTap
        ) {
            Text(AppLocalization.string("This setup only covers the essentials. You can fine-tune prompts, workshop packages, tools, and advanced runtime controls later in Settings.", default: "This setup only covers the essentials. You can fine-tune prompts, workshop packages, tools, and advanced runtime controls later in Settings."))
                .foregroundStyle(.secondary)
        }
    }

    private func handleIconTap() {
        debugTapCount += 1
        guard debugTapCount >= 10 else {
            return
        }

        debugTapCount = 0
        appSetupStateStore.unlockDebug()
        openWindow(id: "debug-settings")
    }
}
