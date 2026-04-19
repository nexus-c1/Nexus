import SwiftUI
import SwiftData
import OSLog
import AcknowList
#if canImport(FoundationModels)
import FoundationModels
#endif

struct SettingsTextFieldRow: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(title))
                .font(.subheadline.weight(.semibold))
            TextField(LocalizedStringKey(title), text: $text)
                .textFieldStyle(.roundedBorder)
#if !os(macOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif
        }
    }
}

struct SettingsSecureFieldRow: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(title))
                .font(.subheadline.weight(.semibold))
            SecureField(LocalizedStringKey(title), text: $text)
                .textFieldStyle(.roundedBorder)
#if !os(macOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif
        }
    }
}

struct SettingsPromptEditor: View {
    let title: String
    @Binding var prompt: String
    let footer: String
    let onRestoreDefault: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Text(LocalizedStringKey(title))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let onRestoreDefault {
                    Button(AppLocalization.string("Restore Default", default: "Restore Default"), action: onRestoreDefault)
#if os(macOS)
                        .buttonStyle(.bordered)
#else
                        .buttonStyle(.bordered)
#endif
                        .modifier(SettingsLiquidGlassActionButtonModifier())
                }
            }
            TextEditor(text: $prompt)
                .frame(minHeight: 160)
                .scrollContentBackground(.hidden)
#if os(macOS)
                .padding(8)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
#else
                .padding(8)
                .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
#endif
            Text(LocalizedStringKey(footer))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct TemperatureStepperRow: View {
    let title: String
    @Binding var value: Double

    var body: some View {
#if os(macOS)
        Stepper(value: $value, in: 0...2, step: 0.1) {
            HStack {
                Text(LocalizedStringKey(title))
                Spacer()
                Text(value.formatted(.number.precision(.fractionLength(1))))
                    .foregroundStyle(.secondary)
            }
        }
#else
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(LocalizedStringKey(title))
                Spacer()
                Text(value.formatted(.number.precision(.fractionLength(1))))
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: 0...2, step: 0.1)
        }
#endif
    }
}

struct SettingsLiquidGlassActionButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(.glass)
    }
}

struct SettingsCircularButtonModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        content
            .glassEffect(.regular.tint(tint).interactive(), in: .circle)
    }
}

struct OpenAIModelListPayload: Decodable {
    let data: [OpenAIModelListEntry]
}

struct OpenAIModelListEntry: Decodable {
    let id: String
}

enum SettingsFetchError: LocalizedError {
    case invalidBaseURL
    case invalidResponse
    case httpFailure(Int)
    case emptyCatalog

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            AppLocalization.string("The configured base URL is invalid.", default: "The configured base URL is invalid.")
        case .invalidResponse:
            AppLocalization.string("The model list request returned an invalid response.", default: "The model list request returned an invalid response.")
        case .httpFailure(let statusCode):
            AppLocalization.format("The model list request failed with status %lld.", default: "The model list request failed with status %lld.", statusCode)
        case .emptyCatalog:
            AppLocalization.string("The provider returned an empty model list.", default: "The provider returned an empty model list.")
        }
    }
}
