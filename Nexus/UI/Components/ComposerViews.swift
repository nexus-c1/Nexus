import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct CircularGlassButtonModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        content
            .glassEffect(.regular.tint(tint).interactive(), in: .circle)
    }
}

struct NativeComposerTextView: View {
    @Binding var text: String
    @Binding var isFocused: Bool
    @Binding var height: CGFloat
    let onSubmit: () -> Void

    var body: some View {
#if os(macOS)
        MacComposerTextView(
            text: $text,
            isFocused: $isFocused,
            height: $height,
            onSubmit: onSubmit
        )
#elseif os(iOS)
        IOSComposerTextView(
            text: $text,
            isFocused: $isFocused,
            height: $height,
            onSubmit: onSubmit
        )
#else
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
#endif
    }
}

#if os(macOS)
struct MacComposerTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    @Binding var height: CGFloat
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let textView = ComposerNSTextView()
        textView.delegate = context.coordinator
        textView.onSubmit = onSubmit
        textView.string = text
        textView.drawsBackground = false
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isFieldEditor = false
        textView.allowsUndo = true
        textView.isContinuousSpellCheckingEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isGrammarCheckingEnabled = true
        textView.isAutomaticTextCompletionEnabled = true
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.font = .preferredFont(forTextStyle: .body)
        textView.textColor = .labelColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.updateHeight()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else {
            return
        }

        let isEditing = textView.window?.firstResponder === textView
        let isExternalTextChange = text != context.coordinator.lastSyncedText
        if textView.string != text,
           (!isEditing || isExternalTextChange),
           !textView.hasMarkedText() {
            textView.string = text
            context.coordinator.lastSyncedText = text
        }
        context.coordinator.updateHeight()

        if isFocused, textView.window?.firstResponder !== textView {
            guard context.coordinator.pendingFocusRequest == false else {
                return
            }
            context.coordinator.pendingFocusRequest = true
            DispatchQueue.main.async {
                context.coordinator.pendingFocusRequest = false
                guard textView.window != nil,
                      textView.window?.firstResponder !== textView else {
                    return
                }
                textView.window?.makeFirstResponder(textView)
            }
        } else if !isFocused, textView.window?.firstResponder === textView {
            DispatchQueue.main.async {
                guard textView.window?.firstResponder === textView else {
                    return
                }
                textView.window?.makeFirstResponder(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MacComposerTextView
        weak var textView: ComposerNSTextView?
        private var pendingHeight: CGFloat?
        private var hasScheduledHeightUpdate = false
        fileprivate var pendingFocusRequest = false
        fileprivate var lastSyncedText: String

        init(parent: MacComposerTextView) {
            self.parent = parent
            self.lastSyncedText = parent.text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else {
                return
            }

            let updatedText = textView.string
            lastSyncedText = updatedText
            if parent.text != updatedText {
                parent.text = updatedText
            }
            updateHeight()
        }

        func textDidBeginEditing(_ notification: Notification) {
            if parent.isFocused == false {
                parent.isFocused = true
            }
        }

        func textDidEndEditing(_ notification: Notification) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func updateHeight() {
            guard let textView,
                  let textContainer = textView.textContainer,
                  let layoutManager = textView.layoutManager else {
                return
            }

            layoutManager.ensureLayout(for: textContainer)
            let usedHeight = layoutManager.usedRect(for: textContainer).height
            let measuredHeight = max(46, min(132, ceil(usedHeight + (textView.textContainerInset.height * 2) + 8)))
            guard abs(parent.height - measuredHeight) > 0.5 else {
                return
            }

            pendingHeight = measuredHeight
            guard hasScheduledHeightUpdate == false else {
                return
            }

            hasScheduledHeightUpdate = true
            DispatchQueue.main.async {
                self.hasScheduledHeightUpdate = false
                guard let pendingHeight = self.pendingHeight else {
                    return
                }

                self.pendingHeight = nil
                guard abs(self.parent.height - pendingHeight) > 0.5 else {
                    return
                }

                self.parent.height = pendingHeight
            }
        }
    }
}

final class ComposerNSTextView: NSTextView {
    var onSubmit: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let isReturnKey = event.keyCode == 36 || event.keyCode == 76
        guard isReturnKey else {
            super.keyDown(with: event)
            return
        }

        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) || modifiers.contains(.shift) || modifiers.contains(.option) {
            super.keyDown(with: event)
            return
        }

        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }

        onSubmit?()
    }

    override func doCommand(by selector: Selector) {
        if selector == #selector(insertLineBreak(_:)) ||
            selector == #selector(insertNewlineIgnoringFieldEditor(_:)) {
            super.doCommand(by: selector)
            return
        }

        guard selector == #selector(insertNewline(_:)) || selector == #selector(insertParagraphSeparator(_:)) else {
            super.doCommand(by: selector)
            return
        }

        if hasMarkedText() {
            super.doCommand(by: selector)
            return
        }

        onSubmit?()
    }
}
#elseif os(iOS)
struct IOSComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    @Binding var height: CGFloat
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> ComposerUITextView {
        let textView = ComposerUITextView()
        textView.delegate = context.coordinator
        textView.onSubmit = onSubmit
        textView.onInsertLineBreak = context.coordinator.insertLineBreak
        textView.backgroundColor = .clear
        textView.font = .preferredFont(forTextStyle: .body)
        textView.textColor = .label
        textView.tintColor = .systemBlue
        textView.autocorrectionType = .yes
        textView.spellCheckingType = .yes
        textView.autocapitalizationType = .sentences
        textView.smartQuotesType = .yes
        textView.smartDashesType = .yes
        textView.smartInsertDeleteType = .yes
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.isScrollEnabled = true
        textView.text = text
        context.coordinator.updateHeight(for: textView)
        return textView
    }

    func updateUIView(_ textView: ComposerUITextView, context: Context) {
        context.coordinator.parent = self
        textView.onSubmit = onSubmit

        let isExternalTextChange = text != context.coordinator.lastSyncedText
        if textView.text != text,
           (!textView.isFirstResponder || isExternalTextChange),
           textView.markedTextRange == nil {
            textView.text = text
            context.coordinator.lastSyncedText = text
        }
        context.coordinator.updateHeight(for: textView)

        if isFocused, textView.isFirstResponder == false {
            guard context.coordinator.pendingFocusRequest == false else {
                return
            }
            context.coordinator.pendingFocusRequest = true
            DispatchQueue.main.async {
                context.coordinator.pendingFocusRequest = false
                guard textView.window != nil,
                      textView.isFirstResponder == false else {
                    return
                }
                textView.becomeFirstResponder()
            }
        } else if !isFocused, textView.isFirstResponder {
            DispatchQueue.main.async {
                guard textView.isFirstResponder else {
                    return
                }
                textView.resignFirstResponder()
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: IOSComposerTextView
        private var pendingHeight: CGFloat?
        private var hasScheduledHeightUpdate = false
        fileprivate var pendingFocusRequest = false
        fileprivate var lastSyncedText: String

        init(parent: IOSComposerTextView) {
            self.parent = parent
            self.lastSyncedText = parent.text
        }

        func textViewDidChange(_ textView: UITextView) {
            lastSyncedText = textView.text
            if parent.text != textView.text {
                parent.text = textView.text
            }
            updateHeight(for: textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            if parent.isFocused == false {
                parent.isFocused = true
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.isFocused {
                parent.isFocused = false
            }
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText replacement: String
        ) -> Bool {
            guard replacement == "\n" else {
                return true
            }

            if textView.markedTextRange != nil {
                return true
            }

            parent.onSubmit()
            return false
        }

        func insertLineBreak(in textView: UITextView) {
            guard let selectedRange = textView.selectedTextRange else {
                return
            }

            textView.replace(selectedRange, withText: "\n")
            textViewDidChange(textView)
        }

        func updateHeight(for textView: UITextView) {
            let fallbackWidth = textView.window?.windowScene?.screen.bounds.width
                ?? textView.window?.bounds.width
                ?? textView.superview?.bounds.width
                ?? 0
            let fittingSize = CGSize(
                width: textView.bounds.width > 0 ? textView.bounds.width : fallbackWidth,
                height: .greatestFiniteMagnitude
            )
            let measuredHeight = max(46, min(132, ceil(textView.sizeThatFits(fittingSize).height)))
            guard abs(parent.height - measuredHeight) > 0.5 else {
                return
            }

            pendingHeight = measuredHeight
            guard hasScheduledHeightUpdate == false else {
                return
            }

            hasScheduledHeightUpdate = true
            DispatchQueue.main.async {
                self.hasScheduledHeightUpdate = false
                guard let pendingHeight = self.pendingHeight else {
                    return
                }

                self.pendingHeight = nil
                guard abs(self.parent.height - pendingHeight) > 0.5 else {
                    return
                }

                self.parent.height = pendingHeight
            }
        }
    }
}

final class ComposerUITextView: UITextView {
    var onSubmit: (() -> Void)?
    var onInsertLineBreak: ((UITextView) -> Void)?

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(
                input: "\r",
                modifierFlags: [.command],
                action: #selector(handleCommandReturn)
            )
        ]
    }

    @objc private func handleCommandReturn() {
        onInsertLineBreak?(self)
    }
}
#endif

struct CapsuleGlassFieldModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .glassEffect(
                .regular.interactive(),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
    }
}
