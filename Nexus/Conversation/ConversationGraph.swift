import Foundation
import SwiftData

struct GraphNode: Identifiable, Sendable, Equatable {
    let id: UUID
    let turnID: UUID
    let branchID: UUID
    let role: TurnRole
    let status: TurnStatus
    let preview: String
    let depth: Int
    let lane: Int
    let isPrimaryBranch: Bool
    let isMergeNode: Bool
    let isBranchHead: Bool

    var position: CGPoint {
        CGPoint(
            x: CGFloat(lane) * 220 + 120,
            y: CGFloat(depth) * 132 + 80
        )
    }
}

struct GraphEdge: Identifiable, Sendable, Equatable {
    let id: String
    let parentTurnID: UUID
    let childTurnID: UUID
    let isSecondaryMergeParent: Bool
}

struct ConversationGraph: Sendable, Equatable {
    static let contentInset: CGFloat = 24
    static let laneSpacing: CGFloat = 220
    static let nodeWidth: CGFloat = 152
    static let nodeHeight: CGFloat = 68
    static let topInset: CGFloat = 80
    static let leftInset: CGFloat = 120
    static let rowSpacing: CGFloat = 132

    let nodes: [GraphNode]
    let edges: [GraphEdge]
    let lanes: [UUID: Int]

    var canvasSize: CGSize {
        let maxLane = lanes.values.max() ?? 0
        let maxDepth = nodes.map(\.depth).max() ?? 0
        return CGSize(
            width: CGFloat(maxLane + 1) * Self.laneSpacing + Self.leftInset,
            height: CGFloat(maxDepth + 1) * Self.rowSpacing + Self.topInset + 40
        )
    }

    var contentSize: CGSize {
        CGSize(
            width: canvasSize.width + Self.contentInset * 2,
            height: canvasSize.height + Self.contentInset * 2
        )
    }
}

protocol ConversationGraphService {
    func projectGraph(conversationID: UUID) throws -> ConversationGraph
}

struct DefaultConversationGraphService: ConversationGraphService {
    let modelContext: ModelContext

    func projectGraph(conversationID: UUID) throws -> ConversationGraph {
        let branches = try modelContext.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID })
        )
        let turns = try modelContext.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == conversationID })
        )
        let mergeRecords = try modelContext.fetch(
            FetchDescriptor<MergeRecord>(predicate: #Predicate { $0.conversationID == conversationID })
        )

        let orderedBranches = branches.sorted {
            if $0.isPrimary != $1.isPrimary {
                return $0.isPrimary && !$1.isPrimary
            }
            return $0.createdAt < $1.createdAt
        }
        let turnsByID = Dictionary(
            turns.map { ($0.id, $0) },
            uniquingKeysWith: { current, candidate in
                candidate.updatedAt >= current.updatedAt ? candidate : current
            }
        )
        let branchesByID = Dictionary(
            branches.map { ($0.id, $0) },
            uniquingKeysWith: { current, candidate in
                candidate.updatedAt >= current.updatedAt ? candidate : current
            }
        )
        let hiddenSystemMergeTurnIDs = Set(
            mergeRecords.compactMap { hiddenSystemMergeTurnID(for: $0, turnsByID: turnsByID) }
        )
        let primaryMergeParentsByTurnID: [UUID: UUID] = Dictionary(
            mergeRecords.compactMap { record in
                guard let mergedTurnID = record.mergedTurnID,
                      let sourceHeadTurnAID = record.sourceHeadTurnAID else {
                    return nil
                }
                return (mergedTurnID, sourceHeadTurnAID)
            },
            uniquingKeysWith: { _, candidate in candidate }
        )
        let secondaryMergeParentsByTurnID: [UUID: UUID] = Dictionary(
            mergeRecords.compactMap { record in
                guard let mergedTurnID = record.mergedTurnID,
                      let sourceHeadTurnBID = record.sourceHeadTurnBID else {
                    return nil
                }
                return (mergedTurnID, sourceHeadTurnBID)
            },
            uniquingKeysWith: { _, candidate in candidate }
        )
        let branchHeadIDs = Set(branches.compactMap(\.headTurnID))
        let branchDepthSpans = makeBranchDepthSpans(
            branches: orderedBranches,
            turns: turns.filter { hiddenSystemMergeTurnIDs.contains($0.id) == false },
            turnsByID: turnsByID,
            primaryMergeParentsByTurnID: primaryMergeParentsByTurnID,
            secondaryMergeParentsByTurnID: secondaryMergeParentsByTurnID
        )
        let lanes = assignCompactLanes(orderedBranches: orderedBranches, branchDepthSpans: branchDepthSpans)

        let visibleTurns = turns.filter { hiddenSystemMergeTurnIDs.contains($0.id) == false }

        let nodes: [GraphNode] = visibleTurns.map { turn in
            let branch = branchesByID[turn.branchID]
            return GraphNode(
                id: turn.id,
                turnID: turn.id,
                branchID: turn.branchID,
                role: turn.role,
                status: turn.status,
                preview: turn.contentPreview,
                depth: depth(
                    for: turn.id,
                    turnsByID: turnsByID,
                    hiddenTurnIDs: hiddenSystemMergeTurnIDs,
                    primaryMergeParentsByTurnID: primaryMergeParentsByTurnID,
                    secondaryMergeParentsByTurnID: secondaryMergeParentsByTurnID
                ),
                lane: lanes[turn.branchID] ?? 0,
                isPrimaryBranch: branch?.isPrimary == true,
                isMergeNode: branch?.type == .mergeResult,
                isBranchHead: branchHeadIDs.contains(turn.id)
            )
        }
        .sorted { lhs, rhs in
            if lhs.depth != rhs.depth {
                return lhs.depth < rhs.depth
            }
            return lhs.lane < rhs.lane
        }

        let edges: [GraphEdge] = visibleTurns.compactMap { turn in
            let parentTurnID = primaryMergeParentsByTurnID[turn.id] ?? resolvedVisibleParentTurnID(
                for: turn,
                turnsByID: turnsByID,
                hiddenTurnIDs: hiddenSystemMergeTurnIDs
            )
            guard let parentTurnID else {
                return nil
            }
            return GraphEdge(
                id: "\(parentTurnID.uuidString)-\(turn.id.uuidString)",
                parentTurnID: parentTurnID,
                childTurnID: turn.id,
                isSecondaryMergeParent: false
            )
        }
        + mergeRecords.compactMap { record in
            guard let secondaryParentTurnID = record.sourceHeadTurnBID,
                  let mergedTurnID = record.mergedTurnID,
                  hiddenSystemMergeTurnIDs.contains(mergedTurnID) == false else {
                return nil
            }
            return GraphEdge(
                id: "merge-\(secondaryParentTurnID.uuidString)-\(mergedTurnID.uuidString)",
                parentTurnID: secondaryParentTurnID,
                childTurnID: mergedTurnID,
                isSecondaryMergeParent: true
            )
        }

        return ConversationGraph(nodes: nodes, edges: edges, lanes: lanes)
    }

    private func depth(
        for turnID: UUID,
        turnsByID: [UUID: Turn],
        hiddenTurnIDs: Set<UUID>,
        primaryMergeParentsByTurnID: [UUID: UUID],
        secondaryMergeParentsByTurnID: [UUID: UUID]
    ) -> Int {
        var cache: [UUID: Int] = [:]
        var visiting: Set<UUID> = []

        func resolve(_ currentTurnID: UUID) -> Int {
            if let cached = cache[currentTurnID] {
                return cached
            }
            guard visiting.contains(currentTurnID) == false,
                  let turn = turnsByID[currentTurnID] else {
                return 0
            }

            visiting.insert(currentTurnID)
            let primaryParentTurnID = primaryMergeParentsByTurnID[currentTurnID] ?? resolvedVisibleParentTurnID(
                for: turn,
                turnsByID: turnsByID,
                hiddenTurnIDs: hiddenTurnIDs
            )
            let primaryDepth = primaryParentTurnID.map { resolve($0) + 1 } ?? 0
            let secondaryDepth = secondaryMergeParentsByTurnID[currentTurnID].map { resolve($0) + 1 } ?? 0
            let resolvedDepth = max(primaryDepth, secondaryDepth)
            cache[currentTurnID] = resolvedDepth
            visiting.remove(currentTurnID)
            return resolvedDepth
        }

        return resolve(turnID)
    }

    private func makeBranchDepthSpans(
        branches: [Branch],
        turns: [Turn],
        turnsByID: [UUID: Turn],
        primaryMergeParentsByTurnID: [UUID: UUID],
        secondaryMergeParentsByTurnID: [UUID: UUID]
    ) -> [UUID: ClosedRange<Int>] {
        let groupedTurns = Dictionary(grouping: turns, by: \.branchID)

        return Dictionary(branches.map { branch in
            let depths = (groupedTurns[branch.id] ?? []).map {
                depth(
                    for: $0.id,
                    turnsByID: turnsByID,
                    hiddenTurnIDs: [],
                    primaryMergeParentsByTurnID: primaryMergeParentsByTurnID,
                    secondaryMergeParentsByTurnID: secondaryMergeParentsByTurnID
                )
            }
            let minDepth = depths.min() ?? depthForHead(
                branch.headTurnID,
                turnsByID: turnsByID,
                primaryMergeParentsByTurnID: primaryMergeParentsByTurnID,
                secondaryMergeParentsByTurnID: secondaryMergeParentsByTurnID
            ) ?? 0
            let maxDepth = depths.max() ?? minDepth
            return (branch.id, minDepth...maxDepth)
        }, uniquingKeysWith: { _, candidate in candidate })
    }

    private func hiddenSystemMergeTurnID(
        for record: MergeRecord,
        turnsByID: [UUID: Turn]
    ) -> UUID? {
        guard let mergedTurnID = record.mergedTurnID,
              let mergedTurn = turnsByID[mergedTurnID],
              let parentTurnID = mergedTurn.parentTurnID,
              let parentTurn = turnsByID[parentTurnID],
              parentTurn.branchID == mergedTurn.branchID,
              parentTurn.role == .system else {
            return nil
        }

        return parentTurnID
    }

    private func resolvedVisibleParentTurnID(
        for turn: Turn,
        turnsByID: [UUID: Turn],
        hiddenTurnIDs: Set<UUID>
    ) -> UUID? {
        var parentTurnID = turn.parentTurnID

        while let currentParentTurnID = parentTurnID,
              hiddenTurnIDs.contains(currentParentTurnID),
              let hiddenParent = turnsByID[currentParentTurnID] {
            parentTurnID = hiddenParent.parentTurnID
        }

        return parentTurnID
    }

    private func assignCompactLanes(
        orderedBranches: [Branch],
        branchDepthSpans: [UUID: ClosedRange<Int>]
    ) -> [UUID: Int] {
        var lanes: [UUID: Int] = [:]
        var laneUsage: [Int: [ClosedRange<Int>]] = [:]

        for branch in orderedBranches {
            let span = branchDepthSpans[branch.id] ?? 0...0
            var assignedLane = 0

            while laneUsage[assignedLane, default: []].contains(where: { overlaps($0, span) }) {
                assignedLane += 1
            }

            lanes[branch.id] = assignedLane
            laneUsage[assignedLane, default: []].append(span)
        }

        return lanes
    }

    private func overlaps(_ lhs: ClosedRange<Int>, _ rhs: ClosedRange<Int>) -> Bool {
        !(lhs.upperBound < rhs.lowerBound || rhs.upperBound < lhs.lowerBound)
    }

    private func depthForHead(
        _ headTurnID: UUID?,
        turnsByID: [UUID: Turn],
        primaryMergeParentsByTurnID: [UUID: UUID],
        secondaryMergeParentsByTurnID: [UUID: UUID]
    ) -> Int? {
        guard let headTurnID, let turn = turnsByID[headTurnID] else {
            return nil
        }
        return depth(
            for: turn.id,
            turnsByID: turnsByID,
            hiddenTurnIDs: [],
            primaryMergeParentsByTurnID: primaryMergeParentsByTurnID,
            secondaryMergeParentsByTurnID: secondaryMergeParentsByTurnID
        )
    }
}
