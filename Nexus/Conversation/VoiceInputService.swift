import Foundation
import OSLog
#if canImport(Speech)
import Speech
import AVFoundation
#endif

@MainActor
@Observable
final class VoiceInputService {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "VoiceInput")

    private(set) var isRecording = false
    private(set) var transcribedText = ""
    private(set) var authorizationStatus: VoiceInputAuthorizationStatus = .notDetermined

    enum VoiceInputAuthorizationStatus: Sendable {
        case notDetermined
        case authorized
        case denied
        case unavailable
    }

#if canImport(Speech)
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer: SFSpeechRecognizer?

    func requestAuthorization() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                switch status {
                case .authorized:
                    self?.authorizationStatus = .authorized
                case .denied, .restricted:
                    self?.authorizationStatus = .denied
                case .notDetermined:
                    self?.authorizationStatus = .notDetermined
                @unknown default:
                    self?.authorizationStatus = .denied
                }
            }
        }
    }

    func startRecording() {
        guard !isRecording else { return }

        let recognizer = SFSpeechRecognizer(locale: Locale.current)
        guard let recognizer, recognizer.isAvailable else {
            Self.logger.warning("Speech recognizer not available for current locale")
            authorizationStatus = .unavailable
            return
        }
        speechRecognizer = recognizer

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true

        do {
            #if !os(macOS)
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            #endif
        } catch {
            Self.logger.error("Failed to configure audio session: \(error.localizedDescription, privacy: .public)")
            return
        }

        let inputNode = engine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            Self.logger.error("Audio engine failed to start: \(error.localizedDescription, privacy: .public)")
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                if let result {
                    self?.transcribedText = result.bestTranscription.formattedString
                }
                if error != nil || (result?.isFinal ?? false) {
                    self?.cleanupRecordingResources()
                }
            }
        }

        audioEngine = engine
        recognitionRequest = request
        isRecording = true
        transcribedText = ""
        Self.logger.info("Voice recording started")
    }

    func stopRecording() {
        guard isRecording else { return }
        recognitionRequest?.endAudio()
        cleanupRecordingResources()
        Self.logger.info("Voice recording stopped, text=\(self.transcribedText.count, privacy: .public) chars")
    }

    private func cleanupRecordingResources() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
    }
#else
    func requestAuthorization() {
        authorizationStatus = .unavailable
    }

    func startRecording() {
        authorizationStatus = .unavailable
    }

    func stopRecording() {}
#endif
}
