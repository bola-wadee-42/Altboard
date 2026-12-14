import AVFoundation
import Foundation
import Speech

/// Shared transcription plumbing: how a recogniser reports its load state and its results.
/// These used to live in the WhisperKit service; Apple Speech is the only engine now, but
/// the speech service and keyboard state still speak in these terms.
enum ModelLoadState: Equatable, Sendable {
  case unloaded
  case loading
  case loaded
  case error(String)
}

struct TranscriptionOutput: Sendable {
  let text: String
  let firstWordStart: Float?
  let lastWordEnd: Float?
}

enum TranscriptionResult: Sendable {
  case text(TranscriptionOutput)
  case noSpeech
  case failed(String)
}

/// Arabic dictation through iOS's own on-device recogniser. No model to download, no extra memory
/// beyond what the system already keeps, and it works offline once the device has the Arabic assets.
@MainActor
final class AppleSpeechTranscriptionService: ObservableObject {

  @Published private(set) var loadState = ModelLoadState.unloaded

  private var recognizer: SFSpeechRecognizer?
  private var isAuthorized = false

  /// The locale the recogniser was actually loaded with, once `loadModel` succeeds.
  private(set) var resolvedLocaleIdentifier: String?

  /// Arabic locales in preference order: Egyptian first, because that is what he speaks, then
  /// standard Arabic. A locale is only used when iOS lists it in `supportedLocales()` AND its
  /// recogniser reports on-device support; anything else would either fail or quietly send
  /// audio to a server, which this engine promises never to do.
  static let preferredLocaleIdentifiers = ArabicSpeechLocale.preferredIdentifiers

  func loadModel(variant _: ModelVariant) async {
    let supported = SFSpeechRecognizer.supportedLocales()
    DictationTrace.add(
      "apple: checking locales \(Self.preferredLocaleIdentifiers) against \(supported.count) supported locales"
    )

    var candidates: [ArabicSpeechLocale.Candidate] = []
    var recognizers: [String: SFSpeechRecognizer] = [:]
    for identifier in Self.preferredLocaleIdentifiers {
      let locale = Locale(identifier: identifier)
      let candidate = supported.contains(locale) ? SFSpeechRecognizer(locale: locale) : nil
      if !supported.contains(locale) {
        DictationTrace.add("apple: \(identifier) not in supportedLocales")
      } else if candidate == nil {
        DictationTrace.add("apple: \(identifier) recogniser init failed")
      } else if candidate?.supportsOnDeviceRecognition != true {
        DictationTrace.add("apple: \(identifier) has no on-device recognition support")
      }
      if let candidate {
        recognizers[identifier] = candidate
      }
      candidates.append(
        ArabicSpeechLocale.Candidate(
          identifier: identifier,
          isSupported: supported.contains(locale) && candidate != nil,
          supportsOnDevice: candidate?.supportsOnDeviceRecognition ?? false,
          isAvailable: candidate?.isAvailable ?? false,
        )
      )
    }
    // Shared pick with the in-keyboard path (1.29.0); the app keeps
    // its historical gate without isAvailable, so behaviour is
    // unchanged.
    if
      let picked = ArabicSpeechLocale.pick(from: candidates, requireAvailable: false),
      let recognizer = recognizers[picked]
    {
      self.recognizer = recognizer
      self.resolvedLocaleIdentifier = picked
      self.loadState = .loaded
      DictationTrace.add("apple: ready, on-device Arabic available (\(picked))")
      return
    }

    let message = "Arabic on-device recognition is not available on this phone yet"
    self.recognizer = nil
    self.resolvedLocaleIdentifier = nil
    self.loadState = .error("\(message)")
    SharedSettings().lastDictationError = "apple-speech: \(message) (tried \(Self.preferredLocaleIdentifiers.joined(separator: ", ")))"
    DictationTrace.add("apple: no Arabic locale with on-device support; failing plainly")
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
      // Bounded well under the stop watchdog (25s): a recognition task that never calls back
      // must not hold the whole stop path hostage.
      DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
        task.cancel()
        finish(nil)
      }
    }
  }
}
