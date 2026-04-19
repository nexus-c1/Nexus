import SwiftUI
import QuickLookThumbnailing
#if os(macOS)
import AppKit
import QuickLookUI
#elseif os(iOS)
import UIKit
import QuickLook
#endif

struct ArchivePreviewSheetModel: Identifiable {
    let id = UUID()
    let navigationTitle: String
    let title: String
    let subtitle: String
    let detailLines: [String]
    let actionLabel: String?
}

struct AttachmentQuickLookRequest: Identifiable {
    let id = UUID()
    let url: URL
}

struct ArchivePreviewSheet: View {
    let model: ArchivePreviewSheetModel
    let onClose: () -> Void
    let onConfirm: (() -> Void)?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.title)
                            .font(.headline)
                        Text(model.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text(AppLocalization.string("Preview", default: "Preview"))
                }

                Section {
                    ForEach(model.detailLines, id: \.self) { line in
                        Text(line)
                    }
                } header: {
                    Text(AppLocalization.string("Details", default: "Details"))
                }
            }
            .navigationTitle(model.navigationTitle)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(onConfirm == nil
                        ? AppLocalization.string("Close", default: "Close")
                        : AppLocalization.string("Cancel", default: "Cancel")
                    ) {
                        onClose()
                    }
                }

                if let actionLabel = model.actionLabel,
                   let onConfirm {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(actionLabel) {
                            onConfirm()
                        }
                    }
                }
            }
        }
#if os(iOS)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
#endif
    }
}

struct AttachmentQuickLookSheet: View {
    let url: URL
    let onClose: () -> Void

    var body: some View {
#if os(iOS)
        IOSQuickLookPreview(url: url)
            .ignoresSafeArea()
#endif
    }
}

struct PendingAttachmentCard: View {
    enum LayoutStyle {
        case compact
        case expanded
    }

    let attachment: ConversationAttachment
    let layoutStyle: LayoutStyle
    let showsPreviewAffordance: Bool
    let isPreviewLoading: Bool
    let onPreview: (() -> Void)?
    let onRemove: (() -> Void)?
    let showsRemoveButton: Bool
    var expandsToAvailableWidth: Bool = true

    var body: some View {
        Group {
            if let onPreview {
                Button(action: onPreview) {
                    cardBody
                }
                .buttonStyle(.plain)
                .modifier(PendingAttachmentFixedSizeModifier(fixesWidthToContent: expandsToAvailableWidth == false))
            } else {
                cardBody
                    .modifier(PendingAttachmentFixedSizeModifier(fixesWidthToContent: expandsToAvailableWidth == false))
            }
        }
    }

    private var cardBody: some View {
        Group {
            if layoutStyle == .compact {
                compactCardBody
            } else {
                expandedCardBody
            }
        }
        .modifier(PendingAttachmentWidthModifier(expandsToAvailableWidth: expandsToAvailableWidth))
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderTint, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var compactCardBody: some View {
        HStack(spacing: 8) {
            AttachmentThumbnailView(
                attachment: attachment,
                thumbnailSize: CGSize(width: 24, height: 24),
                cornerRadius: 7
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)

                Text(attachment.fileKindLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(iconTint)
                    .lineLimit(1)
            }

            if showsRemoveButton {
                removeButton
            }

            if isPreviewLoading {
                Spacer(minLength: 12)
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var expandedCardBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                AttachmentThumbnailView(
                    attachment: attachment,
                    thumbnailSize: CGSize(width: 34, height: 34),
                    cornerRadius: 10
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(attachment.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .multilineTextAlignment(.leading)

                    Text(attachment.fileKindLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(iconTint)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)

                if showsRemoveButton {
                    Spacer(minLength: 12)
                    removeButton
                }

                if isPreviewLoading {
                    Spacer(minLength: showsRemoveButton ? 0 : 12)
                    ProgressView()
                        .controlSize(.small)
                        .padding(.top, 2)
                }
            }

        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var cornerRadius: CGFloat {
        layoutStyle == .compact ? 14 : 18
    }

    private var iconTint: Color {
        switch attachment.archivePreviewKind {
        case .chat:
            return .blue
        case .project:
            return .orange
        case nil:
            return .secondary
        }
    }

    private var borderTint: Color {
        iconTint.opacity(showsPreviewAffordance ? 0.24 : 0.12)
    }

    private var removeButton: some View {
        Button(action: { onRemove?() }) {
            Image(systemName: "xmark.circle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AppLocalization.string("Remove", default: "Remove"))
    }
}

private struct PendingAttachmentWidthModifier: ViewModifier {
    let expandsToAvailableWidth: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if expandsToAvailableWidth {
            content.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content
        }
    }
}

private struct PendingAttachmentFixedSizeModifier: ViewModifier {
    let fixesWidthToContent: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if fixesWidthToContent {
            content.fixedSize(horizontal: true, vertical: false)
        } else {
            content
        }
    }
}

#if os(macOS)
private typealias PlatformImage = NSImage
#elseif os(iOS)
private typealias PlatformImage = UIImage
#endif

private struct AttachmentThumbnailView: View {
    let attachment: ConversationAttachment
    let thumbnailSize: CGSize
    let cornerRadius: CGFloat

#if os(iOS)
    @Environment(\.displayScale) private var displayScale
#endif
    @State private var thumbnailImage: PlatformImage?

    var body: some View {
        Group {
            if let thumbnailImage {
#if os(macOS)
                Image(nsImage: thumbnailImage)
                    .resizable()
                    .scaledToFill()
#elseif os(iOS)
                Image(uiImage: thumbnailImage)
                    .resizable()
                    .scaledToFill()
#endif
            } else {
                fallbackThumbnail
            }
        }
        .frame(width: thumbnailSize.width, height: thumbnailSize.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: attachment.resolvedPath) {
            await loadThumbnail()
        }
    }

    private var fallbackThumbnail: some View {
        Image(systemName: attachment.systemImageName)
            .font(.system(size: max(12, min(thumbnailSize.width, thumbnailSize.height) * 0.46), weight: .semibold))
            .foregroundStyle(iconTint)
            .frame(width: thumbnailSize.width, height: thumbnailSize.height)
            .background(iconTint.opacity(0.12), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var iconTint: Color {
        switch attachment.archivePreviewKind {
        case .chat:
            return .blue
        case .project:
            return .orange
        case nil:
            return .secondary
        }
    }

    @MainActor
    private func loadThumbnail() async {
        let request = QLThumbnailGenerator.Request(
            fileAt: attachment.fileURL,
            size: thumbnailSize,
            scale: thumbnailScale,
            representationTypes: .thumbnail
        )

        do {
            let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            thumbnailImage = representation.platformImage
        } catch {
            thumbnailImage = nil
        }
    }

    private var thumbnailScale: CGFloat {
#if os(macOS)
        NSScreen.main?.backingScaleFactor ?? 2
#elseif os(iOS)
        displayScale
#endif
    }
}

private extension QLThumbnailRepresentation {
    var platformImage: PlatformImage {
#if os(macOS)
        nsImage
#elseif os(iOS)
        uiImage
#endif
    }
}

#if os(macOS)
@MainActor
final class MacQuickLookPanelController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = MacQuickLookPanelController()

    private var currentURL: URL?

    func present(url: URL) {
        currentURL = url
        guard let panel = QLPreviewPanel.shared() else {
            return
        }

        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        currentURL == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        currentURL as NSURL?
    }
}
#elseif os(iOS)
private struct IOSQuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        context.coordinator.url = url
        uiViewController.reloadData()
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
#endif

struct ConversationTitleEditorSheet: View {
    let title: String
    let message: String
    let fieldLabel: String
    let fieldPrompt: String
    @Binding var text: String
    let confirmLabel: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @FocusState private var isTextFieldFocused: Bool

    var body: some View {
#if os(macOS)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.title2.weight(.semibold))

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(fieldLabel)
                    .font(.headline)

                TextField(fieldPrompt, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($isTextFieldFocused)
                    .onSubmit(submitIfValid)
            }

            HStack {
                Spacer()

                Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel, action: onCancel)

                Button(confirmLabel, action: onConfirm)
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmedText.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
        .onAppear {
            isTextFieldFocused = true
        }
#else
        NavigationStack {
            Form {
                Section {
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField(
                        fieldPrompt,
                        text: $text
                    )
#if !os(macOS)
                        .textInputAutocapitalization(.sentences)
#endif
                }
            }
            .navigationTitle(title)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.string("Cancel", default: "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmLabel, action: onConfirm)
                        .disabled(trimmedText.isEmpty)
                }
            }
        }
#endif
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func submitIfValid() {
        guard trimmedText.isEmpty == false else {
            return
        }
        onConfirm()
    }
}

struct ConversationTitleReviewSheet: View {
    let currentTitle: String
    let suggestedTitle: String
    @Binding var customTitle: String
    let interval: Int
    let onKeep: () -> Void
    let onAccept: () -> Void
    let onUseCustom: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text(
                    AppLocalization.format(
                        "Another %lld rounds passed in this conversation. Do you want to refresh its title?",
                        default: "Another %lld rounds passed in this conversation. Do you want to refresh its title?",
                        interval
                    )
                )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 6) {
                    Text(AppLocalization.string("Current Title", default: "Current Title"))
                        .font(.headline)
                    Text(currentTitle)
                        .font(.body)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(AppLocalization.string("Suggested Title", default: "Suggested Title"))
                        .font(.headline)
                    Text(suggestedTitle)
                        .font(.body.weight(.medium))
                    Button(AppLocalization.string("Accept Suggested Title", default: "Accept Suggested Title"), action: onAccept)
                        .buttonStyle(.borderedProminent)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(AppLocalization.string("Custom Title", default: "Custom Title"))
                        .font(.headline)
                    TextField(
                        AppLocalization.string("Custom Title", default: "Custom Title"),
                        text: $customTitle
                    )
#if !os(macOS)
                        .textInputAutocapitalization(.sentences)
#endif
                    Button(AppLocalization.string("Use Custom Title", default: "Use Custom Title"), action: onUseCustom)
                        .buttonStyle(.bordered)
                        .disabled(customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Button(AppLocalization.string("Keep Current Title", default: "Keep Current Title"), role: .cancel, action: onKeep)
                    .buttonStyle(.bordered)

                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle(AppLocalization.string("Review Chat Title", default: "Review Chat Title"))
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
        }
    }
}

struct MergeWaitingOverlayCard: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(.orange.opacity(0.12))
                    .frame(width: 84, height: 84)
                Circle()
                    .stroke(.orange.opacity(0.28), lineWidth: 1.5)
                    .frame(width: 98, height: 98)
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.orange)
                    .symbolEffect(.pulse.byLayer, options: .repeating)
            }
            .padding(.top, 6)

            VStack(spacing: 8) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            ProgressView()
                .controlSize(.regular)
                .tint(.orange)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 26)
        .frame(maxWidth: 360)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 18, y: 10)
    }
}

struct SharedExportProgressBanner: View {
    let title: String
    let message: String

    var body: some View {
        HStack(spacing: 12) {
            InlineActivityIndicator(size: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 10, y: 6)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

struct TurnTextSelectionSheet: View {
    let title: String
    let text: String
    let onClose: () -> Void
    let onCopy: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                RenderedMarkdownText(
                    sourceText: text,
                    alignment: .leading,
                    allowsTextSelection: true
                )
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(title)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.string("Close", default: "Close"), action: onClose)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppLocalization.string("Copy", default: "Copy"), action: onCopy)
                }
            }
        }
    }
}

#if os(macOS)
struct ShellCommandApprovalSheet: View {
    let command: String
    let summary: String
    let suggestedPrefixRule: String?
    let onCancel: () -> Void
    let onApprove: (Bool) -> Void

    @State private var rememberRule = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text(summary)
                    .font(.headline)

                Text(
                    AppLocalization.string(
                        "The model wants to run a shell command on this Mac. Review it before allowing execution.",
                        default: "The model wants to run a shell command on this Mac. Review it before allowing execution."
                    )
                )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                ScrollView {
                    Text(command)
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(14)
                }
                .frame(minHeight: 140, maxHeight: 260)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if let suggestedPrefixRule, suggestedPrefixRule.isEmpty == false {
                    Toggle(
                        AppLocalization.format(
                            "Always allow similar commands matching %@",
                            default: "Always allow similar commands matching %@",
                            suggestedPrefixRule
                        ),
                        isOn: $rememberRule
                    )
                    .toggleStyle(.checkbox)
                }

                HStack {
                    Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel, action: onCancel)
                    Spacer()
                    Button(AppLocalization.string("Run Command", default: "Run Command")) {
                        onApprove(rememberRule)
                    }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .navigationTitle(AppLocalization.string("Approve Shell Command", default: "Approve Shell Command"))
        }
        .frame(minWidth: 520, idealWidth: 620)
    }
}
#endif
