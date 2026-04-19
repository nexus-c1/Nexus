import SwiftUI

struct OOBEPageContainer<Content: View>: View {
    let icon: OOBEPageIcon
    let title: String
    let subtitle: String
    let onIconTap: (() -> Void)?
    @ViewBuilder let content: Content

    init(
        icon: OOBEPageIcon,
        title: String,
        subtitle: String,
        onIconTap: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.onIconTap = onIconTap
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            iconView

            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.largeTitle.weight(.semibold))

                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
                .font(.body)
        }
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .appIcon:
            AboutAppIconView()
                .frame(width: 88, height: 88)
                .onTapGesture {
                    onIconTap?()
                }
        case let .system(name):
            Image(systemName: name)
                .font(.system(size: 30, weight: .semibold))
                .frame(width: 72, height: 72)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.secondary.opacity(0.12))
                )
                .onTapGesture {
                    onIconTap?()
                }
        }
    }
}

enum OOBEPageIcon {
    case appIcon
    case system(String)
}

struct OOBEFeatureRow: View {
    let title: String
    let description: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            Text(description)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
    }
}
