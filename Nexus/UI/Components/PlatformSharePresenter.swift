import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct PlatformSharePresenter: ViewModifier {
    @Binding var sharedFile: SharedExportFile?

    func body(content: Content) -> some View {
#if os(macOS)
        content
            .background(MacSharePresenter(sharedFile: $sharedFile))
#else
        content
            .sheet(item: $sharedFile) { file in
                ActivityView(items: activityItems(for: file))
            }
#endif
    }

#if os(iOS)
    private func activityItems(for file: SharedExportFile) -> [Any] {
        if let url = file.url {
            return [url]
        }
        if let image = file.image {
            return [image]
        }
        return []
    }
#endif
}

extension View {
    func platformSharePresenter(sharedFile: Binding<SharedExportFile?>) -> some View {
        modifier(PlatformSharePresenter(sharedFile: sharedFile))
    }
}

#if os(iOS)
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#elseif os(macOS)
private struct MacSharePresenter: NSViewRepresentable {
    @Binding var sharedFile: SharedExportFile?

    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let sharedFile,
              context.coordinator.presentedID != sharedFile.id else {
            return
        }

        context.coordinator.presentedID = sharedFile.id
        let url = sharedFile.url

        DispatchQueue.main.async {
            if let url {
                let picker = NSSharingServicePicker(items: [url])
                picker.show(relativeTo: nsView.bounds, of: nsView, preferredEdge: .minY)
            }
            self.sharedFile = nil
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var presentedID: UUID?
    }
}
#endif
