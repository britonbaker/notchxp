import AVFoundation
import Foundation
import Speech

class SpeechRecognitionManager: ObservableObject {
    @Published var isListening = false
    @Published var liveTranscription = ""
    @Published var errorMessage: String?
    @Published var audioLevel: CGFloat = 0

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
        audioLevel = 0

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

            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                request.append(buffer)

                guard let self else { return }
                let level = Self.normalizedAudioLevel(from: buffer)
                DispatchQueue.main.async {
                    // Smooth updates so UI-driven reactions feel fluid.
                    self.audioLevel = (self.audioLevel * 0.72) + (level * 0.28)
                }
            }

            engine.prepare()
            do {
                try engine.start()
            } catch {
                inputNode.removeTap(onBus: 0)
                DispatchQueue.main.async {
                    self?.errorMessage = "Audio engine failed: \(error.localizedDescription)"
                    self?.isListening = false
                    self?.audioLevel = 0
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
        audioLevel = 0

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

    private static func normalizedAudioLevel(from buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let channelData = buffer.floatChannelData else { return 0 }
        let channel = channelData[0]
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        var sumSquares: Float = 0
        for i in 0..<frameCount {
            let sample = channel[i]
            sumSquares += sample * sample
        }

        let rms = sqrt(sumSquares / Float(frameCount))
        guard rms > 0 else { return 0 }

        let db = 20 * log10(rms)
        let normalized = (db + 50) / 50
        return max(0, min(CGFloat(normalized), 1))
    }
}
