#if os(iOS)
import SwiftUI
import UIKit

struct ConversationScreenshotRegistration: UIViewRepresentable {
    let conversationTitle: String
    let branchName: String?
    let turns: [ProjectedTurn]

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.update(
            conversationTitle: conversationTitle,
            branchName: branchName,
            turns: turns,
            canvasWidth: resolvedCanvasWidth(for: uiView)
        )
        context.coordinator.attach(to: uiView.window?.windowScene)

        if uiView.window == nil {
            DispatchQueue.main.async {
                context.coordinator.attach(to: uiView.window?.windowScene)
            }
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private func resolvedCanvasWidth(for view: UIView) -> CGFloat {
        let scale = view.window?.screen.scale ?? view.traitCollection.displayScale
        let effectiveScale = scale > 0 ? scale : 3
        if let windowWidth = view.window?.bounds.width, windowWidth > 0 {
            return max(windowWidth * effectiveScale, ConversationExportRenderer.canvasWidth)
        }
        if view.bounds.width > 0 {
            return max(view.bounds.width * effectiveScale, ConversationExportRenderer.canvasWidth)
        }
        return ConversationExportRenderer.canvasWidth
    }

    final class Coordinator {
        private let screenshotDelegate = ScreenshotDelegate()
        private weak var scene: UIWindowScene?

        func update(
            conversationTitle: String,
            branchName: String?,
            turns: [ProjectedTurn],
            canvasWidth: CGFloat
        ) {
            screenshotDelegate.configuration = .init(
                conversationTitle: conversationTitle,
                branchName: branchName,
                turns: turns,
                canvasWidth: max(canvasWidth, 1)
            )
        }

        func attach(to scene: UIWindowScene?) {
            guard self.scene !== scene else {
                return
            }

            detach()
            self.scene = scene
            scene?.screenshotService?.delegate = screenshotDelegate
        }

        func detach() {
            guard let scene else {
                return
            }
            if scene.screenshotService?.delegate === screenshotDelegate {
                scene.screenshotService?.delegate = nil
            }
            self.scene = nil
        }
    }
}

private final class ScreenshotDelegate: NSObject, UIScreenshotServiceDelegate {
    struct Configuration {
        let conversationTitle: String
        let branchName: String?
        let turns: [ProjectedTurn]
        let canvasWidth: CGFloat
    }

    var configuration: Configuration?

    func screenshotService(
        _ screenshotService: UIScreenshotService,
        generatePDFRepresentationWithCompletion completionHandler: @escaping (Data?, Int, CGRect) -> Void
    ) {
        guard let configuration, configuration.turns.isEmpty == false else {
            completionHandler(nil, 0, .zero)
            return
        }

        do {
            let pdfData = try ConversationExportRenderer.makeConversationPDFData(
                conversationTitle: configuration.conversationTitle,
                branchName: configuration.branchName,
                turns: configuration.turns,
                canvasWidth: configuration.canvasWidth
            )
            completionHandler(pdfData, 0, .zero)
        } catch {
            completionHandler(nil, 0, .zero)
        }
    }
}
#endif
