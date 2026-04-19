import SwiftUI

struct WorkshopStoreTheme: Sendable {
    let heroGradient: [Color]
    let featureGradient: [Color]
    let backgroundGradient: [Color]
    let glyphGradient: [Color]
    let heroSymbol: String
    let featuredSymbol: String
}

func workshopBackgroundGradient(colors: [Color]) -> some View {
    LinearGradient(
        colors: colors,
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct WorkshopStoreStatusStyle {
    let title: String
    let prominentBackground: Color
    let regularBackground: Color
    let prominentForeground: Color
    let regularForeground: Color

    static func installState(_ state: SkillWorkshopInstallState) -> WorkshopStoreStatusStyle {
        switch state {
        case .notInstalled:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white,
                regularBackground: Color.blue.opacity(0.14),
                prominentForeground: .blue,
                regularForeground: .blue
            )
        case .installed:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white.opacity(0.18),
                regularBackground: Color.green.opacity(0.14),
                prominentForeground: .white,
                regularForeground: .green
            )
        case .edited:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white.opacity(0.18),
                regularBackground: Color.orange.opacity(0.16),
                prominentForeground: .white,
                regularForeground: .orange
            )
        case .updateAvailable:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white.opacity(0.18),
                regularBackground: Color.orange.opacity(0.16),
                prominentForeground: .white,
                regularForeground: .orange
            )
        }
    }

    static func installState(_ state: PromptWorkshopInstallState) -> WorkshopStoreStatusStyle {
        switch state {
        case .notInstalled:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white,
                regularBackground: Color.blue.opacity(0.14),
                prominentForeground: .blue,
                regularForeground: .blue
            )
        case .installed:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white.opacity(0.18),
                regularBackground: Color.green.opacity(0.14),
                prominentForeground: .white,
                regularForeground: .green
            )
        case .edited:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white.opacity(0.18),
                regularBackground: Color.orange.opacity(0.16),
                prominentForeground: .white,
                regularForeground: .orange
            )
        case .updateAvailable:
            WorkshopStoreStatusStyle(
                title: state.label,
                prominentBackground: .white.opacity(0.18),
                regularBackground: Color.orange.opacity(0.16),
                prominentForeground: .white,
                regularForeground: .orange
            )
        }
    }
}

struct WorkshopStorefrontPage<FeaturedCard: View, CatalogContent: View>: View {
    let theme: WorkshopStoreTheme
    let title: String
    let subtitle: String
    let caption: String
    let heroBadges: [String]
    let errorMessage: String?
    let isLoading: Bool
    let isEmpty: Bool
    let emptyTitle: String
    let emptySystemImage: String
    let featuredCard: FeaturedCard?
    @ViewBuilder let catalogContent: () -> CatalogContent

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                WorkshopHeroCard(
                    theme: theme,
                    title: title,
                    subtitle: subtitle,
                    caption: caption,
                    badges: heroBadges
                )

                if let errorMessage {
                    WorkshopErrorBanner(message: errorMessage)
                }

                if isLoading {
                    WorkshopLoadingCard(title: AppLocalization.string("Loading…", default: "Loading…"))
                } else if isEmpty {
                    WorkshopEmptyCard(title: emptyTitle, systemImage: emptySystemImage)
                } else {
                    if let featuredCard {
                        featuredCard
                    }
                    catalogContent()
                }
            }
            .padding(20)
            .frame(maxWidth: 920, alignment: .leading)
        }
        .background(
            LinearGradient(
                colors: theme.backgroundGradient,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
    }
}

struct WorkshopHeroCard: View {
    let theme: WorkshopStoreTheme
    let title: String
    let subtitle: String
    let caption: String
    let badges: [String]

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: theme.heroGradient,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.black.opacity(0.14), radius: 24, y: 16)

            VStack(alignment: .leading, spacing: 14) {
                Label(title, systemImage: theme.heroSymbol)
                    .font(.title.weight(.bold))

                Text(subtitle)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white.opacity(0.92))

                Text(caption)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.84))

                HStack(spacing: 10) {
                    ForEach(badges, id: \.self) { badge in
                        Text(badge)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.white.opacity(0.16), in: Capsule())
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(28)
        }
        .frame(minHeight: 220)
    }
}

struct WorkshopDetailHeroCard: View {
    let theme: WorkshopStoreTheme
    let title: String
    let subtitle: String
    let description: String
    let statusStyle: WorkshopStoreStatusStyle?
    let metadata: [String]

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: theme.heroGradient,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.black.opacity(0.14), radius: 24, y: 16)

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    WorkshopSymbolTile(symbol: theme.featuredSymbol, gradient: theme.glyphGradient)
                    Spacer(minLength: 16)
                    if let statusStyle {
                        WorkshopStatusBadge(style: statusStyle, prominent: true)
                    }
                }

                Text(title)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 6) {
                    Text(subtitle)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))

                    if description.isEmpty == false {
                        Text(description)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.84))
                    }
                }

                if metadata.isEmpty == false {
                    HStack(spacing: 10) {
                        ForEach(metadata, id: \.self) { item in
                            WorkshopMetadataPill(text: item, prominent: true)
                        }
                    }
                }
            }
            .padding(28)
        }
        .frame(minHeight: 240)
    }
}

struct WorkshopFeaturedCard<MetadataContent: View, Destination: View>: View {
    let theme: WorkshopStoreTheme
    let eyebrow: String
    let title: String
    let description: String
    let statusStyle: WorkshopStoreStatusStyle
    @ViewBuilder let metadata: () -> MetadataContent
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: theme.featureGradient,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: Color.black.opacity(0.12), radius: 22, y: 14)

                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        WorkshopSymbolTile(
                            symbol: theme.featuredSymbol,
                            gradient: theme.glyphGradient
                        )
                        Spacer(minLength: 16)
                        WorkshopStatusBadge(style: statusStyle, prominent: true)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(eyebrow)
                            .font(.caption.weight(.semibold))
                            .textCase(.uppercase)
                            .tracking(0.6)
                            .foregroundStyle(.white.opacity(0.76))

                        Text(title)
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)

                        Text(description)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(3)
                    }

                    HStack(spacing: 10) {
                        metadata()
                    }
                }
                .padding(24)
            }
        }
        .buttonStyle(.plain)
    }
}

struct WorkshopCatalogCard<MetadataContent: View, Destination: View>: View {
    let title: String
    let description: String
    let statusStyle: WorkshopStoreStatusStyle
    @ViewBuilder let metadata: () -> MetadataContent
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text(description)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    HStack(spacing: 10) {
                        metadata()
                    }
                }

                Spacer(minLength: 14)

                VStack(alignment: .trailing, spacing: 10) {
                    WorkshopStatusBadge(style: statusStyle, prominent: false)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(18)
            .background(WorkshopCardBackground())
        }
        .buttonStyle(.plain)
    }
}

struct WorkshopStatusBadge: View {
    let style: WorkshopStoreStatusStyle
    let prominent: Bool

    var body: some View {
        Text(style.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(prominent ? style.prominentForeground : style.regularForeground)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(prominent ? style.prominentBackground : style.regularBackground, in: Capsule())
            .contentTransition(.opacity)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: style.title)
    }
}

struct WorkshopSymbolTile: View {
    let symbol: String
    let gradient: [Color]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: gradient,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 54, height: 54)
    }
}

struct WorkshopMetadataPill: View {
    let text: String
    let prominent: Bool

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(prominent ? .white : .secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                prominent ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(Color.secondary.opacity(0.08)),
                in: Capsule()
            )
    }
}

struct WorkshopErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.white)
                .font(.title3)

            Text(message)
                .font(.callout)
                .foregroundStyle(.white)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.red.opacity(0.88))
        )
    }
}

struct WorkshopLoadingCard: View {
    let title: String

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text(title)
                .font(.headline)
            Text(AppLocalization.string("Workshop", default: "Workshop"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
        .background(WorkshopCardBackground())
    }
}

struct WorkshopEmptyCard: View {
    let title: String
    let systemImage: String

    var body: some View {
        ContentUnavailableView(
            title,
            systemImage: systemImage,
            description: Text(AppLocalization.string("Browse Workshop", default: "Browse Workshop"))
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .background(WorkshopCardBackground())
    }
}

struct WorkshopCardBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
            .fill(.thinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(Color.white.opacity(0.25), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 16, y: 8)
    }
}

struct WorkshopActionButton: View {
    let title: String
    let systemImage: String
    let prominent: Bool
    let action: () -> Void

    var body: some View {
        Group {
            if prominent {
                Button(action: action) {
                    Label(title, systemImage: systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(action: action) {
                    Label(title, systemImage: systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
    }
}

struct WorkshopEditorCard<Actions: View>: View {
    let title: String
    let subtitle: String?
    @Binding var text: String
    let footer: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.title2.weight(.bold))

                if let subtitle, subtitle.isEmpty == false {
                    Text(subtitle)
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                actions()
            }

            TextEditor(text: $text)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(18)
                .frame(minHeight: 320)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )

            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(22)
        .background(WorkshopCardBackground())
    }
}
