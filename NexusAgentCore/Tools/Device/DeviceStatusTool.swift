import Foundation
#if canImport(AppKit)
import AppKit
#endif
#if canImport(AVFAudio)
import AVFAudio
#endif
#if canImport(IOKit.ps)
import IOKit.ps
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FoundationModels)
import FoundationModels

struct DeviceStatusTool: Tool {
    let name = AgentToolName.deviceStatus.rawValue
    let description = "Get current device status like battery, thermal state, low power mode, and audio volume when available."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        let inputJSON = try JSONSerialization.data(withJSONObject: [:], options: [.sortedKeys])
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)
        do {
            let output = await collectDeviceStatusReport()
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: "Returned current device status."
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .deviceStatus,
                fallbackReason: "Please try again in a moment.",
                error: error
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: failure.code,
                    errorText: failure.message,
                    resultSummary: nil
                )
            }
            return failure.message
        }
    }

    @MainActor
    private func collectDeviceStatusReport() -> String {
        var lines: [String] = []
        let processInfo = ProcessInfo.processInfo
        let fileManager = FileManager.default

        if bridge.toolConfiguration.deviceStatusIncludeGeneralSection {
            lines.append("Platform: \(platformName)")
            lines.append("OS Version: \(processInfo.operatingSystemVersionString)")
            lines.append("Device Name: \(deviceName)")
            lines.append("System Uptime: \(uptimeDescription(processInfo.systemUptime))")
            lines.append("Processor Count: \(processInfo.processorCount)")
            lines.append("Active Processors: \(processInfo.activeProcessorCount)")
            lines.append("Physical Memory GB: \(String(format: "%.2f", Double(processInfo.physicalMemory) / 1_073_741_824))")
            lines.append("Host Name: \(processInfo.hostName)")
        }

        if bridge.toolConfiguration.deviceStatusIncludePowerSection {
            lines.append("Low Power Mode: \(processInfo.isLowPowerModeEnabled ? "On" : "Off")")
            lines.append("Thermal State: \(thermalStateDescription(processInfo.thermalState))")
        }

        if bridge.toolConfiguration.deviceStatusIncludeLocaleSection {
            lines.append("Preferred Languages: \(Locale.preferredLanguages.prefix(3).joined(separator: ", "))")
            lines.append("Locale: \(Locale.current.identifier)")
            lines.append("Time Zone: \(TimeZone.current.identifier)")
        }

        if bridge.toolConfiguration.deviceStatusIncludeStorageSection {
            lines.append("Disk Space: \(diskSpaceDescription(fileManager: fileManager))")
        }

#if canImport(UIKit)
        let device = UIDevice.current
        let previousMonitoring = device.isBatteryMonitoringEnabled
        device.isBatteryMonitoringEnabled = true
        defer {
            device.isBatteryMonitoringEnabled = previousMonitoring
        }

        let batteryPercent: String
        if device.batteryLevel >= 0 {
            batteryPercent = "\(Int((device.batteryLevel * 100).rounded()))%"
        } else {
            batteryPercent = "Unavailable"
        }
        if bridge.toolConfiguration.deviceStatusIncludePowerSection {
            lines.append("Battery Level: \(batteryPercent)")
            lines.append("Battery State: \(batteryStateDescription(device.batteryState))")
        }
        if bridge.toolConfiguration.deviceStatusIncludeDisplaySection {
            lines.append("Device Orientation: \(orientationDescription(device.orientation))")
            lines.append("User Interface Idiom: \(interfaceIdiomDescription(device.userInterfaceIdiom))")
            if let screen = currentScreen {
                lines.append("Screen Brightness: \(Int((screen.brightness * 100).rounded()))%")
                lines.append("Screen Captured: \(screen.isCaptured ? "Yes" : "No")")
            } else {
                lines.append("Screen Brightness: Unavailable")
                lines.append("Screen Captured: Unavailable")
            }
        }
#elseif os(macOS)
        let batterySnapshot = macBatterySnapshot()
        if bridge.toolConfiguration.deviceStatusIncludePowerSection {
            lines.append("Battery Level: \(batterySnapshot.level)")
            lines.append("Battery State: \(batterySnapshot.state)")
            if let timeRemaining = batterySnapshot.timeRemaining {
                lines.append("Battery Time Remaining: \(timeRemaining)")
            }
        }
        if bridge.toolConfiguration.deviceStatusIncludeDisplaySection {
            lines.append("Display Count: \(NSScreen.screens.count)")
        }
#else
        if bridge.toolConfiguration.deviceStatusIncludePowerSection {
            lines.append("Battery Level: Unavailable on this platform")
            lines.append("Battery State: Unavailable on this platform")
        }
#endif

        if bridge.toolConfiguration.deviceStatusIncludeAudioSection {
#if canImport(AVFAudio) && canImport(UIKit)
            let audioSession = AVAudioSession.sharedInstance()
            lines.append("Output Volume: \(Int((audioSession.outputVolume * 100).rounded()))%")
#else
            lines.append("Output Volume: Unavailable on this platform")
#endif
        }

        if lines.isEmpty {
            return "All device status sections are disabled."
        }

        if bridge.toolConfiguration.deviceStatusIncludeGeneralSection == false,
           bridge.toolConfiguration.deviceStatusIncludePowerSection == false,
           bridge.toolConfiguration.deviceStatusIncludeDisplaySection == false,
           bridge.toolConfiguration.deviceStatusIncludeAudioSection == false,
           bridge.toolConfiguration.deviceStatusIncludeStorageSection == false,
           bridge.toolConfiguration.deviceStatusIncludeLocaleSection == false {
            return "All device status sections are disabled."
        }

        return lines.joined(separator: "\n")
    }

#if os(macOS)
    @MainActor
    private func macBatterySnapshot() -> (level: String, state: String, timeRemaining: String?) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return ("Unavailable", "Unavailable", nil)
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }

            let isPresent = description[kIOPSIsPresentKey] as? Bool ?? false
            guard isPresent else {
                continue
            }

            let currentCapacity = description[kIOPSCurrentCapacityKey] as? Int
            let maxCapacity = description[kIOPSMaxCapacityKey] as? Int
            let percent: String
            if let currentCapacity, let maxCapacity, maxCapacity > 0 {
                percent = "\(Int((Double(currentCapacity) / Double(maxCapacity) * 100).rounded()))%"
            } else {
                percent = "Unavailable"
            }

            let isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            let powerSourceState = description[kIOPSPowerSourceStateKey] as? String
            let state: String
            if isCharging {
                state = "Charging"
            } else if powerSourceState == kIOPSACPowerValue {
                state = "Powered"
            } else if powerSourceState == kIOPSBatteryPowerValue {
                state = "On Battery"
            } else {
                state = "Unknown"
            }

            let timeRemaining: String?
            if let minutes = description[kIOPSTimeToEmptyKey] as? Int, minutes > 0 {
                timeRemaining = minutesDescription(minutes)
            } else if let minutes = description[kIOPSTimeToFullChargeKey] as? Int, minutes > 0 {
                timeRemaining = "Until Full: \(minutesDescription(minutes))"
            } else {
                timeRemaining = nil
            }

            return (percent, state, timeRemaining)
        }

        return ("Unavailable", "Unavailable", nil)
    }
#endif

    @MainActor
    private var platformName: String {
#if os(iOS)
        "iPhone/iPad"
#elseif os(macOS)
        "Mac"
#else
        "Apple Platform"
#endif
    }

    @MainActor
    private var deviceName: String {
#if canImport(UIKit)
        UIDevice.current.name
#elseif os(macOS)
        Host.current().localizedName ?? "Mac"
#else
        "Apple Device"
#endif
    }

#if canImport(UIKit)
    @MainActor
    private var currentScreen: UIScreen? {
        let windowScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        let prioritizedScene = windowScenes.first { $0.activationState == .foregroundActive }
            ?? windowScenes.first { $0.activationState == .foregroundInactive }
            ?? windowScenes.first

        return prioritizedScene?.screen
    }

    @MainActor
    private func batteryStateDescription(_ state: UIDevice.BatteryState) -> String {
        switch state {
        case .unknown:
            "Unknown"
        case .unplugged:
            "Unplugged"
        case .charging:
            "Charging"
        case .full:
            "Full"
        @unknown default:
            "Unknown"
        }
    }

    @MainActor
    private func orientationDescription(_ orientation: UIDeviceOrientation) -> String {
        switch orientation {
        case .portrait:
            "Portrait"
        case .portraitUpsideDown:
            "Portrait Upside Down"
        case .landscapeLeft:
            "Landscape Left"
        case .landscapeRight:
            "Landscape Right"
        case .faceUp:
            "Face Up"
        case .faceDown:
            "Face Down"
        case .unknown:
            "Unknown"
        @unknown default:
            "Unknown"
        }
    }

    @MainActor
    private func interfaceIdiomDescription(_ idiom: UIUserInterfaceIdiom) -> String {
        switch idiom {
        case .phone:
            "Phone"
        case .pad:
            "Pad"
        case .mac:
            "Mac"
        case .tv:
            "TV"
        case .carPlay:
            "CarPlay"
        case .vision:
            "Vision"
        case .unspecified:
            "Unspecified"
        @unknown default:
            "Unknown"
        }
    }
#endif

    private func thermalStateDescription(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal:
            "Nominal"
        case .fair:
            "Fair"
        case .serious:
            "Serious"
        case .critical:
            "Critical"
        @unknown default:
            "Unknown"
        }
    }

    private func uptimeDescription(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: seconds) ?? "\(Int(seconds))s"
    }

    private func minutesDescription(_ minutes: Int) -> String {
        uptimeDescription(TimeInterval(minutes * 60))
    }

    private func diskSpaceDescription(fileManager: FileManager) -> String {
        guard let values = try? URL(filePath: NSHomeDirectory()).resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        ) else {
            return "Unavailable"
        }

        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let available = values.volumeAvailableCapacityForImportantUsage.map { formatter.string(fromByteCount: Int64($0)) } ?? "Unavailable"
        let total = values.volumeTotalCapacity.map { formatter.string(fromByteCount: Int64($0)) } ?? "Unavailable"
        return "\(available) free / \(total) total"
    }
}
#endif
