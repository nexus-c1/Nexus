import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif
#if os(macOS)
import AppKit
#endif
#if canImport(SwiftTerm)
import SwiftTerm
#endif

struct LocalShellRuntimeConsolePage: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [ModelServiceSettings]
    @ObservedObject private var runtimeStore = LocalShellRuntimeStore.shared

    @State private var selectedSessionID: UUID?
    @State private var startupLogsCollapsed = false

    var body: some View {
        Group {
            if let settings {
                VStack(alignment: .leading, spacing: 16) {
                    header(settings: settings)
                    shellToolbar(settings: settings)
                    consoleContent(settings: settings)
                }
                .padding()
                .task {
                    await runtimeStore.reload(using: configuration(from: settings))
                    if let activeSessionID = runtimeStore.activeSessionID {
                        selectedSessionID = activeSessionID
                        _ = try? await runtimeStore.startSession(
                            sessionID: activeSessionID,
                            using: configuration(from: settings)
                        )
                    } else {
                        let session = try? await runtimeStore.createSession(using: configuration(from: settings))
                        selectedSessionID = session?.id
                    }
                }
                .onChange(of: selectedSession?.sessionState) { _, newValue in
                    let hasShellProcess = selectedSession?.shellProcessID != nil
                    guard hasShellProcess else { return }
                    switch newValue {
                    case .running:
                        startupLogsCollapsed = true
                    default:
                        break
                    }
                }
            } else {
                ContentUnavailableView(
                    AppLocalization.string("Shell Console Unavailable", default: "Shell Console Unavailable"),
                    systemImage: "terminal",
                    description: Text(AppLocalization.string("The model settings store could not be loaded.", default: "The model settings store could not be loaded."))
                )
            }
        }
        .navigationTitle(AppLocalization.string("Shell Console", default: "Shell Console"))
#if !os(macOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .alert(
            AppLocalization.string("Local Shell Runtime", default: "Local Shell Runtime"),
            isPresented: Binding(
                get: { runtimeStore.lastErrorMessage?.isEmpty == false },
                set: { newValue in
                    if newValue == false {
                        runtimeStore.lastErrorMessage = nil
                    }
                }
            )
        ) {
            Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {}
        } message: {
            Text(runtimeStore.lastErrorMessage ?? "")
        }
    }

    private var settings: ModelServiceSettings? {
        records.first { $0.singletonID == ModelServiceSettings.defaultSingletonID } ?? records.first
    }

    private var selectedSession: LocalShellRuntimeSessionSnapshot? {
        let resolvedSessionID = selectedSessionID ?? runtimeStore.activeSessionID
        return runtimeStore.sessions.first(where: { $0.id == resolvedSessionID })
    }

    @ViewBuilder
    private var startupLogsLabel: some View {
        HStack {
            Text(AppLocalization.string("Startup Logs", default: "Startup Logs"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer()
            if let startupStatusMessage = runtimeStore.startupStatusMessage, startupStatusMessage.isEmpty == false {
                Text(startupStatusMessage)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var startupLogsSection: some View {
        if runtimeStore.startupLogLines.isEmpty == false {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    startupLogsCollapsed.toggle()
                }
            } label: {
                startupLogsLabel
            }
            .buttonStyle(.plain)

            if startupLogsCollapsed == false {
                LocalShellRuntimeStartupLogView(lines: runtimeStore.startupLogLines)
                    .frame(height: 160)
            }
        }
    }

    @ViewBuilder
    private func consoleContent(settings: ModelServiceSettings) -> some View {
        if let session = selectedSession {
            VStack(alignment: .leading, spacing: 12) {
                LocalShellRuntimeTerminalSurface(
                    transcript: session.terminalTranscriptValue,
                    onResize: { columns, rows in
                        Task {
                            do {
                                _ = try await runtimeStore.resizeSession(
                                    sessionID: session.id,
                                    columns: columns,
                                    rows: rows,
                                    using: configuration(from: settings)
                                )
                            } catch {
                                runtimeStore.lastErrorMessage = error.localizedDescription
                            }
                        }
                    },
                    onInput: { input in
                        Task {
                            do {
                                _ = try await runtimeStore.sendInput(
                                    input,
                                    sessionID: session.id,
                                    using: configuration(from: settings)
                                )
                            } catch {
                                runtimeStore.lastErrorMessage = error.localizedDescription
                            }
                        }
                    }
                )
                startupLogsSection
            }
            .padding(16)
            .background(consoleSurfaceBackground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView(
                AppLocalization.string("No Shell Session", default: "No Shell Session"),
                systemImage: "terminal",
                description: Text(AppLocalization.string("Create a shell session to begin typing directly into the terminal.", default: "Create a shell session to begin typing directly into the terminal."))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(consoleSurfaceBackground)
        }
    }

    @ViewBuilder
    private func header(settings: ModelServiceSettings) -> some View {
        let configuration = configuration(from: settings)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(AppLocalization.string("Local Shell Runtime", default: "Local Shell Runtime"))
                        .font(.headline)
                    HStack(spacing: 8) {
                        statusBadge(
                            title: AppLocalization.format(
                                "Storage: %@",
                                default: "Storage: %@",
                                configuration.storageLocation.displayName
                            ),
                            systemImage: configuration.storageLocation == .local ? "internaldrive" : "icloud"
                        )
                        if let selectedSession {
                            statusBadge(
                                title: selectedSession.sessionState.displayName,
                                systemImage: selectedSession.sessionState == .failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                                tint: selectedSession.sessionState == .failed ? .red : .secondary
                            )
                            if let pid = selectedSession.shellProcessID {
                                statusBadge(title: "PID \(pid)", systemImage: "cpu")
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                if runtimeStore.startupLogLines.isEmpty == false {
                    iconActionButton(
                        systemImage: startupLogsCollapsed ? "list.bullet.rectangle" : "list.bullet.rectangle.fill",
                        accessibilityTitle: AppLocalization.string("Startup Logs", default: "Startup Logs")
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            startupLogsCollapsed.toggle()
                        }
                    }
                }
            }

            Text(selectedSession?.currentWorkingDirectory ?? configuration.defaultWorkingDirectory)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if let startupStatusMessage = runtimeStore.startupStatusMessage,
               startupStatusMessage.isEmpty == false,
               startupLogsCollapsed {
                Text(startupStatusMessage)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func shellToolbar(settings: ModelServiceSettings) -> some View {
        let sessionActionsDisabled = selectedSession == nil

        HStack(spacing: 12) {
            if runtimeStore.sessions.isEmpty == false {
                Menu {
                    Picker(
                        AppLocalization.string("Active Session", default: "Active Session"),
                        selection: Binding(
                            get: { selectedSessionID ?? runtimeStore.activeSessionID },
                            set: { newValue in
                                selectedSessionID = newValue
                                if let newValue {
                                    Task {
                                        _ = try? await runtimeStore.startSession(
                                            sessionID: newValue,
                                            using: configuration(from: settings)
                                        )
                                    }
                                }
                            }
                        )
                    ) {
                        ForEach(runtimeStore.sessions) { session in
                            Text(session.title).tag(Optional(session.id))
                        }
                    }
                } label: {
                    sessionSelectorButton(count: runtimeStore.sessions.count)
                }
                .menuStyle(.button)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                iconActionButton(
                    systemImage: "plus",
                    accessibilityTitle: AppLocalization.string("New Session", default: "New Session")
                ) {
                    Task {
                        runtimeStore.clearStartupLogs()
                        startupLogsCollapsed = true
                        let session = try? await runtimeStore.createSession(using: configuration(from: settings))
                        selectedSessionID = session?.id
                    }
                }

                iconActionButton(
                    systemImage: "pause.fill",
                    accessibilityTitle: AppLocalization.string("Interrupt", default: "Interrupt"),
                    isDisabled: sessionActionsDisabled
                ) {
                    Task {
                        guard let selectedSessionID else { return }
                        _ = try? await runtimeStore.interruptSession(
                            sessionID: selectedSessionID,
                            using: configuration(from: settings)
                        )
                    }
                }

                iconActionButton(
                    systemImage: "eraser.fill",
                    accessibilityTitle: AppLocalization.string("Clear", default: "Clear"),
                    isDisabled: sessionActionsDisabled
                ) {
                    guard let selectedSessionID else { return }
                    _ = try? runtimeStore.clearTranscript(
                        sessionID: selectedSessionID,
                        using: configuration(from: settings)
                    )
                }

                iconActionButton(
                    systemImage: "trash",
                    accessibilityTitle: AppLocalization.string("Delete", default: "Delete"),
                    tint: .secondary,
                    isDisabled: sessionActionsDisabled
                ) {
                    Task {
                        guard let selectedSessionID else { return }
                        do {
                            try await runtimeStore.deleteSession(
                                sessionID: selectedSessionID,
                                using: configuration(from: settings)
                            )
                            self.selectedSessionID = runtimeStore.activeSessionID
                        } catch {
                            runtimeStore.lastErrorMessage = error.localizedDescription
                        }
                    }
                }

                iconActionButton(
                    systemImage: "stop.fill",
                    accessibilityTitle: AppLocalization.string("Stop", default: "Stop"),
                    tint: .red,
                    isDisabled: sessionActionsDisabled
                ) {
                    Task {
                        guard let selectedSessionID else { return }
                        _ = try? await runtimeStore.terminateSession(
                            sessionID: selectedSessionID,
                            using: configuration(from: settings)
                        )
                    }
                }

                if runtimeStore.startupLogLines.isEmpty == false {
                    iconActionButton(
                        systemImage: "list.bullet.rectangle",
                        accessibilityTitle: AppLocalization.string("Startup Logs", default: "Startup Logs")
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            startupLogsCollapsed.toggle()
                        }
                    }
                }

                if runtimeStore.startupLogLines.isEmpty == false {
                    iconActionButton(
                        systemImage: "trash.slash",
                        accessibilityTitle: AppLocalization.string("Clear Logs", default: "Clear Logs")
                    ) {
                        runtimeStore.clearStartupLogs()
                        startupLogsCollapsed = true
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(toolbarBackground)
    }

    private func configuration(from settings: ModelServiceSettings) -> LocalShellRuntimeExecutionConfiguration {
        LocalShellRuntimeExecutionConfiguration(
            storageLocation: LocalShellRuntimeStorageLocation(rawValue: settings.localShellRuntimeStorageLocationRawValue ?? "") ?? .local,
            defaultWorkingDirectory: settings.localShellRuntimeDefaultWorkingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? settings.localShellRuntimeDefaultWorkingDirectory!
                : "/",
            timeoutSeconds: max(settings.localShellRuntimeTimeoutSeconds ?? 4, 1),
            maxOutputCharacters: max(settings.localShellRuntimeMaxOutputCharacters ?? 6000, 500)
        )
    }

    @ViewBuilder
    private func statusBadge(title: String, systemImage: String, tint: SwiftUI.Color = .secondary) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.thinMaterial, in: Capsule())
    }

    @ViewBuilder
    private func sessionSelectorButton(count: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 14, weight: .semibold))
            Text("\(count)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .accessibilityLabel(AppLocalization.string("Active Session", default: "Active Session"))
    }

    @ViewBuilder
    private func iconActionButton(
        systemImage: String,
        accessibilityTitle: String,
        tint: SwiftUI.Color = .primary,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            iconButtonLabel(systemImage: systemImage, tint: tint)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(accessibilityTitle)
    }

    @ViewBuilder
    private func iconButtonLabel(systemImage: String, tint: SwiftUI.Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var toolbarBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(.thinMaterial)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    @ViewBuilder
    private var consoleSurfaceBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(.thinMaterial)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}
