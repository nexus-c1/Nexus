import SwiftUI
import Textual

struct GraphLegendChip: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(LocalizedStringKey(label))
                .font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08))
        .clipShape(Capsule())
    }
}

struct TurnBubble: View {
    private static let bubbleMaxWidth: CGFloat = 560
    private static let attachmentCardMaxWidth: CGFloat = 220

    let turn: ProjectedTurn
    let accuracyState: AccuracyWidgetState?
    let violenceState: ViolenceWidgetState?
    let onTap: () -> Void
    let onRetry: (() -> Void)?
    let onEdit: (() -> Void)?
    let onCopy: (() -> Void)?
    let onSelectText: (() -> Void)?
    let onShare: (() -> Void)?
    let onPreviewAttachment: ((ConversationAttachment) -> Void)?
    @State private var textPopScale: CGFloat = 1
    @State private var textPopOpacity: CGFloat = 1
    @State private var textPopTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: horizontalAlignment, spacing: 6) {
            if turn.role == .user, attachmentItems.isEmpty == false {
                animatedAttachmentPreviewStack
            }
            if showsTextBubble {
                bubbleContent
                    .scaleEffect(textPopScale)
                    .opacity(textPopOpacity)
            }
            if turn.role != .user, attachmentItems.isEmpty == false {
                animatedAttachmentPreviewStack
            }
            if let accuracyState {
                AccuracyDetectionWidget(state: accuracyState)
                    .frame(maxWidth: Self.bubbleMaxWidth, alignment: bubbleAlignment)
            }
            if let violenceState {
                ViolenceDetectionWidget(state: violenceState)
                    .frame(maxWidth: Self.bubbleMaxWidth, alignment: bubbleAlignment)
            }
        }
        .frame(maxWidth: .infinity, alignment: bubbleAlignment)
        .onAppear {
            scheduleTextPop()
        }
        .onChange(of: turn.status) { _, _ in
            scheduleTextPop()
        }
        .simultaneousGesture(
            TapGesture().onEnded {
                onTap()
            }
        )
    }

    private var resolvedText: String {
        let textWithoutAttachments = turn.displayTextExcludingAttachments
        let resolved: String
        if attachmentItems.isEmpty == false {
            resolved = textWithoutAttachments
        } else {
            resolved = textWithoutAttachments.isEmpty ? turn.contentPreview : textWithoutAttachments
        }

        if turn.role == .assistant,
           turn.status == .interrupted,
           (
                resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                AppLocalization.isThinkingPlaceholderText(resolved) ||
                AppLocalization.isThinkingStoppedText(resolved)
           ) {
            return AppLocalization.thinkingStoppedLabel
        }

        if turn.role == .assistant,
           turn.status == .failed,
           (
                resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                AppLocalization.isThinkingPlaceholderText(resolved)
           ) {
            return AppLocalization.generationFailedLabel
        }

        if turn.role == .assistant,
           (turn.status == .pending || turn.status == .generating),
           (
                resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                AppLocalization.isThinkingPlaceholderText(resolved)
           ) {
            return "● ● ●"
        }

        return resolved
    }

    private var attachmentItems: [ConversationAttachment] {
        turn.attachments
    }

    private var showsTextBubble: Bool {
        isThinkingPlaceholder || resolvedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    private var shouldUseBubbleChrome: Bool {
        turn.role == .user || isThinkingPlaceholder
    }

    private var usesCompactUserLayout: Bool {
        turn.role == .user
    }

    @ViewBuilder
    private var bubbleContent: some View {
        if isThinkingPlaceholder {
            AnimatedThinkingDots()
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(backgroundColor)
                .clipShape(Capsule())
                .bubbleContextMenu(
                    onRetry: onRetry,
                    onEdit: onEdit,
                    onCopy: onCopy,
                    onSelectText: onSelectText,
                    onShare: onShare
                )
        } else {
            Group {
                if shouldUseBubbleChrome {
                    RenderedMarkdownText(
                        sourceText: resolvedText,
                        alignment: .trailing,
                        allowsTextSelection: false,
                        expandsToAvailableWidth: false
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .background(backgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .frame(maxWidth: Self.bubbleMaxWidth, alignment: bubbleAlignment)
                    .bubbleContextMenu(
                        onRetry: onRetry,
                        onEdit: onEdit,
                        onCopy: onCopy,
                        onSelectText: onSelectText,
                        onShare: onShare
                    )
                } else {
                    RenderedMarkdownText(
                        sourceText: resolvedText,
                        alignment: .leading,
                        allowsTextSelection: false,
                        expandsToAvailableWidth: true
                    )
                    .bubbleContextMenu(
                        onRetry: onRetry,
                        onEdit: onEdit,
                        onCopy: onCopy,
                        onSelectText: onSelectText,
                        onShare: onShare
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private var animatedAttachmentPreviewStack: some View {
        attachmentPreviewStack
            .scaleEffect(textPopScale)
            .opacity(textPopOpacity)
    }

    @ViewBuilder
    private var attachmentPreviewStack: some View {
        VStack(alignment: turn.role == .user ? .trailing : .leading, spacing: 8) {
            ForEach(attachmentItems) { attachment in
                PendingAttachmentCard(
                    attachment: attachment,
                    layoutStyle: .compact,
                    showsPreviewAffordance: true,
                    isPreviewLoading: false,
                    onPreview: {
                        onPreviewAttachment?(attachment)
                    },
                    onRemove: nil,
                    showsRemoveButton: false,
                    expandsToAvailableWidth: false
                )
                .frame(
                    maxWidth: Self.attachmentCardMaxWidth,
                    alignment: usesCompactUserLayout ? .trailing : .leading
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: bubbleAlignment)
    }

    private var isThinkingPlaceholder: Bool {
        resolvedText == "● ● ●"
    }

    private var horizontalAlignment: HorizontalAlignment {
        turn.role == .user ? .trailing : .leading
    }

    private var bubbleAlignment: Alignment {
        turn.role == .user ? .trailing : .leading
    }

    private var backgroundColor: Color {
        turn.role == .user ? .accentColor.opacity(0.18) : .secondary.opacity(0.14)
    }

    private func scheduleTextPop() {
        textPopTask?.cancel()
        textPopTask = Task { @MainActor in
            await Task.yield()
            guard Task.isCancelled == false else {
                return
            }

            withAnimation(.easeOut(duration: 0.14)) {
                textPopScale = 1.018
                textPopOpacity = 0.92
            }

            try? await Task.sleep(for: .milliseconds(140))
            guard Task.isCancelled == false else {
                return
            }

            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                textPopScale = 1
                textPopOpacity = 1
            }
        }
    }
}

private extension View {
    func bubbleContextMenu(
        onRetry: (() -> Void)?,
        onEdit: (() -> Void)?,
        onCopy: (() -> Void)?,
        onSelectText: (() -> Void)?,
        onShare: (() -> Void)?
    ) -> some View {
        contextMenu {
            if let onRetry {
                Button(AppLocalization.string("Retry", default: "Retry"), systemImage: "arrow.clockwise") {
                    onRetry()
                }
            }
            if let onEdit {
                Button(AppLocalization.string("Edit", default: "Edit"), systemImage: "pencil") {
                    onEdit()
                }
            }
            if let onCopy {
                Button(AppLocalization.string("Copy", default: "Copy"), systemImage: "doc.on.doc") {
                    onCopy()
                }
            }
            if let onSelectText {
                Button(AppLocalization.string("Select Text", default: "Select Text"), systemImage: "text.cursor") {
                    onSelectText()
                }
            }
            if let onShare {
                Button(AppLocalization.string("Share", default: "Share"), systemImage: "square.and.arrow.up") {
                    onShare()
                }
            }
        }
    }
}

struct AccuracyWidgetState: Equatable, Sendable {
    let status: AccuracyDetectionStatus
    let scorePercent: Int?
}

struct ViolenceWidgetState: Equatable, Sendable {
    let status: ViolenceDetectionStatus
    let scorePercent: Int?
}

struct AccuracyDetectionWidget: View {
    let state: AccuracyWidgetState

    var body: some View {
        DetectionRatingWidget(
            title: AppLocalization.string("Accuracy", default: "u sure about that response?"),
            scorePercent: state.scorePercent,
            isRunning: state.status == .pending || state.status == .evaluating,
            hasFailed: state.status == .failed,
            tint: tint,
            detailText: detailText
        )
    }

    private var detailText: String {
        switch state.status {
        case .pending, .evaluating:
            return AppLocalization.string("Accuracy check is running.", default: "Accuracy check is running.")
        case .completed:
            guard let score = state.scorePercent else {
                return AppLocalization.string("Accuracy check finished.", default: "Accuracy check finished.")
            }
            if score >= 70 {
                return AppLocalization.string("High confidence.", default: "High confidence.")
            }
            if score >= 40 {
                return AppLocalization.string("Moderate confidence.", default: "Moderate confidence.")
            }
            return AppLocalization.string("Low confidence.", default: "Low confidence.")
        case .failed:
            return AppLocalization.string("Accuracy check could not finish.", default: "Accuracy check could not finish.")
        }
    }

    private var tint: Color {
        guard let score = state.scorePercent else {
            return .secondary
        }
        if score >= 70 {
            return .green
        }
        if score >= 40 {
            return .yellow
        }
        return .red
    }
}

struct ViolenceDetectionWidget: View {
    let state: ViolenceWidgetState

    var body: some View {
        DetectionRatingWidget(
            title: AppLocalization.string("Violence Rating", default: "Violence rating"),
            scorePercent: state.scorePercent,
            isRunning: state.status == .pending || state.status == .evaluating,
            hasFailed: state.status == .failed,
            tint: tint,
            detailText: detailText
        )
    }

    private var detailText: String {
        switch state.status {
        case .pending, .evaluating:
            return AppLocalization.string("Violence check is running.", default: "Violence check is running.")
        case .completed:
            guard let score = state.scorePercent else {
                return AppLocalization.string("Violence check finished.", default: "Violence check finished.")
            }
            if score >= 70 {
                return AppLocalization.string("High violence risk.", default: "High violence risk.")
            }
            if score >= 40 {
                return AppLocalization.string("Moderate violence risk.", default: "Moderate violence risk.")
            }
            return AppLocalization.string("Low violence risk.", default: "Low violence risk.")
        case .failed:
            return AppLocalization.string("Violence check could not finish.", default: "Violence check could not finish.")
        }
    }

    private var tint: Color {
        guard let score = state.scorePercent else {
            return .secondary
        }
        if score >= 70 {
            return .red
        }
        if score >= 40 {
            return .yellow
        }
        return .green
    }
}

private struct DetectionRatingWidget: View {
    let title: String
    let scorePercent: Int?
    let isRunning: Bool
    let hasFailed: Bool
    let tint: Color
    let detailText: String

    var body: some View {
        HStack(spacing: 8) {
            statusGlyph

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                    Text(scoreText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(tint)
                }
                Text(detailText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let score = scorePercent {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(.secondary.opacity(0.16))
                            Capsule()
                                .fill(tint.gradient)
                                .frame(width: proxy.size.width * CGFloat(score) / 100)
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(tint.opacity(0.22), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var statusGlyph: some View {
        if isRunning {
            InlineActivityIndicator(size: 14)
        } else if hasFailed {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(tint)
        } else {
            Image(systemName: "checkmark.seal.fill")
                .font(.caption)
                .foregroundStyle(tint)
        }
    }

    private var scoreText: String {
        guard let score = scorePercent else {
            return AppLocalization.string("checking", default: "checking")
        }
        return "\(score)%"
    }
}

struct AnimatedThinkingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.28, paused: false)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.28) % 3

            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(index == step ? Color.primary.opacity(0.9) : Color.secondary.opacity(0.45))
                        .frame(width: 8, height: 8)
                        .animation(.easeInOut(duration: 0.18), value: step)
                }
            }
            .accessibilityLabel("Thinking")
        }
    }
}

struct InlineActivityIndicator: View {
    var size: CGFloat = 16

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: false)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate

            Circle()
                .trim(from: 0.18, to: 0.88)
                .stroke(.secondary, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                .rotationEffect(.degrees((phase * 220).truncatingRemainder(dividingBy: 360)))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size)
    }
}

struct RenderedMarkdownText: View {
    let sourceText: String
    let alignment: Alignment
    var allowsTextSelection: Bool = true
    var expandsToAvailableWidth: Bool = true

    var body: some View {
        Group {
            if allowsTextSelection {
                StructuredText(
                    markdown: markdownSourceText,
                    syntaxExtensions: [.math]
                )
                .textual.textSelection(.enabled)
            } else {
                StructuredText(
                    markdown: markdownSourceText,
                    syntaxExtensions: [.math]
                )
            }
        }
        .modifier(MarkdownWidthModifier(expandsToAvailableWidth: expandsToAvailableWidth, alignment: alignment))
    }

    private var markdownSourceText: String {
        let normalized = sourceText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let displayMathNormalized = replacingMatches(
            pattern: #"(?s)\\\[\s*(.*?)\s*\\\]"#,
            in: normalized,
            with: "\n\n```math\n$1\n```\n\n"
        )

        let blockMathNormalized = replacingMatches(
            pattern: #"(?s)\$\$\s*(.*?)\s*\$\$"#,
            in: displayMathNormalized,
            with: "\n\n```math\n$1\n```\n\n"
        )

        let inlineMathNormalized = replacingMatches(
            pattern: #"\\\((.+?)\\\)"#,
            in: blockMathNormalized,
            with: #"$\1$"#
        )

        let segments = inlineMathNormalized.components(separatedBy: "```math\n")
        guard segments.count > 1 else {
            return preservingSingleLineBreaks(in: inlineMathNormalized)
        }

        var rebuilt = preservingSingleLineBreaks(in: segments[0])
        for segment in segments.dropFirst() {
            let parts = segment.components(separatedBy: "\n```")
            guard let mathBody = parts.first else {
                rebuilt += "```math\n" + preservingSingleLineBreaks(in: segment)
                continue
            }

            rebuilt += "```math\n\(mathBody)\n```"

            if parts.count > 1 {
                rebuilt += preservingSingleLineBreaks(in: parts.dropFirst().joined(separator: "\n```"))
            }
        }

        return rebuilt
    }

    private func preservingSingleLineBreaks(in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?<!\\n)\\n(?!\\n)") else {
            return text
        }

        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: range,
            withTemplate: "  \n"
        )
    }

    private func replacingMatches(pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text
        }

        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: range,
            withTemplate: template
        )
    }
}

private struct MarkdownWidthModifier: ViewModifier {
    let expandsToAvailableWidth: Bool
    let alignment: Alignment

    @ViewBuilder
    func body(content: Content) -> some View {
        if expandsToAvailableWidth {
            content.frame(maxWidth: .infinity, alignment: alignment)
        } else {
            content
        }
    }
}

struct CompactMarkdownPreviewText: View {
    let sourceText: String
    let lineLimit: Int

    var body: some View {
        Text(attributedPreview)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
    }

    private var attributedPreview: AttributedString {
        let normalized = sourceText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard normalized.isEmpty == false else {
            return AttributedString("")
        }

        do {
            return try AttributedString(
                markdown: normalized,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace
                )
            )
        } catch {
            return AttributedString(normalized)
        }
    }
}
