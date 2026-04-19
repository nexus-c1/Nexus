import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
import PDFKit

struct AttachmentManagerPopover: View {
    let attachments: [ConversationAttachment]
    let projectFiles: [ProjectWorkspaceFileEntry]
    let onImportFiles: () -> Void
    let onImportContinuityURLs: ([URL]) -> Void
    let onImportContinuityPayloads: ([(data: Data, contentType: UTType, preferredName: String)]) -> Void
    let onToggleProjectFile: (ProjectWorkspaceFileEntry) -> Void
    let onRemoveAttachment: (ConversationAttachment) -> Void
    let onPreviewAttachment: (ConversationAttachment) -> Void
    let previewingAttachmentID: UUID?

    private var projectFileEntries: [ProjectWorkspaceFileEntry] {
        projectFiles.filter { $0.isDirectory == false }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                pendingAttachmentsPane
                    .frame(minWidth: 280, idealWidth: 320, maxWidth: 360)
                Divider()
                projectFilesPane
                    .frame(minWidth: 360, idealWidth: 420)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 760, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppLocalization.string("Attachments", default: "Attachments"))
                        .font(.title3.weight(.semibold))
                    Text(
                        AppLocalization.string(
                            "Add files for the next message, or pull existing files from the current project.",
                            default: "Add files for the next message, or pull existing files from the current project."
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 16)

                Label(
                    AppLocalization.format(
                        "%lld attached",
                        default: "%lld attached",
                        Int64(attachments.count)
                    ),
                    systemImage: attachments.isEmpty ? "paperclip" : "paperclip.badge.ellipsis"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(attachments.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.blue))
            }

            HStack(spacing: 10) {
                Button {
                    onImportFiles()
                } label: {
                    Label(AppLocalization.string("Import Files…", default: "Import Files…"), systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)

                ContinuityCameraImportButton(
                    title: AppLocalization.string("Import from iPhone or iPad", default: "Import from iPhone or iPad"),
                    onImportURLs: onImportContinuityURLs,
                    onImportPayloads: onImportContinuityPayloads
                )
                .frame(height: 30)
            }
        }
        .padding(18)
    }

    private var pendingAttachmentsPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneTitle(
                title: AppLocalization.string("Pending Attachments", default: "Pending Attachments"),
                subtitle: attachments.isEmpty
                    ? AppLocalization.string("Nothing will be sent yet.", default: "Nothing will be sent yet.")
                    : AppLocalization.format(
                        "%lld file(s) queued for the next message.",
                        default: "%lld file(s) queued for the next message.",
                        Int64(attachments.count)
                    )
            )

            if attachments.isEmpty {
                ContentUnavailableView(
                    AppLocalization.string("No pending attachments.", default: "No pending attachments."),
                    systemImage: "paperclip",
                    description: Text(
                        AppLocalization.string(
                            "Import files or attach items from the project list on the right.",
                            default: "Import files or attach items from the project list on the right."
                        )
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(attachments) { attachment in
                            PendingAttachmentCard(
                                attachment: attachment,
                                layoutStyle: .expanded,
                                showsPreviewAffordance: true,
                                isPreviewLoading: previewingAttachmentID == attachment.id,
                                onPreview: {
                                    onPreviewAttachment(attachment)
                                },
                                onRemove: {
                                    onRemoveAttachment(attachment)
                                },
                                showsRemoveButton: true
                            )
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }

    private var projectFilesPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneTitle(
                title: AppLocalization.string("Project Files", default: "Project Files"),
                subtitle: projectFileEntries.isEmpty
                    ? AppLocalization.string("No project files are available.", default: "No project files are available.")
                    : AppLocalization.string(
                        "Attach files from the active project without importing duplicates.",
                        default: "Attach files from the active project without importing duplicates."
                    )
            )

            if projectFileEntries.isEmpty {
                ContentUnavailableView(
                    AppLocalization.string("No Project Files", default: "No Project Files"),
                    systemImage: "folder",
                    description: Text(
                        AppLocalization.string(
                            "Open a project-backed conversation to attach workspace files here.",
                            default: "Open a project-backed conversation to attach workspace files here."
                        )
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(projectFileEntries, id: \.id) { entry in
                            projectFileRow(entry)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }

    @ViewBuilder
    private func projectFileRow(_ entry: ProjectWorkspaceFileEntry) -> some View {
        let isAttached = attachments.contains { $0.projectRelativePath == entry.relativePath }

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.relativePath)
                    .lineLimit(2)
                Text(entry.id)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isAttached {
                Button(AppLocalization.string("Attached", default: "Attached")) {
                    onToggleProjectFile(entry)
                }
                .buttonStyle(BorderedButtonStyle())
                .controlSize(.small)
            } else {
                Button(AppLocalization.string("Attach", default: "Attach")) {
                    onToggleProjectFile(entry)
                }
                .buttonStyle(BorderedProminentButtonStyle())
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func paneTitle(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }
}

struct ContinuityCameraImportButton: NSViewRepresentable {
    let title: String
    let onImportURLs: ([URL]) -> Void
    let onImportPayloads: ([(data: Data, contentType: UTType, preferredName: String)]) -> Void

    func makeNSView(context: Context) -> ContinuityCameraImportButtonView {
        let button = ContinuityCameraImportButtonView()
        button.configure(
            title: title,
            onImportURLs: onImportURLs,
            onImportPayloads: onImportPayloads
        )
        return button
    }

    func updateNSView(_ nsView: ContinuityCameraImportButtonView, context: Context) {
        nsView.configure(
            title: title,
            onImportURLs: onImportURLs,
            onImportPayloads: onImportPayloads
        )
    }
}

final class ContinuityCameraImportButtonView: NSButton, NSServicesMenuRequestor {
    private var onImportURLs: (([URL]) -> Void)?
    private var onImportPayloads: (([(data: Data, contentType: UTType, preferredName: String)]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        imagePosition = .imageLeading
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(showContinuityMenu)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        title: String,
        onImportURLs: @escaping ([URL]) -> Void,
        onImportPayloads: @escaping ([(data: Data, contentType: UTType, preferredName: String)]) -> Void
    ) {
        self.title = title
        self.onImportURLs = onImportURLs
        self.onImportPayloads = onImportPayloads
        image = NSImage(systemSymbolName: "ipad.landscape.and.iphone", accessibilityDescription: title)
        toolTip = title
    }

    @objc private func showContinuityMenu() {
        window?.makeFirstResponder(self)
        let menu = NSMenu(title: title)
        if let event = NSApp.currentEvent {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }

        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(item)
        menu.popUp(positioning: item, at: NSPoint(x: 0, y: bounds.maxY + 6), in: self)
    }

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        let supportedReturnTypes: Set<NSPasteboard.PasteboardType> = [.png, .tiff, .fileURL, .pdf]
        if let returnType, supportedReturnTypes.contains(returnType) {
            return self
        }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pboard: NSPasteboard) -> Bool {
        if let urls = pboard.readObjects(forClasses: [NSURL.self]) as? [URL], urls.isEmpty == false {
            onImportURLs?(urls)
            return true
        }

        let imagePayloads = continuityImagePayloads(from: pboard)
        if imagePayloads.isEmpty == false {
            onImportPayloads?(imagePayloads)
            return true
        }

        let pdfPayloads = continuityPDFPayloads(from: pboard)
        if pdfPayloads.isEmpty == false {
            onImportPayloads?(pdfPayloads)
            return true
        }

        return false
    }

    private func continuityImagePayloads(from pboard: NSPasteboard) -> [(data: Data, contentType: UTType, preferredName: String)] {
        if let image = NSImage(pasteboard: pboard),
           let tiffData = image.tiffRepresentation,
           let representation = NSBitmapImageRep(data: tiffData),
           let pngData = representation.representation(using: .png, properties: [:]) {
            return [(data: pngData, contentType: .png, preferredName: "continuity-camera")]
        }

        for type in [NSPasteboard.PasteboardType.png, .tiff] {
            if let data = pboard.data(forType: type) {
                let contentType: UTType = type == .png ? .png : .tiff
                return [(data: data, contentType: contentType, preferredName: "continuity-camera")]
            }
        }

        return []
    }

    private func continuityPDFPayloads(from pboard: NSPasteboard) -> [(data: Data, contentType: UTType, preferredName: String)] {
        guard let pdfData = pboard.data(forType: .pdf),
              let document = PDFDocument(data: pdfData) else {
            return []
        }

        return (0..<document.pageCount).compactMap { index in
            guard let page = document.page(at: index) else {
                return nil
            }
            let bounds = page.bounds(for: .mediaBox)
            guard bounds.isEmpty == false else {
                return nil
            }

            let image = page.thumbnail(of: bounds.size, for: .mediaBox)
            guard let tiffData = image.tiffRepresentation,
                  let representation = NSBitmapImageRep(data: tiffData),
                  let pngData = representation.representation(using: .png, properties: [:]) else {
                return nil
            }

            return (data: pngData, contentType: .png, preferredName: "continuity-scan-page")
        }
    }
}
#endif
