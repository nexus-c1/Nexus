import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension ConversationDetailView {
    @ViewBuilder
    var graphSheet: some View {
        ZStack {
            VStack(spacing: 0) {
                graphSheetHeader
                Divider()
                graphView
            }
            .allowsHitTesting(!isResolvingNodeSelection)

            if isResolvingNodeSelection {
                Color.black.opacity(0.18)
                    .ignoresSafeArea()

                MergeWaitingOverlayCard(
                    title: AppLocalization.string("Merging Branches", default: "Merging Branches"),
                    message: AppLocalization.string(
                        "Please wait while Nexus combines the selected branches and rebuilds the map.",
                        default: "Please wait while Nexus combines the selected branches and rebuilds the map."
                    )
                )
                .padding(24)
                .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
        .frame(
            minWidth: isCompactMapLayout ? nil : 720,
            idealWidth: isCompactMapLayout ? nil : 980,
            maxWidth: .infinity,
            minHeight: isCompactMapLayout ? nil : 520,
            idealHeight: isCompactMapLayout ? nil : 720,
            maxHeight: .infinity
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.88), value: isResolvingNodeSelection)
    }

    var graphSheetHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalization.string("Conversation Map", default: "Conversation Map"))
                    .font(.title3.weight(.semibold))
                Text(AppLocalization.string("Inspect branches, select continuation points, and merge from the graph.", default: "Inspect branches, select continuation points, and merge from the graph."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 12)

            Button(action: closeGraph) {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .glassEffect()
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help(AppLocalization.string("Close Map", default: "Close Map"))
            .modifier(CircularGlassButtonModifier(tint: .secondary))
            .disabled(isResolvingNodeSelection)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.regularMaterial)
    }

    @ViewBuilder
    var graphView: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let graph {
                mapControls
                if isSelectingGraphNodes {
                    Text(selectionSummaryText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if isGraphLoading {
                    HStack(spacing: 8) {
                        InlineActivityIndicator()
                        Text(AppLocalization.string("Updating map…", default: "Updating map…"))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                ConversationMapView(
                    graph: graph,
                    selectedBranchID: selectedBranchID,
                    activeTurnID: selectedContinuationTurnID,
                    selectionMode: isSelectingGraphNodes,
                    selectedNodeIDs: selectedGraphNodeIDs,
                    onToggleSelection: toggleGraphNodeSelection,
                    onSelectNode: selectContinuationNode
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .allowsHitTesting(!isResolvingNodeSelection)
            } else if isGraphLoading {
                VStack(alignment: .leading, spacing: 12) {
                    InlineActivityIndicator(size: 18)
                    Text(AppLocalization.string("Loading map…", default: "Loading map…"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ContentUnavailableView(
                    AppLocalization.string("No Map Available", default: "No Map Available"),
                    systemImage: "point.3.connected.trianglepath.dotted",
                    description: Text(AppLocalization.string("Create turns to populate the conversation map.", default: "Create turns to populate the conversation map."))
                )
            }
        }
        .padding()
        .frame(
            minWidth: isCompactMapLayout ? nil : 720,
            maxWidth: .infinity,
            minHeight: isCompactMapLayout ? nil : 520,
            maxHeight: .infinity,
            alignment: .topLeading
        )
        .task {
            loadGraph()
        }
    }

    @ViewBuilder
    var mapControls: some View {
        if isCompactMapLayout {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        GraphLegendChip(color: .blue, label: AppLocalization.string("User", default: "User"))
                        GraphLegendChip(color: .green, label: AppLocalization.string("Assistant", default: "Assistant"))
                        GraphLegendChip(color: .orange, label: AppLocalization.string("Merge", default: "Merge"))
                    }
                }

                HStack(spacing: 10) {
                    Button(
                        isSelectingGraphNodes
                            ? AppLocalization.string("Cancel Select", default: "Cancel Select")
                            : AppLocalization.string("Select", default: "Select"),
                        action: toggleGraphSelectionMode
                    )
                        .buttonStyle(.bordered)
                        .disabled(isResolvingNodeSelection)

                    if canDeleteSelectedBranch {
                        Button(AppLocalization.string("Delete Branch", default: "Delete Branch")) {
                            isShowingDeleteBranchConfirmation = true
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .disabled(isResolvingNodeSelection)
                    }

                    if canDeleteSelectedGraphNode {
                        Button(AppLocalization.string("Delete Selected", default: "Delete Selected"), action: requestDeleteSelectedNode)
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .disabled(isResolvingNodeSelection)
                    }

                    Button(AppLocalization.string("Merge Selected", default: "Merge Selected"), action: mergeSelectedGraphNodes)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canMergeSelectedNodes || isResolvingNodeSelection)
                }
            }
        } else {
            HStack(spacing: 12) {
                GraphLegendChip(color: .blue, label: AppLocalization.string("User", default: "User"))
                GraphLegendChip(color: .green, label: AppLocalization.string("Assistant", default: "Assistant"))
                GraphLegendChip(color: .orange, label: AppLocalization.string("Merge", default: "Merge"))
                Spacer()
                Button(
                    isSelectingGraphNodes
                        ? AppLocalization.string("Cancel Select", default: "Cancel Select")
                        : AppLocalization.string("Select", default: "Select"),
                    action: toggleGraphSelectionMode
                )
                    .buttonStyle(.bordered)
                    .disabled(isResolvingNodeSelection)
                if canDeleteSelectedBranch {
                    Button(AppLocalization.string("Delete Branch", default: "Delete Branch")) {
                        isShowingDeleteBranchConfirmation = true
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .disabled(isResolvingNodeSelection)
                }
                if canDeleteSelectedGraphNode {
                    Button(AppLocalization.string("Delete Selected", default: "Delete Selected"), action: requestDeleteSelectedNode)
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .disabled(isResolvingNodeSelection)
                }
                Button(AppLocalization.string("Merge Selected", default: "Merge Selected"), action: mergeSelectedGraphNodes)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canMergeSelectedNodes || isResolvingNodeSelection)
            }
        }
    }
}
