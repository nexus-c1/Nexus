import Foundation
#if canImport(CoreLocation)
import CoreLocation
#endif
#if canImport(FoundationModels) && canImport(CoreLocation)
import FoundationModels

struct CurrentLocationTool: Tool {
    let name = AgentToolName.currentLocation.rawValue
    let description = "Get the user's current geographic location."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(withJSONObject: [:], options: [.sortedKeys])
        )

        do {
            let response = try await requestCurrentLocationResponse()

            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: response.outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: response.summary
                )
            }

            return response.renderedText
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .currentLocation,
                fallbackReason: "Please verify that location services are enabled and try again.",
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
}

@MainActor
private func requestCurrentLocationResponse() async throws -> CurrentLocationToolResponse {
#if os(macOS)
    throw CurrentLocationToolError.unavailableOnPlatform
#else
    let snapshot = try await CurrentLocationSnapshotProvider().requestSnapshot()
    return try CurrentLocationToolResponse(
        renderedText: snapshot.renderedText,
        outputJSON: snapshot.outputJSON(),
        summary: snapshot.summary
    )
#endif
}

@MainActor
private final class CurrentLocationSnapshotProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var authorizationContinuation: CheckedContinuation<Void, Error>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func requestSnapshot() async throws -> CurrentLocationSnapshot {
        try await ensureAuthorization()
        try await ensureLocationServicesEnabled()

        let location = try await withCheckedThrowingContinuation { continuation in
            locationContinuation = continuation
            manager.requestLocation()
        }

        return CurrentLocationSnapshot(
            location: location,
            accuracyAuthorization: manager.accuracyAuthorization
        )
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let continuation = authorizationContinuation else {
            return
        }

        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            authorizationContinuation = nil
            continuation.resume()
        case .denied:
            authorizationContinuation = nil
            continuation.resume(throwing: CurrentLocationToolError.permissionDenied)
        case .restricted:
            authorizationContinuation = nil
            continuation.resume(throwing: CurrentLocationToolError.permissionRestricted)
        case .notDetermined:
            break
        @unknown default:
            authorizationContinuation = nil
            continuation.resume(throwing: CurrentLocationToolError.unknownAuthorizationState)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let continuation = locationContinuation else {
            return
        }
        guard let location = locations.last else {
            locationContinuation = nil
            continuation.resume(throwing: CurrentLocationToolError.noLocationAvailable)
            return
        }

        locationContinuation = nil
        continuation.resume(returning: location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let continuation = locationContinuation else {
            return
        }

        locationContinuation = nil
        continuation.resume(throwing: error)
    }

    private func ensureAuthorization() async throws {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            return
        case .notDetermined:
            try await withCheckedThrowingContinuation { continuation in
                authorizationContinuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        case .denied:
            throw CurrentLocationToolError.permissionDenied
        case .restricted:
            throw CurrentLocationToolError.permissionRestricted
        @unknown default:
            throw CurrentLocationToolError.unknownAuthorizationState
        }
    }

    private func ensureLocationServicesEnabled() async throws {
        let servicesEnabled = await Self.locationServicesEnabled()
        guard servicesEnabled else {
            throw CurrentLocationToolError.locationServicesDisabled
        }
    }

    nonisolated private static func locationServicesEnabled() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: CLLocationManager.locationServicesEnabled())
            }
        }
    }
}

private struct CurrentLocationSnapshot {
    let location: CLLocation
    let accuracyAuthorization: CLAccuracyAuthorization

    var summary: String {
        String(
            format: "lat %.5f, lon %.5f",
            locale: Locale(identifier: "en_US_POSIX"),
            location.coordinate.latitude,
            location.coordinate.longitude
        )
    }

    var renderedText: String {
        var lines = [
            "Current location:",
            "- latitude: \(Self.coordinateFormatter.string(from: NSNumber(value: location.coordinate.latitude)) ?? "\(location.coordinate.latitude)")",
            "- longitude: \(Self.coordinateFormatter.string(from: NSNumber(value: location.coordinate.longitude)) ?? "\(location.coordinate.longitude)")",
            "- horizontal_accuracy_meters: \(Self.measurementFormatter.string(from: NSNumber(value: location.horizontalAccuracy)) ?? "\(location.horizontalAccuracy)")",
            "- timestamp: \(Self.timestampFormatter.string(from: location.timestamp))",
            "- accuracy_authorization: \(accuracyAuthorizationLabel)"
        ]

        if location.verticalAccuracy >= 0 {
            lines.append("- vertical_accuracy_meters: \(Self.measurementFormatter.string(from: NSNumber(value: location.verticalAccuracy)) ?? "\(location.verticalAccuracy)")")
        }
        if location.altitude != 0 || location.verticalAccuracy >= 0 {
            lines.append("- altitude_meters: \(Self.measurementFormatter.string(from: NSNumber(value: location.altitude)) ?? "\(location.altitude)")")
        }
        if location.course >= 0 {
            lines.append("- course_degrees: \(Self.measurementFormatter.string(from: NSNumber(value: location.course)) ?? "\(location.course)")")
        }
        if location.speed >= 0 {
            lines.append("- speed_meters_per_second: \(Self.measurementFormatter.string(from: NSNumber(value: location.speed)) ?? "\(location.speed)")")
        }

        return lines.joined(separator: "\n")
    }

    func outputJSON() throws -> Data {
        var payload: [String: Any] = [
            "latitude": location.coordinate.latitude,
            "longitude": location.coordinate.longitude,
            "horizontalAccuracyMeters": location.horizontalAccuracy,
            "timestamp": Self.isoFormatter.string(from: location.timestamp),
            "accuracyAuthorization": accuracyAuthorizationLabel
        ]

        if location.verticalAccuracy >= 0 {
            payload["verticalAccuracyMeters"] = location.verticalAccuracy
        }
        if location.altitude != 0 || location.verticalAccuracy >= 0 {
            payload["altitudeMeters"] = location.altitude
        }
        if location.course >= 0 {
            payload["courseDegrees"] = location.course
        }
        if location.speed >= 0 {
            payload["speedMetersPerSecond"] = location.speed
        }

        return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }

    private var accuracyAuthorizationLabel: String {
        switch accuracyAuthorization {
        case .fullAccuracy:
            "full"
        case .reducedAccuracy:
            "reduced"
        @unknown default:
            "unknown"
        }
    }

    private static let coordinateFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 6
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    private static let measurementFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 1
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private struct CurrentLocationToolResponse: Sendable {
    let renderedText: String
    let outputJSON: Data
    let summary: String
}

private enum CurrentLocationToolError: LocalizedError {
    case unavailableOnPlatform
    case locationServicesDisabled
    case permissionDenied
    case permissionRestricted
    case noLocationAvailable
    case unknownAuthorizationState

    var errorDescription: String? {
        switch self {
        case .unavailableOnPlatform:
            return "Current location is unavailable on macOS."
        case .locationServicesDisabled:
            return "Location Services are turned off on this device."
        case .permissionDenied:
            return "Location permission was denied for Nexus."
        case .permissionRestricted:
            return "Location access is restricted on this device."
        case .noLocationAvailable:
            return "The system did not return a location."
        case .unknownAuthorizationState:
            return "The location authorization state is unknown."
        }
    }
}
#endif
