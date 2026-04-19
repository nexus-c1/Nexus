import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

struct PendingInitialConversationSubmission: Sendable, Equatable {
    let conversationID: UUID
    let message: String
    let attachments: [ConversationAttachment]

    var taskKey: String {
        let attachmentSignature = attachments
            .map { "\($0.id.uuidString):\($0.displayName):\($0.resolvedPath)" }
            .joined(separator: "|")
        return "\(conversationID.uuidString)-\(message)-\(attachmentSignature)"
    }
}

struct ConversationAttachment: Identifiable, Codable, Hashable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id
        case displayName
        case resolvedPath
        case projectRelativePath
        case fileSizeBytes
        case contentType
    }

    enum ArchivePreviewKind: Sendable {
        case chat
        case project
    }

    nonisolated private static let autoInlineTextFileExtensions: Set<String> = [
        "txt", "text", "md", "markdown", "json", "jsonl", "yaml", "yml", "toml",
        "xml", "csv", "tsv", "log", "ini", "cfg", "conf", "sql", "sh", "zsh",
        "bash", "fish", "py", "js", "ts", "tsx", "jsx", "swift", "java", "kt",
        "c", "cc", "cpp", "h", "hpp", "m", "mm", "rb", "go", "rs", "php", "css",
        "html", "htm", "scss", "sass", "less", "vue", "svelte", "mdx"
    ]
    nonisolated private static let autoOCRImageFileExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "bmp", "tif", "tiff"
    ]
    nonisolated private static let maxAutoInlineBytesPerAttachment = 16_384
    nonisolated private static let maxAutoInlineCharactersPerAttachment = 12_000

    let id: UUID
    let displayName: String
    let resolvedPath: String
    let projectRelativePath: String?
    let fileSizeBytes: Int64?
    let contentType: String?

    nonisolated init(
        id: UUID = UUID(),
        displayName: String,
        resolvedPath: String,
        projectRelativePath: String? = nil,
        fileSizeBytes: Int64? = nil,
        contentType: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.resolvedPath = resolvedPath
        self.projectRelativePath = projectRelativePath
        self.fileSizeBytes = fileSizeBytes
        self.contentType = contentType
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        resolvedPath = try container.decode(String.self, forKey: .resolvedPath)
        projectRelativePath = try container.decodeIfPresent(String.self, forKey: .projectRelativePath)
        fileSizeBytes = try container.decodeIfPresent(Int64.self, forKey: .fileSizeBytes)
        contentType = try container.decodeIfPresent(String.self, forKey: .contentType)
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(resolvedPath, forKey: .resolvedPath)
        try container.encodeIfPresent(projectRelativePath, forKey: .projectRelativePath)
        try container.encodeIfPresent(fileSizeBytes, forKey: .fileSizeBytes)
        try container.encodeIfPresent(contentType, forKey: .contentType)
    }

    nonisolated var displayLocation: String {
        if let projectRelativePath,
           projectRelativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return projectRelativePath
        }
        return resolvedPath
    }

    nonisolated var fileURL: URL {
        URL(fileURLWithPath: resolvedPath)
    }

    nonisolated var fileExtensionLowercased: String {
        fileURL.pathExtension.lowercased()
    }

    nonisolated var archivePreviewKind: ArchivePreviewKind? {
        switch fileExtensionLowercased {
        case "ncc":
            return .chat
        case "ncp":
            return .project
        default:
            return nil
        }
    }

    nonisolated var formattedFileSize: String? {
        guard let fileSizeBytes else {
            return nil
        }
        return ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    nonisolated var fileKindLabel: String {
        if let archivePreviewKind {
            switch archivePreviewKind {
            case .chat:
                return AppLocalization.string("Chat Archive", default: "Chat Archive")
            case .project:
                return AppLocalization.string("Project Package", default: "Project Package")
            }
        }

        if let contentType,
           let type = UTType(contentType) {
            if type.conforms(to: .image) {
                return AppLocalization.string("Image", default: "Image")
            }
            if type.conforms(to: .pdf) {
                return AppLocalization.string("PDF", default: "PDF")
            }
            if type.conforms(to: .plainText) || type.conforms(to: .utf8PlainText) {
                return AppLocalization.string("Text", default: "Text")
            }
            if type.conforms(to: .sourceCode) {
                return AppLocalization.string("Source Code", default: "Source Code")
            }
            if let description = type.localizedDescription,
               description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                return description
            }
        }

        guard fileExtensionLowercased.isEmpty == false else {
            return AppLocalization.string("File", default: "File")
        }
        return fileExtensionLowercased.uppercased()
    }

    nonisolated var systemImageName: String {
        if let archivePreviewKind {
            switch archivePreviewKind {
            case .chat:
                return "bubble.left.and.text.bubble.right.fill"
            case .project:
                return "archivebox.fill"
            }
        }

        if let contentType,
           let type = UTType(contentType) {
            if type.conforms(to: .image) {
                return "photo.fill"
            }
            if type.conforms(to: .pdf) {
                return "doc.richtext.fill"
            }
            if type.conforms(to: .sourceCode) {
                return "chevron.left.forwardslash.chevron.right"
            }
            if type.conforms(to: .plainText) || type.conforms(to: .utf8PlainText) {
                return "doc.text.fill"
            }
        }

        return "doc.fill"
    }

    nonisolated var summaryLine: String {
        "- \(displayName)"
    }

    nonisolated var isAutoInlineTextCandidate: Bool {
        if let contentType,
           let type = UTType(contentType),
           type.conforms(to: .plainText) || type.conforms(to: .utf8PlainText) || type.conforms(to: .sourceCode) {
            return true
        }

        let fileExtension = URL(fileURLWithPath: resolvedPath).pathExtension.lowercased()
        return Self.autoInlineTextFileExtensions.contains(fileExtension)
    }

    nonisolated var isAutoOCRImageCandidate: Bool {
        if let contentType,
           let type = UTType(contentType),
           type.conforms(to: .image) {
            return true
        }

        let fileExtension = URL(fileURLWithPath: resolvedPath).pathExtension.lowercased()
        return Self.autoOCRImageFileExtensions.contains(fileExtension)
    }

    nonisolated private static let maxVisionImageDimension: CGFloat = 2048
    nonisolated private static let visionJPEGQuality: CGFloat = 0.82

    /// Returns a base64-encoded image part suitable for OpenAI vision API, or nil if the file
    /// can't be read as an image. Resizes large images to keep payload size reasonable.
    nonisolated func nativeVisionImagePart() -> OpenAIAgentImagePart? {
        guard isAutoOCRImageCandidate else { return nil }
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: resolvedPath) as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let maxDim = Self.maxVisionImageDimension
        let needsResize = width > maxDim || height > maxDim
        let scale = needsResize ? min(maxDim / width, maxDim / height) : 1.0
        let targetW = Int(width * scale)
        let targetH = Int(height * scale)

        let mimeType: String
        let data: Data

        // Use CoreGraphics to produce JPEG data
        let context = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        guard let ctx = context else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        guard let resized = ctx.makeImage() else { return nil }

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutableData as CFMutableData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: Self.visionJPEGQuality]
        CGImageDestinationAddImage(destination, resized, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }

        mimeType = "image/jpeg"
        data = mutableData as Data

        let base64 = data.base64EncodedString()
        return OpenAIAgentImagePart(mimeType: mimeType, base64Data: base64)
    }

    /// Produces `[OpenAIAgentImagePart]` for all image attachments that qualify for native vision.
    nonisolated static func nativeVisionImageParts(from attachments: [ConversationAttachment]) -> [OpenAIAgentImagePart] {
        attachments.compactMap { $0.nativeVisionImagePart() }
    }

    /// Returns model input text for non-vision mode (text inlining + OCR), excluding images
    /// that will be sent natively for vision models.
    nonisolated static func renderedModelInputTextForVision(
        message: String,
        attachments: [ConversationAttachment]
    ) -> String {
        let nonImageAttachments = attachments.filter { !$0.isAutoOCRImageCandidate }
        return renderedModelInputText(message: message, attachments: nonImageAttachments)
    }

    nonisolated static func renderedModelInputText(message: String, attachments: [ConversationAttachment]) -> String {
        let baseText = renderedTranscriptText(message: message, attachments: attachments)
        let autoReadBlocks = attachments.compactMap { $0.autoReadToolResultBlock }
        guard autoReadBlocks.isEmpty == false else {
            return baseText
        }

        let autoReadSection = [
            "Automatic Attachment Text Reads:",
            autoReadBlocks.joined(separator: "\n\n")
        ].joined(separator: "\n")

        if baseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return autoReadSection
        }

        return baseText + "\n\n" + autoReadSection
    }

    nonisolated static func renderedTranscriptText(message: String, attachments: [ConversationAttachment]) -> String {
        let normalizedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard attachments.isEmpty == false else {
            return normalizedMessage
        }

        let attachmentLines = attachments.map { $0.summaryLine }.joined(separator: "\n")
        let attachmentBlock = [
            AppLocalization.string("Attachments", default: "Attachments") + ":",
            attachmentLines
        ].joined(separator: "\n")

        if normalizedMessage.isEmpty {
            return attachmentBlock
        }

        return normalizedMessage + "\n\n" + attachmentBlock
    }

    nonisolated private var autoReadToolResultBlock: String? {
        if isAutoInlineTextCandidate, let textContent = autoInlineTextContent() {
            return """
            <tool_message name="auto_attachment_text_reader">
            file: \(displayName)
            location: \(displayLocation)
            content:
            \(textContent)
            </tool_message>
            """
        }
        if isAutoOCRImageCandidate, let ocrContent = autoRecognizedImageText() {
            return """
            <tool_message name="auto_attachment_image_ocr">
            file: \(displayName)
            location: \(displayLocation)
            languages: \(AttachmentAutoReadSettings.preferredOCRLanguages().joined(separator: ", "))
            content:
            \(ocrContent)
            </tool_message>
            """
        }
        return nil
    }

    nonisolated private func autoInlineTextContent() -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: resolvedPath), options: [.mappedIfSafe]) else {
            return nil
        }
        guard data.isEmpty == false else {
            return ""
        }

        let clippedData = data.prefix(Self.maxAutoInlineBytesPerAttachment)
        guard let decoded = Self.decodeText(from: clippedData) else {
            return nil
        }

        var text = decoded.replacingOccurrences(of: "\r\n", with: "\n")
        if text.count > Self.maxAutoInlineCharactersPerAttachment {
            text = String(text.prefix(Self.maxAutoInlineCharactersPerAttachment))
        }
        if data.count > Self.maxAutoInlineBytesPerAttachment || decoded.count > text.count {
            text += "\n…[truncated]"
        }
        return text
    }

    nonisolated private static func decodeText(from data: Data) -> String? {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .utf16LittleEndian)
            ?? String(data: data, encoding: .utf16BigEndian)
            ?? String(data: data, encoding: .ascii)
    }

    nonisolated private func autoRecognizedImageText() -> String? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: resolvedPath) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let preferredLanguages = AttachmentAutoReadSettings.preferredOCRLanguages()
        if preferredLanguages.isEmpty == false {
            if let supportedLanguages = try? request.supportedRecognitionLanguages() {
                let filteredLanguages = preferredLanguages.filter { supportedLanguages.contains($0) }
                request.recognitionLanguages = filteredLanguages.isEmpty ? preferredLanguages : filteredLanguages
            } else {
                request.recognitionLanguages = preferredLanguages
            }
        }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        guard let observations = request.results, observations.isEmpty == false else {
            return nil
        }

        let recognizedText = observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard recognizedText.isEmpty == false else {
            return nil
        }
        if recognizedText.count > Self.maxAutoInlineCharactersPerAttachment {
            return String(recognizedText.prefix(Self.maxAutoInlineCharactersPerAttachment)) + "\n…[truncated]"
        }
        return recognizedText
    }
}
