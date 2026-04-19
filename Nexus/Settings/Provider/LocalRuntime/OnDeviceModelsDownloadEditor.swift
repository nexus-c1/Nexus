import SwiftUI

struct OnDeviceModelsDownloadDraft {
    var displayName = ""
    var runtimeModelIdentifier = ""
    var downloadURL = ""
    var sourceLabel = ""
    var detailsText = ""
}

struct OnDeviceModelsDownloadEditor: View {
    @Binding var draft: OnDeviceModelsDownloadDraft
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        Form {
            Section {
                TextField(AppLocalization.string("Display Name", default: "Display Name"), text: $draft.displayName)
                TextField(AppLocalization.string("Runtime Model Identifier", default: "Runtime Model Identifier"), text: $draft.runtimeModelIdentifier)
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
                TextField(AppLocalization.string("Download URL", default: "Download URL"), text: $draft.downloadURL)
#if !os(macOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
#endif
            } header: {
                Text(AppLocalization.string("Model Download", default: "Model Download"))
            }

            Section {
                TextField(AppLocalization.string("Source Label", default: "Source Label"), text: $draft.sourceLabel)
                TextField(AppLocalization.string("Notes", default: "Notes"), text: $draft.detailsText, axis: .vertical)
                    .lineLimit(3...5)
            } header: {
                Text(AppLocalization.string("Metadata", default: "Metadata"))
            } footer: {
                Text(AppLocalization.string("The download is stored in Nexus application support and can be installed again later if you keep the entry.", default: "The download is stored in Nexus application support and can be installed again later if you keep the entry."))
            }
        }
        .navigationTitle(AppLocalization.string("Add Download", default: "Add Download"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(AppLocalization.string("Cancel", default: "Cancel"), action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppLocalization.string("Save", default: "Save"), action: onSave)
            }
        }
    }
}
