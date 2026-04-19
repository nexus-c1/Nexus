import SwiftUI

struct OOBEFinishPage: View {
    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 40)

            Text(AppLocalization.string("Hello", default: "Hello"))
                .font(.system(size: 84, weight: .light, design: .rounded))
                .italic()
                .multilineTextAlignment(.center)

            Text(AppLocalization.string("Nexus is ready. Continue to enter the app and start your first conversation.", default: "Nexus is ready. Continue to enter the app and start your first conversation."))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            Spacer(minLength: 40)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }
}
