import SwiftUI

struct OOBEAssistantNamePage: View {
    @Binding var assistantName: String

    var body: some View {
        OOBEPageContainer(
            icon: .system("sparkles"),
            title: AppLocalization.string("Name the Assistant", default: "Name the Assistant"),
            subtitle: AppLocalization.string("Choose how you want Nexus to refer to the assistant during chats.", default: "Choose how you want Nexus to refer to the assistant during chats.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextField(
                    AppLocalization.string("Assistant Name", default: "Assistant Name"),
                    text: $assistantName
                )
                .textFieldStyle(.roundedBorder)

                Text(AppLocalization.string("Leave this blank if you want Nexus to keep using its default assistant name in prompts and generated replies.", default: "Leave this blank if you want Nexus to keep using its default assistant name in prompts and generated replies."))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
