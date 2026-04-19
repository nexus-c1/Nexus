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

struct LocalShellRuntimeStartupLogView: View {
    let lines: [String]

    var body: some View {
        ScrollView {
            Text(lines.isEmpty ? AppLocalization.string("No startup logs yet.", default: "No startup logs yet.") : lines.joined(separator: "\n"))
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(10)
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct LocalShellIntegerAdjustmentRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let suffix: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value)\(suffix ?? "")")
                    .foregroundStyle(.secondary)
            }

            Stepper(value: $value, in: range, step: step) {
                EmptyView()
            }
            .labelsHidden()
        }
    }
}

#if canImport(SwiftTerm)
#if os(macOS)
struct LocalShellRuntimeTerminalSurface: NSViewRepresentable {
    let transcript: String
    let onResize: (Int, Int) -> Void
    let onInput: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onResize: onResize, onInput: onInput)
    }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.08, alpha: 1).cgColor
        context.coordinator.attachTerminal(to: container)
        return container
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.pushTranscriptIfNeeded(transcript)
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let onResize: (Int, Int) -> Void
        let onInput: (String) -> Void
        weak var containerView: NSView?
        weak var terminalView: TerminalView?
        private var pendingTranscript = ""
        private var renderedLength = 0
        private var lastSentSize: (cols: Int, rows: Int)?

        init(onResize: @escaping (Int, Int) -> Void, onInput: @escaping (String) -> Void) {
            self.onResize = onResize
            self.onInput = onInput
        }

        func attachTerminal(to container: NSView) {
            containerView = container
            let terminal = makeTerminalView(frame: container.bounds)
            container.addSubview(terminal)
            terminal.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                terminal.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                terminal.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                terminal.topAnchor.constraint(equalTo: container.topAnchor),
                terminal.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            terminalView = terminal
        }

        func pushTranscriptIfNeeded(_ transcript: String) {
            pendingTranscript = transcript
            guard let terminalView else {
                return
            }
            if transcript.count < renderedLength {
                rebuildTerminalView()
                renderedLength = 0
            }
            let delta = transcript.count >= renderedLength
                ? String(transcript.dropFirst(renderedLength))
                : transcript
            guard delta.isEmpty == false || transcript.isEmpty else {
                return
            }
            terminalView.feed(byteArray: Array(delta.utf8)[...])
            renderedLength = transcript.count
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            let sanitizedCols = max(newCols, 0)
            let sanitizedRows = max(newRows, 0)

            // SwiftTerm can briefly report tiny intermediate sizes during layout.
            // Forwarding those directly to the PTY causes hard wraps like `pw\nd`.
            guard sanitizedCols >= 20, sanitizedRows >= 2 else {
                return
            }
            if let lastSentSize,
               lastSentSize.cols == sanitizedCols,
               lastSentSize.rows == sanitizedRows {
                return
            }
            lastSentSize = (sanitizedCols, sanitizedRows)
            onResize(sanitizedCols, sanitizedRows)
        }

        func setTerminalTitle(source: TerminalView, title: String) {
        }

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            guard let text = String(bytes: data, encoding: .utf8) else {
                return
            }
            onInput(text)
        }

        func scrolled(source: TerminalView, position: Double) {
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String : String]) {
            guard let url = URL(string: link) else {
                return
            }
            NSWorkspace.shared.open(url)
        }

        func bell(source: TerminalView) {
            NSSound.beep()
        }

        func clipboardCopy(source: TerminalView, content: Data) {
            guard let string = String(data: content, encoding: .utf8) else {
                return
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(string, forType: .string)
        }

        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {
        }

        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        }

        private func rebuildTerminalView() {
            guard let containerView else {
                return
            }
            terminalView?.removeFromSuperview()
            let terminal = makeTerminalView(frame: containerView.bounds)
            containerView.addSubview(terminal)
            terminal.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                terminal.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                terminal.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                terminal.topAnchor.constraint(equalTo: containerView.topAnchor),
                terminal.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
            ])
            terminalView = terminal
        }

        private func makeTerminalView(frame: CGRect) -> TerminalView {
            let terminal = TerminalView(frame: frame)
            terminal.terminalDelegate = self
            terminal.nativeBackgroundColor = NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.08, alpha: 1)
            terminal.nativeForegroundColor = NSColor(calibratedWhite: 0.94, alpha: 1)
            terminal.caretColor = NSColor(calibratedRed: 0.54, green: 0.71, blue: 0.97, alpha: 1)
            terminal.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            terminal.wantsLayer = true
            terminal.layer?.backgroundColor = terminal.nativeBackgroundColor.cgColor
            terminal.getTerminal().setCursorStyle(.steadyBlock)
            return terminal
        }
    }
}
#else
struct LocalShellRuntimeTerminalSurface: UIViewRepresentable {
    let transcript: String
    let onResize: (Int, Int) -> Void
    let onInput: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onResize: onResize, onInput: onInput)
    }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1)
        context.coordinator.attachTerminal(to: container)
        return container
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.pushTranscriptIfNeeded(transcript)
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let onResize: (Int, Int) -> Void
        let onInput: (String) -> Void
        weak var containerView: UIView?
        weak var terminalView: TerminalView?
        private var pendingTranscript = ""
        private var renderedLength = 0
        private var lastSentSize: (cols: Int, rows: Int)?

        init(onResize: @escaping (Int, Int) -> Void, onInput: @escaping (String) -> Void) {
            self.onResize = onResize
            self.onInput = onInput
        }

        func attachTerminal(to container: UIView) {
            containerView = container
            let terminal = makeTerminalView(frame: container.bounds)
            container.addSubview(terminal)
            terminal.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                terminal.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                terminal.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                terminal.topAnchor.constraint(equalTo: container.topAnchor),
                terminal.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
            terminalView = terminal
        }

        func pushTranscriptIfNeeded(_ transcript: String) {
            pendingTranscript = transcript
            guard let terminalView else {
                return
            }
            if transcript.count < renderedLength {
                rebuildTerminalView()
                renderedLength = 0
            }
            let delta = transcript.count >= renderedLength
                ? String(transcript.dropFirst(renderedLength))
                : transcript
            guard delta.isEmpty == false || transcript.isEmpty else {
                return
            }
            terminalView.feed(byteArray: Array(delta.utf8)[...])
            renderedLength = transcript.count
        }

        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            let sanitizedCols = max(newCols, 0)
            let sanitizedRows = max(newRows, 0)
            guard sanitizedCols >= 20, sanitizedRows >= 2 else {
                return
            }
            if let lastSentSize,
               lastSentSize.cols == sanitizedCols,
               lastSentSize.rows == sanitizedRows {
                return
            }
            lastSentSize = (sanitizedCols, sanitizedRows)
            onResize(sanitizedCols, sanitizedRows)
        }

        func setTerminalTitle(source: TerminalView, title: String) {
        }

        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            guard let text = String(bytes: data, encoding: .utf8) else {
                return
            }
            onInput(text)
        }

        func scrolled(source: TerminalView, position: Double) {
        }

        func requestOpenLink(source: TerminalView, link: String, params: [String : String]) {
            guard let url = URL(string: link) else {
                return
            }
            UIApplication.shared.open(url)
        }

        func bell(source: TerminalView) {
        }

        func clipboardCopy(source: TerminalView, content: Data) {
            guard let string = String(data: content, encoding: .utf8) else {
                return
            }
            guard UIApplication.shared.applicationState == .active else {
                return
            }
            UIPasteboard.general.string = string
        }

        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {
        }

        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {
        }

        private func rebuildTerminalView() {
            guard let containerView else {
                return
            }
            terminalView?.removeFromSuperview()
            let terminal = makeTerminalView(frame: containerView.bounds)
            containerView.addSubview(terminal)
            terminal.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                terminal.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                terminal.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                terminal.topAnchor.constraint(equalTo: containerView.topAnchor),
                terminal.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
            ])
            terminalView = terminal
            if pendingTranscript.isEmpty == false {
                terminal.feed(byteArray: Array(pendingTranscript.utf8)[...])
                renderedLength = pendingTranscript.count
            }
        }

        private func makeTerminalView(frame: CGRect) -> TerminalView {
            let terminal = TerminalView(frame: frame)
            terminal.terminalDelegate = self
            terminal.nativeBackgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1)
            terminal.nativeForegroundColor = UIColor(white: 0.94, alpha: 1)
            terminal.caretColor = UIColor(red: 0.54, green: 0.71, blue: 0.97, alpha: 1)
            terminal.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            terminal.backgroundColor = terminal.nativeBackgroundColor
            terminal.keyboardAppearance = .dark
            if UIDevice.current.userInterfaceIdiom == .phone {
                terminal.inputAccessoryView = nil
            }
            terminal.getTerminal().setCursorStyle(.steadyBlock)
            return terminal
        }
    }
}
#endif
#endif
