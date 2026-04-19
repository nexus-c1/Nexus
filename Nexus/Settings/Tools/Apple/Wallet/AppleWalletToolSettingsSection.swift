import Foundation
import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct AppleWalletToolSettingsSection: View {
    @Environment(\.modelContext) private var modelContext

    let settings: ModelServiceSettings

    @State private var isImportingSigner = false
    @State private var isImportingWWDR = false
    @State private var signerPassword = ""
    @State private var errorMessage: String?

    var body: some View {
        Picker(
            AppLocalization.string("Tool Access Mode", default: "Tool Access Mode"),
            selection: walletAccessModeBinding
        ) {
            Text(AppLocalization.string("Read Only", default: "Read Only"))
                .tag(AppleWalletToolAccessMode.readOnly)
            Text(AppLocalization.string("Read & Write", default: "Read & Write"))
                .tag(AppleWalletToolAccessMode.readWrite)
        }

        Text(
            AppLocalization.string(
                "Read-only allows the model to list and export existing passes. Read & Write also allows creating, updating, and deleting passes.",
                default: "Read-only allows the model to list and export existing passes. Read & Write also allows creating, updating, and deleting passes."
            )
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        SettingsTextFieldRow(
            title: AppLocalization.string("Pass Type Identifier", default: "Pass Type Identifier"),
            text: stringBinding(\.walletPassTypeIdentifier)
        )
        SettingsTextFieldRow(
            title: AppLocalization.string("Team Identifier", default: "Team Identifier"),
            text: stringBinding(\.walletTeamIdentifier)
        )
        SettingsTextFieldRow(
            title: AppLocalization.string("Organization Name", default: "Organization Name"),
            text: stringBinding(\.walletOrganizationName)
        )
        SettingsSecureFieldRow(
            title: AppLocalization.string("Certificate Password", default: "Certificate Password"),
            text: $signerPassword
        )

        LabeledContent(
            AppLocalization.string("Pass Certificate", default: "Pass Certificate"),
            value: (settings.walletSignerDisplayName ?? "").isEmpty
                ? AppLocalization.string("Not Imported", default: "Not Imported")
                : (settings.walletSignerDisplayName ?? "")
        )
        LabeledContent(
            AppLocalization.string("WWDR Certificate", default: "WWDR Certificate"),
            value: (settings.walletWWDRDisplayName ?? "").isEmpty
                ? AppLocalization.string("Not Imported", default: "Not Imported")
                : (settings.walletWWDRDisplayName ?? "")
        )

        Button(AppLocalization.string("Import Pass Certificate", default: "Import Pass Certificate")) {
            isImportingSigner = true
        }
        Button(AppLocalization.string("Import WWDR Certificate", default: "Import WWDR Certificate")) {
            isImportingWWDR = true
        }

        if (settings.walletSignerDisplayName ?? "").isEmpty == false {
            Button(AppLocalization.string("Remove Pass Certificate", default: "Remove Pass Certificate"), role: .destructive) {
                WalletCredentialStore.delete(kind: .signerP12)
                WalletCredentialStore.delete(kind: .signerPassword)
                settings.walletSignerDisplayName = nil
                settings.updatedAt = .now
                try? modelContext.save()
            }
        }

        if (settings.walletWWDRDisplayName ?? "").isEmpty == false {
            Button(AppLocalization.string("Remove WWDR Certificate", default: "Remove WWDR Certificate"), role: .destructive) {
                WalletCredentialStore.delete(kind: .wwdrCertificate)
                settings.walletWWDRDisplayName = nil
                settings.updatedAt = .now
                try? modelContext.save()
            }
        }

        Text(
            AppLocalization.string(
                "Wallet passes must be signed. Import the pass certificate (.p12) and the Apple WWDR certificate before creating passes.",
                default: "Wallet passes must be signed. Import the pass certificate (.p12) and the Apple WWDR certificate before creating passes."
            )
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        Text(
            AppLocalization.string(
                "Allowed Templates. Leave every template off to allow all templates.",
                default: "Allowed Templates. Leave every template off to allow all templates."
            )
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        ForEach(WalletPassTemplateKind.allCases) { template in
            Toggle(isOn: templateEnabledBinding(for: template)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(template.displayName)
                    Text(template.toolDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingSigner,
            allowedContentTypes: [.data]
        ) { result in
            handleSignerImport(result)
        }
        .fileImporter(
            isPresented: $isImportingWWDR,
            allowedContentTypes: [.data]
        ) { result in
            handleWWDRImport(result)
        }
        .alert(
            AppLocalization.string("Wallet Error", default: "Wallet Error"),
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { isPresented in
                    if isPresented == false {
                        errorMessage = nil
                    }
                }
            )
        ) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            WalletPassSettingsResolver.applyManagedDefaultsIfNeeded(to: settings, modelContext: modelContext)
        }
    }

    private var walletAccessModeBinding: Binding<AppleWalletToolAccessMode> {
        Binding(
            get: { AppleWalletToolAccessMode(rawValue: settings.appleWalletAccessModeRawValue ?? "") ?? .readOnly },
            set: { newValue in
                settings.appleWalletAccessModeRawValue = newValue.rawValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func stringBinding(
        _ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, String?>
    ) -> Binding<String> {
        Binding(
            get: { settings[keyPath: keyPath] ?? "" },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private var selectedTemplateIdentifiers: Set<String> {
        let selected = Set(
            (settings.appleWalletAllowedTemplateIdentifiersRawValue ?? "")
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
        )
        return selected.isEmpty ? Set(WalletPassTemplateKind.allCases.map(\.rawValue)) : selected
    }

    private func templateEnabledBinding(for template: WalletPassTemplateKind) -> Binding<Bool> {
        Binding(
            get: { selectedTemplateIdentifiers.contains(template.rawValue) },
            set: { newValue in
                var selected = selectedTemplateIdentifiers
                let allTemplates = Set(WalletPassTemplateKind.allCases.map(\.rawValue))
                if newValue {
                    selected.insert(template.rawValue)
                } else {
                    selected.remove(template.rawValue)
                }
                settings.appleWalletAllowedTemplateIdentifiersRawValue = selected == allTemplates
                    ? nil
                    : selected.sorted().joined(separator: "\n")
                settings.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func handleSignerImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else {
                throw AppleWalletToolError.signerNotConfigured
            }
            defer { url.stopAccessingSecurityScopedResource() }
            let data = try Data(contentsOf: url)
            guard signerPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                throw AppleWalletToolError.signerNotConfigured
            }
            WalletCredentialStore.save(data: data, kind: .signerP12)
            WalletCredentialStore.save(data: Data(signerPassword.utf8), kind: .signerPassword)
            settings.walletSignerDisplayName = url.lastPathComponent
            if (settings.walletPassTypeIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                settings.walletPassTypeIdentifier = WalletPassManagedDefaults.resolvedPassTypeIdentifier(from: settings)
            }
            if (settings.walletOrganizationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                settings.walletOrganizationName = WalletPassManagedDefaults.resolvedOrganizationName(from: settings)
            }
            settings.updatedAt = .now
            try? modelContext.save()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleWWDRImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else {
                throw AppleWalletToolError.signerNotConfigured
            }
            defer { url.stopAccessingSecurityScopedResource() }
            let data = try Data(contentsOf: url)
            WalletCredentialStore.save(data: data, kind: .wwdrCertificate)
            settings.walletWWDRDisplayName = url.lastPathComponent
            settings.updatedAt = .now
            try? modelContext.save()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
