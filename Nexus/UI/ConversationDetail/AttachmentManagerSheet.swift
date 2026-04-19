import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
import VisionKit
#endif

struct AttachmentManagerSheet: View {
    let attachments: [ConversationAttachment]
    let projectFiles: [ProjectWorkspaceFileEntry]
    let onImportFiles: () -> Void
    let onImportPhotos: (() -> Void)?
    let onCapturePhoto: (() -> Void)?
    let onScanDocument: (() -> Void)?
    let onToggleProjectFile: (ProjectWorkspaceFileEntry) -> Void
    let onRemoveAttachment: (ConversationAttachment) -> Void
    let onPreviewAttachment: (ConversationAttachment) -> Void
    let previewingAttachmentID: UUID?

#if os(iOS)
    private var canCapturePhoto: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var canScanDocuments: Bool {
        VNDocumentCameraViewController.isSupported
    }
#endif

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(AppLocalization.string("Import Files…", default: "Import Files…")) {
                        onImportFiles()
                    }
                    if let onImportPhotos {
                        Button(AppLocalization.string("Choose from Photo Library…", default: "Choose from Photo Library…")) {
                            onImportPhotos()
                        }
                    }
                    if let onCapturePhoto {
                        Button(AppLocalization.string("Take Photo…", default: "Take Photo…")) {
                            onCapturePhoto()
                        }
#if os(iOS)
                        .disabled(!canCapturePhoto)
#endif
                    }
                    if let onScanDocument {
                        Button(AppLocalization.string("Scan Document…", default: "Scan Document…")) {
                            onScanDocument()
                        }
#if os(iOS)
                        .disabled(!canScanDocuments)
#endif
                    }
                } header: {
                    Text(AppLocalization.string("Add", default: "Add"))
                } footer: {
                    Text(addSectionFooterText)
                }

                Section {
                    if attachments.isEmpty {
                        Text(AppLocalization.string("No pending attachments.", default: "No pending attachments."))
                            .foregroundStyle(.secondary)
                    } else {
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
                            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                            .listRowBackground(Color.clear)
                        }
                    }
                } header: {
                    Text(AppLocalization.string("Pending Attachments", default: "Pending Attachments"))
                }

                if projectFiles.isEmpty == false {
                    Section {
                        ForEach(projectFiles) { entry in
                            if entry.isDirectory == false {
                                let isAttached = attachments.contains { $0.projectRelativePath == entry.relativePath }
                                HStack(spacing: 10) {
                                    Label(entry.relativePath, systemImage: "doc")
                                        .lineLimit(1)
                                    Spacer()
                                    Button(
                                        isAttached
                                            ? AppLocalization.string("Remove", default: "Remove")
                                            : AppLocalization.string("Attach", default: "Attach")
                                    ) {
                                        onToggleProjectFile(entry)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    } header: {
                        Text(AppLocalization.string("Project Files", default: "Project Files"))
                    } footer: {
                        Text(AppLocalization.string("You can attach existing files from this project without re-importing them.", default: "You can attach existing files from this project without re-importing them."))
                    }
                }
            }
            .navigationTitle(AppLocalization.string("Attachments", default: "Attachments"))
#if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
        }
    }

    private var addSectionFooterText: String {
#if os(iOS)
        if canCapturePhoto == false && canScanDocuments == false {
            return AppLocalization.string(
                "Files you add here are attached to the next user message and included in the conversation context. Camera and scanner actions require a supported device.",
                default: "Files you add here are attached to the next user message and included in the conversation context. Camera and scanner actions require a supported device."
            )
        }
#endif
        return AppLocalization.string(
            "Files you add here are attached to the next user message and included in the conversation context.",
            default: "Files you add here are attached to the next user message and included in the conversation context."
        )
    }
}

#if os(iOS)
struct AttachmentCameraCaptureSheet: UIViewControllerRepresentable {
    let onCancel: () -> Void
    let onCapture: (Data, UTType) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCancel: onCancel, onCapture: onCapture)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.mediaTypes = [UTType.image.identifier]
        controller.cameraCaptureMode = .photo
        controller.modalPresentationStyle = .fullScreen
        controller.cameraDevice = .rear
        controller.view.backgroundColor = .black
        controller.cameraViewTransform = .identity
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
        uiViewController.view.backgroundColor = .black
        uiViewController.cameraViewTransform = Self.previewFillTransform(for: uiViewController.view.bounds.size)
    }

    private static func previewFillTransform(for containerSize: CGSize) -> CGAffineTransform {
        let width = max(containerSize.width, 1)
        let height = max(containerSize.height, 1)
        let cameraPreviewHeight = width * (4.0 / 3.0)
        let scale = max(height / cameraPreviewHeight, 1)
        return CGAffineTransform(scaleX: scale, y: scale)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onCancel: () -> Void
        let onCapture: (Data, UTType) -> Void

        init(onCancel: @escaping () -> Void, onCapture: @escaping (Data, UTType) -> Void) {
            self.onCancel = onCancel
            self.onCapture = onCapture
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]
        ) {
            guard let image = info[.originalImage] as? UIImage else {
                onCancel()
                return
            }

            if let data = image.heicData() {
                onCapture(data, .heic)
                return
            }

            guard let data = image.jpegData(compressionQuality: 0.92) else {
                onCancel()
                return
            }
            onCapture(data, .jpeg)
        }
    }
}

struct AttachmentDocumentScannerSheet: UIViewControllerRepresentable {
    let onCancel: () -> Void
    let onScan: ([(data: Data, contentType: UTType, preferredName: String)]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCancel: onCancel, onScan: onScan)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onCancel: () -> Void
        let onScan: ([(data: Data, contentType: UTType, preferredName: String)]) -> Void

        init(
            onCancel: @escaping () -> Void,
            onScan: @escaping ([(data: Data, contentType: UTType, preferredName: String)]) -> Void
        ) {
            self.onCancel = onCancel
            self.onScan = onScan
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            let payloads = (0..<scan.pageCount).compactMap { index -> (data: Data, contentType: UTType, preferredName: String)? in
                let image = scan.imageOfPage(at: index)
                guard let data = image.jpegData(compressionQuality: 0.92) else {
                    return nil
                }
                return (data: data, contentType: .jpeg, preferredName: "document-scan-page")
            }

            if payloads.isEmpty {
                onCancel()
                return
            }

            onScan(payloads)
        }
    }
}

extension UIImage {
    func heicData(compressionQuality: CGFloat = 0.92) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil),
              let cgImage else {
            return nil
        }

        CGImageDestinationAddImage(
            destination,
            cgImage,
            [kCGImageDestinationLossyCompressionQuality: compressionQuality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }
}
#endif
