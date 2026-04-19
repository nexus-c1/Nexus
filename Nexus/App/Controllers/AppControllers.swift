import SwiftUI
import SwiftData
import Combine
#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
import WatchConnectivity
#endif
#if os(macOS)
import AppKit
#endif

final class DocumentOpenController: ObservableObject {
    @Published var pendingURL: URL?

    func queue(_ url: URL) {
        pendingURL = url
    }

    func consume() -> URL? {
        defer { pendingURL = nil }
        return pendingURL
    }
}

struct PendingWindowAttachmentDropRequest: Identifiable {
    let id = UUID()
    let conversationID: UUID
    let urls: [URL]
}

final class WindowAttachmentDropController: ObservableObject {
    @Published private(set) var pendingRequest: PendingWindowAttachmentDropRequest?

    func queue(urls: [URL], for conversationID: UUID) {
        pendingRequest = PendingWindowAttachmentDropRequest(conversationID: conversationID, urls: urls)
    }

    func consume(for conversationID: UUID) -> PendingWindowAttachmentDropRequest? {
        guard let pendingRequest, pendingRequest.conversationID == conversationID else {
            return nil
        }
        defer { self.pendingRequest = nil }
        return pendingRequest
    }
}

