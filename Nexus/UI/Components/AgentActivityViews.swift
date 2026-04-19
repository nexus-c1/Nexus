import SwiftUI
import Combine
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct AgentToolMetric: Identifiable, Equatable {
    let id: String
    let title: String
    let value: String
    let symbolName: String
}

struct AgentToolCallDisplayItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let statusLabel: String
    let detail: String
    let isRunning: Bool
    let symbolName: String
    let metrics: [AgentToolMetric]
    let linkedFiles: [AgentLinkedFile]
}

struct AgentLinkedFile: Identifiable, Equatable {
    let id: String
    let title: String
    let path: String
}

struct AgentActivityPanel: View {
    let title: String
    let isExpanded: Bool
    let isRunning: Bool
    let modelLabel: String?
    let localRuntimeResidencySnapshot: OnDeviceModelResidencySnapshot?
    let showsOnDeviceModelsMemoryChart: Bool
    let thinkingText: String?
    let toolCalls: [AgentToolCallDisplayItem]
    let maxExpandedHeight: CGFloat
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    if isRunning {
                        InlineActivityIndicator()
                    } else {
                        AgentSymbolBadge(symbolName: "sparkles", tint: .secondary, isActive: false)
                    }

                    Text(title)
                        .font(.subheadline.weight(.semibold))

                    Spacer(minLength: 8)

                    if toolCalls.isEmpty == false {
                        Text(String(toolCalls.count))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.secondary.opacity(0.1), in: Capsule())
                    }

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        if let modelLabel, modelLabel.isEmpty == false {
                            AgentActivitySection(title: AppLocalization.string("Agent", default: "Agent")) {
                                AgentBadgeRow(
                                    title: modelLabel,
                                    subtitle: isRunning
                                        ? AppLocalization.string("Generating", default: "Generating")
                                        : AppLocalization.string("Most recent run", default: "Most recent run"),
                                    symbolName: "sparkles"
                                )
                            }
                        }

                        if toolCalls.isEmpty == false {
                            AgentActivitySection(title: AppLocalization.string("Tools", default: "Tools")) {
                                LazyVStack(alignment: .leading, spacing: 8) {
                                    ForEach(toolCalls) { toolCall in
                                        AgentToolCallCard(item: toolCall)
                                    }
                                }
                            }
                        }

                        AgentActivitySection(title: AppLocalization.string("Thinking", default: "Thinking")) {
                            if let localRuntimeResidencySnapshot, localRuntimeResidencySnapshot.isLoading {
                                OnDeviceModelResidencyStatusCard(snapshot: localRuntimeResidencySnapshot)
                            }
                            if showsOnDeviceModelsMemoryChart {
                                OnDeviceModelsMemoryUsageCard(isActive: isRunning)
                            }
                            if let thinkingText, thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                                ThinkingScrollCard(thinkingText: thinkingText)
                            } else if isRunning {
                                Text(AppLocalization.string("Working through the response.", default: "Working through the response."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(AppLocalization.string("No model thoughts captured for this run.", default: "No model thoughts captured for this run."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.trailing, 4)
                }
                .frame(maxHeight: maxExpandedHeight)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(AgentPanelSurfaceBackground())
    }
}

private struct OnDeviceModelResidencyStatusCard: View {
    let snapshot: OnDeviceModelResidencySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppLocalization.string("Loading Local Model", default: "Loading Local Model"))
                        .font(.caption.weight(.semibold))
                    if let modelDisplayName = snapshot.modelDisplayName, modelDisplayName.isEmpty == false {
                        Text(modelDisplayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if let estimatedRemaining = snapshot.estimatedRemaining {
                    Text(etaLabel(for: estimatedRemaining))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            ProgressView(value: snapshot.progress ?? 0)
                .tint(.orange)

            if let detail = snapshot.detail, detail.isEmpty == false {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .modifier(AgentCardSurfaceModifier())
    }

    private func etaLabel(for remaining: TimeInterval) -> String {
        let rounded = max(Int(remaining.rounded(.up)), 0)
        return AppLocalization.format("ETA %lds", default: "ETA %lds", rounded)
    }
}

private struct OnDeviceModelsMemoryPoint: Identifiable, Equatable {
    let timestamp: Date
    let percent: Double

    var id: Date { timestamp }
}

private final class OnDeviceModelsMemoryMonitor: ObservableObject {
    @Published private(set) var points: [OnDeviceModelsMemoryPoint] = []

    private let sampleInterval: TimeInterval = 0.5
    private var timer: Timer?

    func setActive(_ isActive: Bool) {
        if isActive {
            startIfNeeded()
        } else {
            stop()
        }
    }

    private func startIfNeeded() {
        guard timer == nil else {
            return
        }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: sampleInterval, repeats: true) { [weak self] _ in
            self?.sample()
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        guard let percent = ProcessMemoryProbe.currentMemoryUsagePercent() else {
            return
        }
        let now = Date()
        points.append(OnDeviceModelsMemoryPoint(timestamp: now, percent: percent))
        let cutoff = now.addingTimeInterval(-60)
        points.removeAll { $0.timestamp < cutoff }
    }

    deinit {
        timer?.invalidate()
    }
}

private struct OnDeviceModelsMemoryUsageCard: View {
    let isActive: Bool

    @StateObject private var monitor = OnDeviceModelsMemoryMonitor()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AppLocalization.string("Memory", default: "Memory"))
                        .font(.caption.weight(.semibold))
                    Text(AppLocalization.string("1 minute window", default: "1 minute window"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(currentValueLabel)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            OnDeviceModelsMemorySparkline(points: monitor.points)
                .frame(height: 70)

            HStack {
                Text(AppLocalization.string("60s ago", default: "60s ago"))
                Spacer()
                Text(AppLocalization.string("Now", default: "Now"))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .modifier(AgentCardSurfaceModifier())
        .onAppear {
            monitor.setActive(isActive)
        }
        .onDisappear {
            monitor.setActive(false)
        }
        .onChange(of: isActive) { _, newValue in
            monitor.setActive(newValue)
        }
    }

    private var currentValueLabel: String {
        guard let latest = monitor.points.last?.percent else {
            return AppLocalization.string("Sampling…", default: "Sampling…")
        }
        return String(format: "%.2f%%", latest)
    }
}

private struct OnDeviceModelsMemorySparkline: View {
    let points: [OnDeviceModelsMemoryPoint]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.quinary.opacity(0.45))

                grid(in: size)
                    .stroke(Color.secondary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                if points.count >= 2 {
                    areaPath(in: size)
                        .fill(
                            LinearGradient(
                                colors: [.orange.opacity(0.28), .orange.opacity(0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    linePath(in: size)
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                } else {
                    Text(AppLocalization.string("Collecting memory samples…", default: "Collecting memory samples…"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard let firstTimestamp = points.first?.timestamp.timeIntervalSinceReferenceDate,
              let lastTimestamp = points.last?.timestamp.timeIntervalSinceReferenceDate,
              lastTimestamp > firstTimestamp else {
            return []
        }

        let minPercent = points.map(\.percent).min() ?? 0
        let maxPercent = points.map(\.percent).max() ?? 0
        let lowerBound = floor(minPercent * 2) / 2
        let upperBound = max(ceil(maxPercent * 2) / 2, lowerBound + 0.2)
        let span = upperBound - lowerBound

        return points.map { point in
            let xProgress = (point.timestamp.timeIntervalSinceReferenceDate - firstTimestamp) / (lastTimestamp - firstTimestamp)
            let yProgress = span > 0 ? (point.percent - lowerBound) / span : 0
            return CGPoint(
                x: size.width * xProgress,
                y: size.height - (size.height * yProgress)
            )
        }
    }

    private func linePath(in size: CGSize) -> Path {
        let points = normalizedPoints(in: size)
        return Path { path in
            guard let first = points.first else {
                return
            }
            path.move(to: first)
            for point in points.dropFirst() {
                path.addLine(to: point)
            }
        }
    }

    private func areaPath(in size: CGSize) -> Path {
        let points = normalizedPoints(in: size)
        return Path { path in
            guard let first = points.first, let last = points.last else {
                return
            }
            path.move(to: CGPoint(x: first.x, y: size.height))
            path.addLine(to: first)
            for point in points.dropFirst() {
                path.addLine(to: point)
            }
            path.addLine(to: CGPoint(x: last.x, y: size.height))
            path.closeSubpath()
        }
    }

    private func grid(in size: CGSize) -> Path {
        Path { path in
            let horizontalSteps = 3
            for index in 1..<horizontalSteps {
                let y = size.height * CGFloat(index) / CGFloat(horizontalSteps)
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
            let verticalSteps = 4
            for index in 1..<verticalSteps {
                let x = size.width * CGFloat(index) / CGFloat(verticalSteps)
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
            }
        }
    }
}

private struct AgentPanelSurfaceBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(.thinMaterial)
    }
}

private struct AgentActivitySection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            content
        }
    }
}

private struct AgentBadgeRow: View {
    let title: String
    let subtitle: String
    let symbolName: String

    var body: some View {
        HStack(spacing: 10) {
            AgentSymbolBadge(symbolName: symbolName, tint: .orange, isActive: true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .modifier(AgentCardSurfaceModifier())
    }
}

private struct AgentToolCallCard: View {
    let item: AgentToolCallDisplayItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AgentSymbolBadge(
                    symbolName: item.symbolName,
                    tint: item.isRunning ? .orange : .accentColor,
                    isActive: item.isRunning
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Text(item.statusLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(statusTint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(statusTint.opacity(0.12), in: Capsule())
            }

            if item.metrics.isEmpty == false {
                LazyVGrid(columns: metricColumns, alignment: .leading, spacing: 6) {
                    ForEach(item.metrics) { metric in
                        AgentMetricChip(metric: metric)
                    }
                }
            }

            if item.linkedFiles.isEmpty == false {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(item.linkedFiles) { file in
                        Button {
                            openLinkedFile(file.path)
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "doc")
                                    .font(.caption.weight(.semibold))
                                Text(file.title)
                                    .font(.caption)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .modifier(AgentInsetCardModifier())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .modifier(AgentCardSurfaceModifier())
    }

    private var metricColumns: [GridItem] {
        [
            GridItem(.adaptive(minimum: 180, maximum: 320), spacing: 8, alignment: .top)
        ]
    }

    private var statusTint: Color {
        item.isRunning ? .orange : .secondary
    }

    private func openLinkedFile(_ path: String) {
        let url = URL(fileURLWithPath: path)
#if os(macOS)
        NSWorkspace.shared.open(url)
#elseif os(iOS)
        UIApplication.shared.open(url)
#endif
    }
}

private struct AgentMetricChip: View {
    let metric: AgentToolMetric

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: metric.symbolName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 12)

            VStack(alignment: .leading, spacing: 2) {
                Text(metric.title)
                    .font(.caption2.weight(.semibold))
                Text(metric.value)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .modifier(AgentInsetCardModifier())
    }
}

private struct ThinkingScrollCard: View {
    let thinkingText: String

    private var resolvedText: String {
        if AppLocalization.isThinkingStoppedText(thinkingText) {
            return AppLocalization.thinkingStoppedLabel
        }
        return thinkingText
    }

    var body: some View {
        RenderedMarkdownText(
            sourceText: resolvedText,
            alignment: .leading
        )
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .modifier(AgentCardSurfaceModifier())
    }
}

private struct AgentSymbolBadge: View {
    let symbolName: String
    let tint: Color
    let isActive: Bool

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 28, height: 28)
            .background(tint.opacity(isActive ? 0.16 : 0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(tint.opacity(isActive ? 0.2 : 0.12), lineWidth: 1)
            )
            .shadow(color: tint.opacity(isActive ? 0.18 : 0.08), radius: isActive ? 6 : 2, y: 2)
    }
}

private struct AgentCardSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct AgentInsetCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.quinary.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
