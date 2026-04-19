import SwiftUI

struct OOBEBehaviorPage: View {
    @Binding var chatNamingMode: ChatNamingMode
    @Binding var nodeNamingEnabled: Bool

    var body: some View {
        OOBEPageContainer(
            icon: .system("slider.horizontal.3"),
            title: AppLocalization.string("Essentials for Behaviour", default: "Essentials for Behaviour"),
            subtitle: AppLocalization.string("Choose the core naming and prompt behavior you want before you start chatting.", default: "Choose the core naming and prompt behavior you want before you start chatting.")
        ) {
            VStack(alignment: .leading, spacing: 18) {
                LabeledContent(AppLocalization.string("Chat Naming", default: "Chat Naming")) {
                    Picker("", selection: $chatNamingMode) {
                        ForEach(ChatNamingMode.allCases, id: \.rawValue) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                Text(chatNamingMode.description)
                    .foregroundStyle(.secondary)

                Toggle(
                    AppLocalization.string("Node Naming", default: "Node Naming"),
                    isOn: $nodeNamingEnabled
                )

                OOBEFeatureRow(
                    title: AppLocalization.string("Prompt Management", default: "Prompt Management"),
                    description: AppLocalization.string("System prompts, downloaded prompt packages, and advanced prompt managers stay available later in Settings.", default: "System prompts, downloaded prompt packages, and advanced prompt managers stay available later in Settings.")
                )
            }
        }
    }
}
