import SwiftUI

enum OOBEPageTransitionDirection {
    case forward
    case backward

    var transition: AnyTransition {
        switch self {
        case .forward:
            .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            )
        case .backward:
            .asymmetric(
                insertion: .move(edge: .leading).combined(with: .opacity),
                removal: .move(edge: .trailing).combined(with: .opacity)
            )
        }
    }
}

struct OOBEBottomActionPresentationModifier<Actions: View>: ViewModifier {
    @ViewBuilder let actions: () -> Actions

    func body(content: Content) -> some View {
#if os(iOS)
        content.overlay(alignment: .bottom) {
            actions()
        }
#else
        content.safeAreaInset(edge: .bottom) {
            actions()
        }
#endif
    }
}

#if os(iOS)
struct OOBEInlineProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.18))

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(30, proxy.size.width * clampedProgress))
            }
        }
        .frame(height: 8)
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }
}

struct OOBEPrimaryCapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .foregroundStyle(primaryLabelColor(pressed: configuration.isPressed))
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .glassEffect(.regular.tint(primaryGlassTint(pressed: configuration.isPressed)).interactive(), in: .capsule)
            .contentShape(Capsule(style: .continuous))
            .animation(.easeInOut(duration: 0.16), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.16), value: isEnabled)
    }

    private func primaryGlassTint(pressed: Bool) -> Color {
        let base = Color(red: 0.0, green: 0.48, blue: 1.0)
        let opacity: Double
        if isEnabled == false {
            opacity = 0.38
        } else if pressed {
            opacity = 0.82
        } else {
            opacity = 0.94
        }
        return base.opacity(opacity)
    }

    private func primaryLabelColor(pressed: Bool) -> Color {
        if isEnabled == false {
            return colorScheme == .dark ? .white.opacity(0.62) : .white.opacity(0.72)
        }
        return .white.opacity(pressed ? 0.92 : 1)
    }
}

struct OOBESecondaryCapsuleButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .glassEffect(.regular.interactive(), in: .capsule)
            .contentShape(Capsule(style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.5)
            .animation(.easeInOut(duration: 0.16), value: configuration.isPressed)
            .animation(.easeInOut(duration: 0.16), value: isEnabled)
    }
}
#endif

#if os(macOS)
struct OOBEToolbarProgressControl: View {
    let title: String
    let progress: Double
    @State private var displayedProgress: Double = 0

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))

                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(24, proxy.size.width * displayedProgress))
                }
            }
            .frame(width: 232, height: 12)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 260)
        .onAppear {
            displayedProgress = clampedProgress
        }
        .onChange(of: clampedProgress) { _, newValue in
            withAnimation(.easeInOut(duration: 0.32)) {
                displayedProgress = newValue
            }
        }
    }

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }
}
#endif
