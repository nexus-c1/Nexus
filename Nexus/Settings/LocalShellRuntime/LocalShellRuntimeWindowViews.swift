import SwiftUI

#if os(macOS)
struct LocalShellRuntimeSettingsWindowView: View {
    var body: some View {
        NavigationStack {
            LocalShellRuntimeSettingsPage()
        }
    }
}

struct LocalShellRuntimeConsoleWindowView: View {
    var body: some View {
        NavigationStack {
            LocalShellRuntimeConsolePage()
        }
    }
}
#endif
