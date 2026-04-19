import Foundation
import Combine
#if canImport(Darwin)
import Darwin
#endif
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class SystemMemoryPressureMonitor: ObservableObject {
    enum PressureLevel: String {
        case normal
        case warning
        case critical
    }

    static let shared = SystemMemoryPressureMonitor()

    @Published private(set) var pressureLevel: PressureLevel = .normal
    @Published private(set) var memoryUsagePercent: Double = 0

    private var cancellables: Set<AnyCancellable> = []
    private var timer: Timer?
    private var memoryWarningRaisedAt: Date?

    private init() {
#if canImport(UIKit)
        NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)
            .sink { [weak self] _ in
                guard let self else {
                    return
                }
                self.memoryWarningRaisedAt = .now
                self.refresh()
            }
            .store(in: &cancellables)
#endif

        NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .sink { [weak self] _ in
                self?.refresh()
            }
            .store(in: &cancellables)

        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func refresh() {
        let usagePercent = ProcessMemoryProbe.currentMemoryUsagePercent() ?? 0
        memoryUsagePercent = usagePercent

        let thermalState = ProcessInfo.processInfo.thermalState
        let hasRecentMemoryWarning = memoryWarningRaisedAt.map { Date().timeIntervalSince($0) < 45 } ?? false

        if hasRecentMemoryWarning || thermalState == .critical || usagePercent >= 55 {
            pressureLevel = .critical
        } else if thermalState == .serious || usagePercent >= 42 {
            pressureLevel = .warning
        } else {
            pressureLevel = .normal
        }
    }
}

enum ProcessMemoryProbe {
    static func currentMemoryUsagePercent() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result: kern_return_t = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), reboundPointer, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return nil
        }

        let totalMemory = Double(ProcessInfo.processInfo.physicalMemory)
        guard totalMemory > 0 else {
            return nil
        }

        let footprint = Double(info.phys_footprint)
        return min(max((footprint / totalMemory) * 100, 0), 100)
    }
}
