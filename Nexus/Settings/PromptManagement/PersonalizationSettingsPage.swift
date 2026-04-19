import SwiftUI
import SwiftData

struct PersonalizationSettingsPage: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]

    var body: some View {
        Group {
            if let settings {
                Form {
                    Section {
                        TextField(
                            AppLocalization.string("Assistant Name", default: "Assistant Name"),
                            text: binding(for: settings, keyPath: \.preferredAssistantName)
                        )

                        TextField(
                            AppLocalization.string("Your Name", default: "Your Name"),
                            text: binding(for: settings, keyPath: \.preferredUserName)
                        )
                    } header: {
                        Text(AppLocalization.string("Personalization", default: "Personalization"))
                    } footer: {
                        Text(AppLocalization.string("These names are added to the beginning of the system prompt so Nexus can address both sides consistently.", default: "These names are added to the beginning of the system prompt so Nexus can address both sides consistently."))
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Personalization Unavailable", default: "Personalization Unavailable"),
                    systemImage: "person.text.rectangle",
                    description: Text(AppLocalization.string("The settings store could not be loaded.", default: "The settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Personalization", default: "Personalization"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private func binding(
        for settings: ModelServiceSettings,
        keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>
    ) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                settings[keyPath: keyPath] = trimmed.isEmpty ? nil : trimmed
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }
}
