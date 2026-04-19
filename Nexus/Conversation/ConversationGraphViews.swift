import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ConversationMapView: View {
    let graph: ConversationGraph
    let selectedBranchID: UUID?
    let activeTurnID: UUID?
    let selectionMode: Bool
    let selectedNodeIDs: Set<UUID>
    let onToggleSelection: (UUID) -> Void
    let onSelectNode: (GraphNode) -> Void

    @State private var zoomScale: CGFloat = 1
    @State private var renderModel = MapRenderModel()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Spacer()
                Button(action: zoomIn) {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(.bordered)
                Button(action: zoomOut) {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(.bordered)
                Button(action: resetZoom) {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                Text("\(Int(zoomScale * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 48)
            }

            if let renderedGraph = renderModel.graph {
                ZoomableMapScrollView(
                    zoomScale: $zoomScale,
                    contentSize: renderedGraph.contentSize
                ) {
                    MapViewportContent(model: renderModel)
                }
            }
        }
        .scrollIndicators(.visible)
        .scrollClipDisabled()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(mapBackgroundStyle)
        .task {
            renderModel.applySnapshot(
                graph: graph,
                selectedBranchID: selectedBranchID,
                activeTurnID: activeTurnID,
                selectionMode: selectionMode,
                selectedNodeIDs: selectedNodeIDs,
                onToggleSelection: onToggleSelection,
                onSelectNode: onSelectNode,
                animate: false
            )
        }
        .onChange(of: graph) { _, newGraph in
            renderModel.applySnapshot(
                graph: newGraph,
                selectedBranchID: selectedBranchID,
                activeTurnID: activeTurnID,
                selectionMode: selectionMode,
                selectedNodeIDs: selectedNodeIDs,
                onToggleSelection: onToggleSelection,
                onSelectNode: onSelectNode,
                animate: true
            )
        }
        .onChange(of: selectedBranchID) { _, newValue in
            renderModel.selectedBranchID = newValue
        }
        .onChange(of: activeTurnID) { _, newValue in
            renderModel.activeTurnID = newValue
        }
        .onChange(of: selectionMode) { _, newValue in
            renderModel.selectionMode = newValue
        }
        .onChange(of: selectedNodeIDs) { _, newValue in
            renderModel.selectedNodeIDs = newValue
        }
    }

    @ViewBuilder
    private var mapBackgroundStyle: some View {
#if os(macOS)
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(Color.mapPanelBackground)
#else
        LinearGradient(
            colors: [
                Color.mapBackgroundTop,
                Color.mapBackgroundBottom
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
#endif
    }

    private func zoomIn() {
        zoomScale = clampedZoomScale(zoomScale + 0.15)
    }

    private func zoomOut() {
        zoomScale = clampedZoomScale(zoomScale - 0.15)
    }

    private func resetZoom() {
        zoomScale = 1
    }

    private func clampedZoomScale(_ scale: CGFloat) -> CGFloat {
        min(max(scale, 0.45), 2.2)
    }
}

@MainActor
@Observable
private final class MapRenderModel {
    var graph: ConversationGraph?
    var selectedBranchID: UUID?
    var activeTurnID: UUID?
    var selectionMode = false
    var selectedNodeIDs: Set<UUID> = []

    var onToggleSelection: ((UUID) -> Void)?
    var onSelectNode: ((GraphNode) -> Void)?

    func applySnapshot(
        graph: ConversationGraph,
        selectedBranchID: UUID?,
        activeTurnID: UUID?,
        selectionMode: Bool,
        selectedNodeIDs: Set<UUID>,
        onToggleSelection: @escaping (UUID) -> Void,
        onSelectNode: @escaping (GraphNode) -> Void,
        animate: Bool
    ) {
        self.onToggleSelection = onToggleSelection
        self.onSelectNode = onSelectNode

        let update = {
            self.graph = graph
            self.selectedBranchID = selectedBranchID
            self.activeTurnID = activeTurnID
            self.selectionMode = selectionMode
            self.selectedNodeIDs = selectedNodeIDs
        }

        if animate, self.graph != nil {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                update()
            }
        } else {
            update()
        }
    }
}

private struct MapViewportContent: View {
    let model: MapRenderModel

    var body: some View {
        GeometryReader { geometry in
            if let graph = model.graph {
                let origin = canvasOrigin(in: geometry.size, for: graph)

                ZStack(alignment: .topLeading) {
                    MapCanvasContent(graph: graph, model: model)
                        .offset(x: origin.x, y: origin.y)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
        }
    }

    private func canvasOrigin(in viewportSize: CGSize, for graph: ConversationGraph) -> CGPoint {
        CGPoint(
            x: max((viewportSize.width - graph.contentSize.width) / 2, 0),
            y: max((viewportSize.height - graph.contentSize.height) / 2, 0)
        )
    }
}

private struct MapCanvasContent: View {
    let graph: ConversationGraph
    let model: MapRenderModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            edgeLayer

            ForEach(graph.nodes) { node in
                GraphNodeCard(
                    node: node,
                    isSelectedBranch: node.branchID == model.selectedBranchID,
                    isActiveTurn: node.turnID == model.activeTurnID,
                    selectionMode: model.selectionMode,
                    isSelected: model.selectedNodeIDs.contains(node.turnID),
                    onToggleSelection: {
                        model.onToggleSelection?(node.turnID)
                    },
                    onSelectNode: {
                        model.onSelectNode?(node)
                    }
                )
                .frame(width: ConversationGraph.nodeWidth, height: ConversationGraph.nodeHeight)
                .position(
                    x: node.position.x + ConversationGraph.contentInset,
                    y: node.position.y + ConversationGraph.contentInset
                )
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: node.position)
            }
        }
        .frame(width: graph.contentSize.width, height: graph.contentSize.height)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: graph.nodes)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: graph.canvasSize)
    }

    private var edgeLayer: some View {
        let nodeLookup = Dictionary(
            graph.nodes.map { ($0.turnID, $0) },
            uniquingKeysWith: { _, candidate in candidate }
        )

        return ZStack {
            ForEach(graph.edges) { edge in
                if let parent = nodeLookup[edge.parentTurnID],
                   let child = nodeLookup[edge.childTurnID] {
                    GraphEdgeShape(
                        start: CGPoint(
                            x: parent.position.x + ConversationGraph.contentInset,
                            y: parent.position.y + ConversationGraph.contentInset + ConversationGraph.nodeHeight / 2
                        ),
                        end: CGPoint(
                            x: child.position.x + ConversationGraph.contentInset,
                            y: child.position.y + ConversationGraph.contentInset - ConversationGraph.nodeHeight / 2
                        )
                    )
                    .stroke(
                        edge.isSecondaryMergeParent ? Color.orange.opacity(0.8) : .secondary.opacity(0.35),
                        style: StrokeStyle(
                            lineWidth: edge.isSecondaryMergeParent ? 2.5 : 2,
                            lineCap: .round,
                            lineJoin: .round,
                            dash: edge.isSecondaryMergeParent ? [8, 6] : []
                        )
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .frame(width: graph.contentSize.width, height: graph.contentSize.height)
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: graph.edges)
    }
}

private struct GraphEdgeShape: Shape {
    let start: CGPoint
    let end: CGPoint

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let controlY = (start.y + end.y) / 2
        path.move(to: start)
        path.addCurve(
            to: end,
            control1: CGPoint(x: start.x, y: controlY),
            control2: CGPoint(x: end.x, y: controlY)
        )
        return path
    }
}

#if os(macOS)
private struct ZoomableMapScrollView<Content: View>: NSViewRepresentable {
    @Binding var zoomScale: CGFloat
    let contentSize: CGSize
    let content: () -> Content

    init(zoomScale: Binding<CGFloat>, contentSize: CGSize, @ViewBuilder content: @escaping () -> Content) {
        _zoomScale = zoomScale
        self.contentSize = contentSize
        self.content = content
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(zoomScale: $zoomScale)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = TrackingMagnificationScrollView()
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = true
        scrollView.allowsMagnification = true
        scrollView.minMagnification = 0.45
        scrollView.maxMagnification = 2.2
        scrollView.backgroundColor = .clear
        scrollView.drawsBackground = false
        scrollView.onMagnificationChanged = { magnification in
            context.coordinator.zoomScale = magnification
        }

        let containerView = NSView(frame: NSRect(origin: .zero, size: contentSize))
        let hostingView = NSHostingView(rootView: content())
        hostingView.frame = containerView.bounds
        hostingView.autoresizingMask = [.width, .height]
        containerView.addSubview(hostingView)

        scrollView.documentView = containerView
        context.coordinator.hostingView = hostingView
        context.coordinator.containerView = containerView
        context.coordinator.scrollView = scrollView
        scrollView.magnification = zoomScale

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        if let containerView = context.coordinator.containerView {
            let clipSize = nsView.contentView.bounds.size
            let effectiveSize = CGSize(
                width: max(contentSize.width, clipSize.width),
                height: max(contentSize.height, clipSize.height)
            )

            if containerView.frame.size != effectiveSize {
                containerView.frame.size = effectiveSize
            }

            context.coordinator.hostingView?.frame = containerView.bounds
        }

        context.coordinator.hostingView?.rootView = content()

        if abs(nsView.magnification - zoomScale) > 0.001 {
            let visibleCenter = CGPoint(
                x: nsView.contentView.bounds.midX,
                y: nsView.contentView.bounds.midY
            )
            nsView.setMagnification(zoomScale, centeredAt: visibleCenter)
        }
    }

    final class Coordinator: NSObject {
        @Binding var zoomScale: CGFloat
        weak var hostingView: NSHostingView<Content>?
        weak var containerView: NSView?
        weak var scrollView: NSScrollView?

        init(zoomScale: Binding<CGFloat>) {
            _zoomScale = zoomScale
        }
    }
}

private final class TrackingMagnificationScrollView: NSScrollView {
    var onMagnificationChanged: ((CGFloat) -> Void)?

    override func magnify(with event: NSEvent) {
        super.magnify(with: event)
        onMagnificationChanged?(magnification)
    }
}
#else
private struct ZoomableMapScrollView<Content: View>: UIViewRepresentable {
    @Binding var zoomScale: CGFloat
    let contentSize: CGSize
    let content: () -> Content

    init(zoomScale: Binding<CGFloat>, contentSize: CGSize, @ViewBuilder content: @escaping () -> Content) {
        _zoomScale = zoomScale
        self.contentSize = contentSize
        self.content = content
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(zoomScale: $zoomScale)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.maximumZoomScale = 2.2
        scrollView.minimumZoomScale = 0.45
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = true
        scrollView.showsVerticalScrollIndicator = true

        let hostingController = UIHostingController(rootView: content())
        hostingController.view.backgroundColor = .clear
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(hostingController.view)

        let widthConstraint = hostingController.view.widthAnchor.constraint(equalToConstant: contentSize.width)
        let heightConstraint = hostingController.view.heightAnchor.constraint(equalToConstant: contentSize.height)

        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            widthConstraint,
            heightConstraint,
            hostingController.view.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor)
        ])

        context.coordinator.hostingController = hostingController
        context.coordinator.widthConstraint = widthConstraint
        context.coordinator.heightConstraint = heightConstraint
        context.coordinator.scrollView = scrollView
        scrollView.zoomScale = zoomScale

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        context.coordinator.widthConstraint?.constant = contentSize.width
        context.coordinator.heightConstraint?.constant = contentSize.height

        if abs(uiView.zoomScale - zoomScale) > 0.001 {
            uiView.setZoomScale(zoomScale, animated: false)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        @Binding var zoomScale: CGFloat
        var hostingController: UIHostingController<Content>?
        var widthConstraint: NSLayoutConstraint?
        var heightConstraint: NSLayoutConstraint?
        weak var scrollView: UIScrollView?

        init(zoomScale: Binding<CGFloat>) {
            _zoomScale = zoomScale
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            hostingController?.view
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            let updatedZoomScale = scrollView.zoomScale
            guard abs(zoomScale - updatedZoomScale) > 0.001 else {
                return
            }

            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                guard abs(self.zoomScale - updatedZoomScale) > 0.001 else {
                    return
                }
                self.zoomScale = updatedZoomScale
            }
        }
    }
}
#endif

private struct GraphNodeCard: View {
    let node: GraphNode
    let isSelectedBranch: Bool
    let isActiveTurn: Bool
    let selectionMode: Bool
    let isSelected: Bool
    let onToggleSelection: () -> Void
    let onSelectNode: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(roleColor)
                    .frame(width: 8, height: 8)
                Text(node.role.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if node.isMergeNode {
                    Image(systemName: "arrow.triangle.merge")
                        .font(.caption)
                }
                if node.isPrimaryBranch {
                    Image(systemName: "star.fill")
                        .font(.caption)
                }
                if node.isBranchHead {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.caption)
                }
                if selectionMode {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.caption)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                }
            }
            CompactMarkdownPreviewText(
                sourceText: resolvedPreviewText,
                lineLimit: 2
            )
            .font(.caption)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: 34, alignment: .topLeading)
            .clipped()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSelectedBranch ? 2 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture(perform: action)
    }

    private var resolvedPreviewText: String {
        let preview = node.preview.trimmingCharacters(in: .whitespacesAndNewlines)

        if node.role == .assistant,
           node.status == .interrupted,
           (
                preview.isEmpty ||
                AppLocalization.isThinkingPlaceholderText(preview) ||
                AppLocalization.isThinkingStoppedText(preview)
           ) {
            return AppLocalization.thinkingStoppedLabel
        }

        if node.role == .assistant,
           node.status == .failed,
           (
                preview.isEmpty ||
                AppLocalization.isThinkingPlaceholderText(preview)
           ) {
            return AppLocalization.generationFailedLabel
        }

        if node.role == .assistant,
           (node.status == .pending || node.status == .generating),
           (
                preview.isEmpty ||
                AppLocalization.isThinkingPlaceholderText(preview)
           ) {
            return AppLocalization.string("Thinking...", default: "Thinking...")
        }

        return preview.isEmpty ? AppLocalization.string("Empty turn", default: "Empty turn") : preview
    }

    private var cardBackground: some ShapeStyle {
        if isActiveTurn {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.mint.opacity(0.38), Color.blue.opacity(0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        if node.isMergeNode {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.orange.opacity(0.34), Color.red.opacity(0.2)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        if isSelectedBranch {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.2), Color.accentColor.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        return AnyShapeStyle(Color.mapCardBackground)
    }

    private var borderColor: Color {
        if isActiveTurn {
            return .mint
        }
        if node.isMergeNode {
            return .orange.opacity(0.8)
        }
        if isSelected {
            return .accentColor
        }
        return isSelectedBranch ? .accentColor : .secondary.opacity(0.18)
    }

    private func action() {
        if selectionMode {
            onToggleSelection()
        } else {
            onSelectNode()
        }
    }

    private var roleColor: Color {
        switch node.role {
        case .user:
            .blue
        case .assistant:
            .green
        case .system:
            .gray
        case .tool:
            .orange
        }
    }
}

private extension Color {
    static var mapBackgroundTop: Color {
#if os(macOS)
        Color(nsColor: .windowBackgroundColor)
#else
        Color(uiColor: .systemBackground)
#endif
    }

    static var mapBackgroundBottom: Color {
#if os(macOS)
        Color(nsColor: .underPageBackgroundColor)
#else
        Color(uiColor: .secondarySystemBackground)
#endif
    }

    static var mapCardBackground: Color {
#if os(macOS)
        Color(nsColor: .controlBackgroundColor)
#else
        Color(uiColor: .secondarySystemBackground)
#endif
    }

    static var mapPanelBackground: Color {
#if os(macOS)
        Color(nsColor: .controlBackgroundColor)
#else
        Color(uiColor: .systemBackground)
#endif
    }
}
