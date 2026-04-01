import AVFoundation
import Foundation
import Speech

class SpeechRecognitionManager: ObservableObject {
    @Published var isListening = false
    @Published var liveTranscription = ""
    @Published var errorMessage: String?

    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var audioEngine: AVAudioEngine?

    init() {
        speechRecognizer = SFSpeechRecognizer(locale: Locale.current)
    }

    // MARK: - Permissions

    var isAuthorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    func requestPermission(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async { completion(status == .authorized) }
        }
    }

    // MARK: - Toggle

    func toggleListening() {
        if isListening {
            stopListening()
        } else if isAuthorized {
            startListening()
        } else {
            requestPermission { [weak self] granted in
                if granted { self?.startListening() }
            }
        }
    }

    // MARK: - Start

    func startListening() {
        guard let speechRecognizer, speechRecognizer.isAvailable, !isListening else { return }

        // Immediate UI feedback
        isListening = true
        liveTranscription = ""
        errorMessage = nil

        // Heavy audio engine work off the main thread
        DispatchQueue.global(qos: .userInitiated).async { [weak self, speechRecognizer] in
            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)

            guard format.sampleRate > 0, format.channelCount > 0 else {
                DispatchQueue.main.async {
                    self?.errorMessage = "No microphone available"
                    self?.isListening = false
                }
                return
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if speechRecognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }

            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }

            engine.prepare()
            do {
                try engine.start()
            } catch {
                inputNode.removeTap(onBus: 0)
                DispatchQueue.main.async {
                    self?.errorMessage = "Audio engine failed: \(error.localizedDescription)"
                    self?.isListening = false
                }
                return
            }

            // Engine running — finish setup on main thread
            DispatchQueue.main.async {
                guard let self, self.isListening else {
                    engine.stop()
                    engine.inputNode.removeTap(onBus: 0)
                    return
                }

                self.audioEngine = engine
                self.recognitionRequest = request

                self.recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
                    DispatchQueue.main.async {
                        guard let self, self.isListening else { return }
                        if let result {
                            self.liveTranscription = result.bestTranscription.formattedString
                        }
                        if error != nil || result?.isFinal == true {
                            self.stopListening()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Stop

    func stopListening() {
        guard isListening else { return }
        isListening = false

        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            audioEngine = nil
        }
    }
}
