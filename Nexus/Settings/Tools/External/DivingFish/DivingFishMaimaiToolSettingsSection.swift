import SwiftUI
import SwiftData

enum InlineDivingFishMaimaiVerificationState: Equatable {
    case idle
    case verifying
    case verified(String)
    case failed(String)

    var message: String {
        switch self {
        case .idle:
            AppLocalization.string(
                "Waiting for a saved Diving Fish maimai username and password.",
                default: "Waiting for a saved Diving Fish maimai username and password."
            )
        case .verifying:
            AppLocalization.string(
                "Checking Diving Fish maimai connectivity…",
                default: "Checking Diving Fish maimai connectivity…"
            )
        case .verified(let message):
            message
        case .failed(let message):
            message
        }
    }

    var isVerified: Bool {
        if case .verified = self {
            return true
        }
        return false
    }
}

struct DivingFishMaimaiToolSettingsSection: View {
    @Environment(\.modelContext) private var modelContext

    let settings: ModelServiceSettings

    @State private var passwordDraft = ""
    @State private var hasLoadedPassword = false
    @State private var verificationState: InlineDivingFishMaimaiVerificationState = .idle
    @State private var lastVerificationSignature: String?

    var body: some View {
        Text(
            AppLocalization.string(
                "Store the Diving Fish maimai username here and the password in Keychain so the tool can verify the account, read the signed-in profile, and fetch the signed-in records.",
                default: "Store the Diving Fish maimai username here and the password in Keychain so the tool can verify the account, read the signed-in profile, and fetch the signed-in records."
            )
        )
        .foregroundStyle(.secondary)

        TextField(
            AppLocalization.string("Username", default: "Username"),
            text: usernameBinding
        )
#if os(iOS)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
#endif

        SecureField(
            AppLocalization.string("Password", default: "Password"),
            text: $passwordDraft
        )
        .onChange(of: passwordDraft) { _, newValue in
            guard hasLoadedPassword else {
                return
            }
            if newValue.isEmpty {
                DivingFishMaimaiCredentialStore.deletePassword()
            } else {
                DivingFishMaimaiCredentialStore.savePassword(newValue)
            }
            lastVerificationSignature = nil
            if case .verified = verificationState {
                verificationState = .idle
            }
        }

        Text(
            AppLocalization.string(
                "The password is stored in the system Keychain and is never written to audit logs or tool call payloads.",
                default: "The password is stored in the system Keychain and is never written to audit logs or tool call payloads."
            )
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        Button(role: .destructive) {
            passwordDraft = ""
            DivingFishMaimaiCredentialStore.deletePassword()
            lastVerificationSignature = nil
            verificationState = .idle
        } label: {
            Label(
                AppLocalization.string("Clear Saved Password", default: "Clear Saved Password"),
                systemImage: "trash"
            )
        }

        HStack(spacing: 10) {
            if case .verifying = verificationState {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: verificationState.isVerified ? "checkmark.circle.fill" : "clock.badge.exclamationmark")
                    .foregroundStyle(verificationState.isVerified ? .green : .secondary)
            }

            Text(verificationState.message)
                .font(.caption)
                .foregroundStyle(verificationState.isVerified ? .green : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Button {
            Task {
                await verifyConnection(force: true)
            }
        } label: {
            Label(
                AppLocalization.string("Check Connection", default: "Check Connection"),
                systemImage: "network"
            )
        }
        .disabled(credentialsSignature == "missing")
        .task {
            loadSavedPasswordIfNeeded()
        }
        .task(id: credentialsSignature) {
            await verifyConnection(force: false)
        }
    }

    private var usernameBinding: Binding<String> {
        Binding(
            get: { settings.divingFishMaimaiUsername ?? "" },
            set: { newValue in
                settings.divingFishMaimaiUsername = newValue
                settings.updatedAt = .now
                try? modelContext.save()
                lastVerificationSignature = nil
                if case .verified = verificationState {
                    verificationState = .idle
                }
            }
        )
    }

    private var credentialsSignature: String {
        let username = (settings.divingFishMaimaiUsername ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasPassword = passwordDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        guard username.isEmpty == false, hasPassword else {
            return "missing"
        }
        return "\(username)|\(passwordDraft)"
    }

    private func loadSavedPasswordIfNeeded() {
        guard hasLoadedPassword == false else {
            return
        }
        passwordDraft = DivingFishMaimaiCredentialStore.loadPassword() ?? ""
        hasLoadedPassword = true
    }

    @MainActor
    private func verifyConnection(force: Bool) async {
        let signature = credentialsSignature
        guard signature != "missing" else {
            verificationState = .idle
            return
        }
        guard force || lastVerificationSignature != signature || verificationState.isVerified == false else {
            return
        }

        verificationState = .verifying
        do {
            let username = (settings.divingFishMaimaiUsername ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let payload = try await DivingFishMaimaiService.verifySavedCredentials(
                username: username,
                password: passwordDraft
            )
            let nickname = (payload["nickname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            verificationState = .verified(
                AppLocalization.format(
                    "Connected as %@.",
                    default: "Connected as %@.",
                    nickname?.isEmpty == false ? nickname! : username
                )
            )
            lastVerificationSignature = signature
        } catch {
            verificationState = .failed(error.localizedDescription)
        }
    }
}
