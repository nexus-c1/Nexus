import SwiftUI
import AcknowList
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct AboutSettingsPage: View {
    let acknowledgements: [Acknow]
    var onDebugUnlocked: (() -> Void)? = nil
#if os(macOS)
    @Environment(\.openWindow) private var openWindow
#endif

    var body: some View {
        Form {
            Section {
                AboutHeaderSection(onDebugUnlocked: onDebugUnlocked)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 20, leading: 20, bottom: 20, trailing: 20))
                    .listRowBackground(Color.clear)
            }

            Section(AppLocalization.string("Policies", default: "Policies")) {
                policyRow
            }
            
            Section {
                openSourceLink(
                    title: AppLocalization.string("View on GitHub", default: "View on GitHub"),
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    url: "https://github.com/nexus-c1/Nexus"
                )
                openSourceLink(
                    title: AppLocalization.string("View License", default: "View License"),
                    systemImage: "doc.text",
                    url: "https://github.com/nexus-c1/Nexus/blob/main/LICENSE.txt"
                )
                openSourceLink(
                    title: AppLocalization.string("Report a Bug", default: "Report a Bug"),
                    systemImage: "ladybug",
                    url: "https://github.com/nexus-c1/Nexus/issues/new?template=bug_report.md"
                )
                openSourceLink(
                    title: AppLocalization.string("Suggest a New Feature", default: "Suggest a New Feature"),
                    systemImage: "lightbulb",
                    url: "https://github.com/nexus-c1/Nexus/issues/new?template=feature_request.md"
                )
                openSourceLink(
                    title: AppLocalization.string("Join Discussion", default: "Join Discussion"),
                    systemImage: "bubble.left.and.bubble.right",
                    url: "https://github.com/nexus-c1/Nexus/discussions"
                )
            } header: {
                Text(AppLocalization.string("Open Source", default: "Open Source"))
            } footer: {
                Text(AppLocalization.string("Nexus is open-source software.", default: "Nexus is open-source software."))
            }

            Section {
                acknowledgementsRow
            } header: {
                Text(AppLocalization.string("Resources", default: "Resources"))
            } footer: {
                Text(AppLocalization.string("Review the open-source libraries and frameworks included in Nexus.", default: "Review the open-source libraries and frameworks included in Nexus."))
            }
        }
        .formStyle(.grouped)
#if os(macOS)
        .frame(maxHeight: .infinity, alignment: .top)
        .scrollIndicators(.automatic)
#endif
        .navigationTitle(AppLocalization.string("About", default: "About"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    @ViewBuilder
    private var policyRow: some View {
#if os(macOS)
        Button {
            openWindow(id: "about-document", value: AboutDocumentKind.policies.rawValue)
        } label: {
            HStack {
                Label {
                    Text(AppLocalization.string("Policies", default: "Policies"))
                } icon: {
                    Image(systemName: "doc.text.magnifyingglass")
                        .frame(width: 20)
                }
                .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
#else
        NavigationLink {
            AboutDocumentPage(
                title: AppLocalization.string("Policies", default: "Policies"),
                subtitle: nil,
                sections: AboutDocumentKind.policies.sections
            )
        } label: {
            Label {
                Text(AppLocalization.string("Policies", default: "Policies"))
            } icon: {
                Image(systemName: "doc.text.magnifyingglass")
                    .frame(width: 20)
            }
        }
#endif
    }

    @ViewBuilder
    private var acknowledgementsRow: some View {
#if os(macOS)
        Button {
            openWindow(id: "about-acknowledgements")
        } label: {
            HStack {
                Label {
                    Text(AppLocalization.string("Open Source Acknowledgements", default: "Open Source Acknowledgements"))
                } icon: {
                    Image(systemName: "text.book.closed")
                        .frame(width: 20)
                }
                .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
#else
        NavigationLink {
            AcknowListSwiftUIView(
                acknowledgements: acknowledgements
            )
            .navigationTitle(AppLocalization.string("Open Source Acknowledgements", default: "Open Source Acknowledgements"))
        } label: {
            Label {
                Text(AppLocalization.string("Open Source Acknowledgements", default: "Open Source Acknowledgements"))
            } icon: {
                Image(systemName: "text.book.closed")
                    .frame(width: 20)
            }
        }
#endif
    }

    @ViewBuilder
    private func openSourceLink(title: String, systemImage: String, url urlString: String) -> some View {
        if let url = URL(string: urlString) {
            Button {
#if os(macOS)
                NSWorkspace.shared.open(url)
#elseif os(iOS)
                UIApplication.shared.open(url)
#endif
            } label: {
                HStack {
                    Label {
                        Text(title)
                    } icon: {
                        Image(systemName: systemImage)
                            .frame(width: 20)
                    }
                    .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private struct AboutHeaderSection: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppSetupStateStore.debugUnlockedKey) private var debugUnlocked = false
    @State private var debugTapCount = 0

    let onDebugUnlocked: (() -> Void)?

    private var appDisplayName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nonEmpty
        ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nonEmpty
        ?? AppLocalization.string("Nexus", default: "Nexus")
    }

    private var versionText: String {
        AppLocalization.format(
            "Version %@ (%@)",
            default: "Version %@ (%@)",
            AppDevice.appVersion,
            AppDevice.buildNumber
        )
    }

    var body: some View {
        VStack(alignment: contentAlignment, spacing: 12) {
            AboutAppIconView()
                .onTapGesture {
                    debugTapCount += 1
                    if debugTapCount >= 10 {
                        debugUnlocked = true
                        debugTapCount = 0
                        onDebugUnlocked?()
                    }
                }

            Text(appDisplayName)
                .font(.title2.weight(.semibold))

            Text(versionText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
        .padding(20)
    }

    private var headerCardColor: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.06)
    }

    private var contentAlignment: HorizontalAlignment {
#if os(macOS)
        .leading
#else
        .center
#endif
    }

    private var frameAlignment: Alignment {
#if os(macOS)
        .leading
#else
        .center
#endif
    }

    private var textAlignment: TextAlignment {
#if os(macOS)
        .leading
#else
        .center
#endif
    }
}

struct AboutAppIconView: View {
    var body: some View {
        Group {
            if let iconImage {
                iconImage
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .padding(14)
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var iconImage: Image? {
#if os(macOS)
        Image(nsImage: NSApplication.shared.applicationIconImage)
#elseif os(iOS)
        guard
            let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
            let primaryIcon = icons["CFBundlePrimaryIcon"] as? [String: Any],
            let iconFiles = primaryIcon["CFBundleIconFiles"] as? [String],
            let iconName = iconFiles.last,
            let image = UIImage(named: iconName)
        else {
            return nil
        }

        return Image(uiImage: image)
#else
        nil
#endif
    }
}

enum AboutDocumentKind: String {
    case policies

    var title: String {
        switch self {
        case .policies:
            AppLocalization.string("Policies", default: "Policies")
        }
    }

    var subtitle: String {
        switch self {
        case .policies:
            ""
        }
    }

    var sections: [AboutDocumentSection] {
        switch self {
        case .policies:
            [
                AboutDocumentSection(
                    title: AppLocalization.string("User Policy", default: "User Policy"),
                    paragraphs: AboutCopy.userPolicyParagraphs
                ),
                AboutDocumentSection(
                    title: AppLocalization.string("Privacy Policy", default: "Privacy Policy"),
                    paragraphs: AboutCopy.privacyPolicyParagraphs
                )
            ]
        }
    }
}

struct AboutDocumentSection {
    let title: String
    let paragraphs: [String]
}

private struct AboutDocumentPage: View {
    let title: String
    let subtitle: String?
    let sections: [AboutDocumentSection]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let subtitle, subtitle.isEmpty == false {
                    Text(subtitle)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }

                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(section.title)
                            .font(.title3.weight(.semibold))

                        ForEach(Array(section.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                            Text(paragraph)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .navigationTitle(title)
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

#if os(macOS)
struct AboutDocumentWindowView: View {
    let kindRawValue: String

    var body: some View {
        if let kind = AboutDocumentKind(rawValue: kindRawValue) {
            NavigationStack {
                AboutDocumentPage(
                    title: kind.title,
                    subtitle: kind.subtitle,
                    sections: kind.sections
                )
            }
        } else {
            ContentUnavailableView(
                AppLocalization.string("Document Unavailable", default: "Document Unavailable"),
                systemImage: "doc.text",
                description: Text(
                    AppLocalization.string(
                        "No document was provided for this window.",
                        default: "No document was provided for this window."
                    )
                )
            )
        }
    }
}

struct AboutAcknowledgementsWindowView: View {
    let acknowledgements: [Acknow]

    var body: some View {
        NavigationStack {
            AcknowListSwiftUIView(
                acknowledgements: acknowledgements
            )
            .navigationTitle(AppLocalization.string("Open Source Acknowledgements", default: "Open Source Acknowledgements"))
        }
    }
}
#endif

private enum AboutCopy {
    static var userPolicyParagraphs: [String] {
        [
            AppLocalization.string(
                "Nexus is designed to help you draft, organize, and continue AI-assisted conversations. You remain responsible for the prompts, files, and actions you choose to provide.",
                default: "Nexus is designed to help you draft, organize, and continue AI-assisted conversations. You remain responsible for the prompts, files, and actions you choose to provide."
            ),
            AppLocalization.string(
                "Review generated output before relying on it. Responses may be incomplete, outdated, or incorrect, especially for legal, medical, financial, or security-sensitive work.",
                default: "Review generated output before relying on it. Responses may be incomplete, outdated, or incorrect, especially for legal, medical, financial, or security-sensitive work."
            ),
            AppLocalization.string(
                "Use Nexus lawfully and respectfully. Do not use the app to harm others, misuse data, evade platform safeguards, or violate the rights of other people or services.",
                default: "Use Nexus lawfully and respectfully. Do not use the app to harm others, misuse data, evade platform safeguards, or violate the rights of other people or services."
            ),
            AppLocalization.string(
                "When you enable tools, skills, external providers, or device integrations, allow access only to resources you trust and intend to share.",
                default: "When you enable tools, skills, external providers, or device integrations, allow access only to resources you trust and intend to share."
            )
        ]
    }

    static var privacyPolicyParagraphs: [String] {
        [
            AppLocalization.string(
                "Nexus is designed to keep conversations and settings on your device unless you enable a feature that exchanges data with another service.",
                default: "Nexus is designed to keep conversations and settings on your device unless you enable a feature that exchanges data with another service."
            ),
            AppLocalization.string(
                "If you turn on iCloud sync, nearby transfer, notifications, tools, skills, or external model providers, the related data required for those features may be processed by Apple or the providers you selected.",
                default: "If you turn on iCloud sync, nearby transfer, notifications, tools, skills, or external model providers, the related data required for those features may be processed by Apple or the providers you selected."
            ),
            AppLocalization.string(
                "You can review permissions, connected providers, and optional integrations at any time in Settings.",
                default: "You can review permissions, connected providers, and optional integrations at any time in Settings."
            )
        ]
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
