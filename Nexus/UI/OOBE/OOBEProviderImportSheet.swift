import SwiftUI

struct OOBEProviderImportSheet: View {
    @Binding var code: String

    let statusMessage: String?
    let statusIsError: Bool
    let onCancel: () -> Void
    let onApply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(AppLocalization.string("Apply Runtime Configuration", default: "Apply Runtime Configuration"))
                .font(.title3.weight(.semibold))

            Text(AppLocalization.string("Paste the developer runtime configuration code here to apply the provider settings offline and continue setup.", default: "Paste the developer runtime configuration code here to apply the provider settings offline and continue setup."))
                .foregroundStyle(.secondary)

            TextField(
                AppLocalization.string("Runtime Configuration Code", default: "Runtime Configuration Code"),
                text: $code,
                axis: .vertical
            )
            .textFieldStyle(.roundedBorder)
#if !os(macOS)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
#endif

            if let statusMessage, statusMessage.isEmpty == false {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(statusIsError ? .orange : .green)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button(AppLocalization.string("Cancel", default: "Cancel"), action: onCancel)
                    .buttonStyle(.bordered)

                Spacer()

                Button(AppLocalization.string("Apply", default: "Apply"), action: onApply)
                    .buttonStyle(.borderedProminent)
                    .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .navigationTitle(AppLocalization.string("Runtime Code", default: "Runtime Code"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}
