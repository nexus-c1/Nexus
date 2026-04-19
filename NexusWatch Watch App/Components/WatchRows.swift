import SwiftUI
import Textual

struct ConversationRow: View {
    let summary: WatchConversationSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.title)
                .font(.headline)
                .lineLimit(1)
            Text(previewText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if let projectTitle = summary.projectTitle {
                Text(projectTitle)
                    .font(.caption2)
                    .foregroundStyle(.blue)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private var previewText: AttributedString {
        let normalized = summary.preview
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

struct ProjectRow: View {
    let summary: WatchProjectSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.title)
                .font(.headline)
                .lineLimit(1)
            Text("\(summary.conversationCount) chats")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(summary.storageLabel)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}


struct LabeledRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
}


struct StepperRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    var suffix: String? = nil

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(title)
                    .font(.footnote)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer()
                Text("\(value)\(suffix ?? "")")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct WatchRenderedMarkdownText: View {
    let sourceText: String
    let foregroundStyle: AnyShapeStyle

    var body: some View {
        StructuredText(markdown: normalizedMarkdown)
            .font(.body)
            .foregroundStyle(foregroundStyle)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var normalizedMarkdown: String {
        sourceText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }
}
