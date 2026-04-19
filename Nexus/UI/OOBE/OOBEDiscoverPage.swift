import SwiftUI

struct OOBEDiscoverPage: View {
    var body: some View {
        OOBEPageContainer(
            icon: .system("shippingbox"),
            title: AppLocalization.string("Explore More Features", default: "Explore More Features"),
            subtitle: AppLocalization.string("Nexus includes extra capabilities you can manage later once setup is finished.", default: "Nexus includes extra capabilities you can manage later once setup is finished.")
        ) {
            VStack(alignment: .leading, spacing: 14) {
                OOBEFeatureRow(
                    title: AppLocalization.string("Skills", default: "Skills"),
                    description: AppLocalization.string("Download reusable instructions that help Nexus solve recurring tasks without mixing them into the tool list.", default: "Download reusable instructions that help Nexus solve recurring tasks without mixing them into the tool list.")
                )
                OOBEFeatureRow(
                    title: AppLocalization.string("Workshop", default: "Workshop"),
                    description: AppLocalization.string("Browse prompt and skill packages from the Nexus Workshop feed and install the ones you want.", default: "Browse prompt and skill packages from the Nexus Workshop feed and install the ones you want.")
                )
                OOBEFeatureRow(
                    title: AppLocalization.string("Behaviour", default: "Behaviour"),
                    description: AppLocalization.string("Fine-tune prompt managers, naming automation, temperatures, and personalization after setup.", default: "Fine-tune prompt managers, naming automation, temperatures, and personalization after setup.")
                )
            }
        }
    }
}
