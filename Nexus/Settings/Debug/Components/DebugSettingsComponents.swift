import SwiftUI

struct DebugSettingsHeroCard: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "ladybug.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.largeTitle.weight(.bold))
            }

            Text(subtitle)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .modifier(DebugSettingsCardBackgroundModifier())
    }
}

struct DebugSettingsCard<Content: View>: View {
    let title: String
    let symbolName: String
    let footer: String?
    @ViewBuilder let content: Content

    init(
        title: String,
        symbolName: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.symbolName = symbolName
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: symbolName)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.headline.weight(.semibold))
            }

            content

            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .modifier(DebugSettingsCardBackgroundModifier())
    }
}

struct DebugSettingsInfoRow: View {
    let title: String
    let value: String
    let detail: String?
    let monospacedDetail: Bool
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 12)
                HStack(alignment: .center, spacing: 8) {
                    Text(value)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    #if os(macOS)
                    if let actionableURL {
                        Button {
                            open(url: actionableURL)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.plain)
                        .help(AppLocalization.string("Open Folder", default: "Open Folder"))
                    }
                    #endif

                    if let detail, detail.isEmpty == false {
                        Button {
                            copy(detail)
                        } label: {
                            Image(systemName: didCopy ? "checkmark.circle.fill" : "doc.on.doc")
                                .foregroundStyle(didCopy ? Color.green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(AppLocalization.string("Copy Path", default: "Copy Path"))
                        .contentTransition(.symbolEffect(.replace))
                        .animation(.easeInOut(duration: 0.18), value: didCopy)
                    }
                }
            }

            if let detail, detail.isEmpty == false {
                Group {
                    if monospacedDetail {
                        Text(detail)
                            .font(.caption2.monospaced())
                    } else {
                        Text(detail)
                            .font(.caption2)
                    }
                }
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.06), lineWidth: 1)
        )
    }

    private var actionableURL: URL? {
        guard let detail, detail.isEmpty == false else {
            return nil
        }
        let url = URL(fileURLWithPath: detail)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func copy(_ string: String) {
#if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
#elseif os(iOS)
        UIPasteboard.general.string = string
#endif
        withAnimation(.easeInOut(duration: 0.18)) {
            didCopy = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            withAnimation(.easeInOut(duration: 0.18)) {
                didCopy = false
            }
        }
    }

    private func open(url: URL) {
#if os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([url])
#elseif os(iOS)
        UIApplication.shared.open(url)
#endif
    }
}

struct DebugSettingsCardBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            )
    }
}
