import SwiftUI

struct OOBEUserNamePage: View {
    @Binding var userName: String

    var body: some View {
        OOBEPageContainer(
            icon: .system("person.crop.circle"),
            title: AppLocalization.string("Tell Nexus What to Call You", default: "Tell Nexus What to Call You"),
            subtitle: AppLocalization.string("This helps Nexus address you consistently in prompts and suggestions.", default: "This helps Nexus address you consistently in prompts and suggestions.")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextField(
                    AppLocalization.string("Your Name", default: "Your Name"),
                    text: $userName
                )
                .textFieldStyle(.roundedBorder)

                Text(AppLocalization.string("You can change either name later from the Personalization section in Behaviour settings.", default: "You can change either name later from the Personalization section in Behaviour settings."))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
