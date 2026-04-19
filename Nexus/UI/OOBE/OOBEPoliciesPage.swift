import SwiftUI

struct OOBEPoliciesPage: View {
    @Binding var isAccepted: Bool

    var body: some View {
        OOBEPageContainer(
            icon: .system("checkmark.seal.text.page"),
            title: AppLocalization.string("Policies", default: "Policies"),
            subtitle: AppLocalization.string("Review the policies that apply to Nexus before you continue.", default: "Review the policies that apply to Nexus before you continue.")
        ) {
            VStack(alignment: .leading, spacing: 20) {
                Text(AppLocalization.string("Nexus stores the preferences you choose here on this device. Some features can also sync your configuration and chat data when you enable continuity services.", default: "Nexus stores the preferences you choose here on this device. Some features can also sync your configuration and chat data when you enable continuity services."))
                    .foregroundStyle(.secondary)

                policySections

                Toggle(
                    AppLocalization.string("I have read and accept the policies for Nexus.", default: "I have read and accept the policies for Nexus."),
                    isOn: $isAccepted
                )
            }
        }
    }

    private var policySections: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(AboutDocumentKind.policies.sections.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: 10) {
                    Text(section.title)
                        .font(.headline)

                    ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )
            }
        }
    }
}
