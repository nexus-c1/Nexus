import SwiftUI

struct OOBEProviderSourcePage: View {
    @Binding var selectedSource: ModelServiceSource?
    let onIconTap: () -> Void

    private let supportedSources: [ModelServiceSource] = [
        .foundationModels,
        .onDeviceModels,
        .localModelServer,
        .openAICompatibleHTTP,
    ]

    var body: some View {
        OOBEPageContainer(
            icon: .system("brain.head.profile"),
            title: AppLocalization.string("Choose Your Model Source", default: "Choose Your Model Source"),
            subtitle: AppLocalization.string("Pick where Nexus should get its first model from. You can refine the connection details on the next page and change this later in Settings.", default: "Pick where Nexus should get its first model from. You can refine the connection details on the next page and change this later in Settings."),
            onIconTap: onIconTap
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(supportedSources, id: \.rawValue) { source in
                    OOBEProviderSourceRow(
                        source: source,
                        isSelected: selectedSource == source
                    ) {
                        selectedSource = source
                    }
                }
            }
        }
    }
}

private struct OOBEProviderSourceRow: View {
    let source: ModelServiceSource
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(source.displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(source.oobeDescription)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 12)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .padding(.top, 2)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.secondary.opacity(isSelected ? 0.12 : 0.08))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(isSelected ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.14), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
