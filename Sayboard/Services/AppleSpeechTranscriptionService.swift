import AVFoundation
import Foundation
import Speech

/// Arabic dictation through iOS's own on-device recogniser. No model to download, no extra memory
/// beyond what the system already keeps, and it works offline once the device has the Arabic assets.
@MainActor
final class AppleSpeechTranscriptionService: ObservableObject {

  @Published private(set) var loadState = ModelLoadState.unloaded

  private var recognizer: SFSpeechRecognizer?
  private var isAuthorized = false

  static let localeIdentifier = "ar-SA"

  func loadModel(variant _: ModelVariant) async {
    guard SFSpeechRecognizer.supportedLocales().contains(Locale(identifier: Self.localeIdentifier)) else {
      self.loadState = .error("Arabic is not available on this device's on-device speech engine")
      DictationTrace.add("apple: locale ar-SA not in supportedLocales")
      return
    }
    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: Self.localeIdentifier))
    guard let recognizer else {
      self.loadState = .error("The on-device Arabic recogniser could not start")
      DictationTrace.add("apple: SFSpeechRecognizer init failed")
      return
    }
    if !recognizer.supportsOnDeviceRecognition {
      self.loadState = .error("Arabic on-device recognition is not available on this phone yet")
      DictationTrace.add("apple: supportsOnDeviceRecognition is false")
      return
    }
    self.recognizer = recognizer
    self.loadState = .loaded
    DictationTrace.add("apple: ready, on-device Arabic available")
  }

  func transcribe(audioSamples: [Float]) async -> TranscriptionResult {
    guard let recognizer = self.recognizer else {
      return .failed("The Arabic recogniser is not ready")
    }
    guard !audioSamples.isEmpty else { return .noSpeech }

    await self.requestAuthorizationIfNeeded()
    guard self.isAuthorized else {
      return .failed("Speech recognition permission was not granted")
    }

    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    request.taskHint = .dictation
    if #available(iOS 16.0, *) {
      request.addsPunctuation = true
    }

    guard let buffer = Self.makeBuffer(from: audioSamples) else {
      return .failed("Could not prepare the audio for recognition")
    }
    request.append(buffer)
    request.endAudio()

    let text = await Self.recognize(request: request, recognizer: recognizer)
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return .noSpeech
    }
    return .text(TranscriptionOutput(text: text, firstWordStart: nil, lastWordEnd: nil))
  }

  func unload() {
    self.recognizer = nil
    self.loadState = .unloaded
  }

  private func requestAuthorizationIfNeeded() async {
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized:
      self.isAuthorized = true
    case .notDetermined:
      self.isAuthorized = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { status in
          continuation.resume(returning: status == .authorized)
        }
      }
    default:
      self.isAuthorized = false
    }
  }

  private static func makeBuffer(from samples: [Float]) -> AVAudioPCMBuffer? {
    guard
      let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false,
      ),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
      let channel = buffer.floatChannelData
    else { return nil }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    samples.withUnsafeBufferPointer { pointer in
      channel[0].update(from: pointer.baseAddress!, count: samples.count)
    }
    return buffer
  }

  private static func recognize(
    request: SFSpeechAudioBufferRecognitionRequest,
    recognizer: SFSpeechRecognizer,
  ) async -> String? {
    await withCheckedContinuation { continuation in
      var resumed = false
      let lock = NSLock()
      let finish: (String?) -> Void = { result in
        lock.lock()
        let first = !resumed
        resumed = true
        lock.unlock()
        if first { continuation.resume(returning: result) }
      }
      let task = recognizer.recognitionTask(with: request) { result, error in
        if let result, result.isFinal {
          finish(result.bestTranscription.formattedString)
        } else if error != nil {
          finish(nil)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
        task.cancel()
        finish(nil)
      }
    }
  }
}
