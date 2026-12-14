import Foundation

/// Pure decision logic for the in-keyboard dictation experiment (1.29.0).
///
/// Everything in this file is Foundation-only by design (spec B1/B6/M8):
/// `Shared` must never import WebKit, Speech or AVFoundation, so the
/// toggle-off cost of the experiment stays limited to the appex's
/// framework links and every rule below is unit-testable without a
/// microphone, a web view or a recognizer. The appex layer
/// (`InKeyboardDictationSession`, `WebAudioCapture`) only executes the
/// actions this logic decides.

// MARK: - Phase state machine (B1)

/// One in-keyboard dictation session's phase. The attempt ID is a
/// generation counter: callbacks, audio chunks and JS messages carrying
/// a stale attempt are ignored, which is what makes ✗ during startup
/// and late-after-cancel callbacks harmless.
enum InKeyboardPhase: Equatable, Sendable {
  case idle
  case starting(attempt: Int)
  case listening(attempt: Int)
  case finishing(attempt: Int)

  var attempt: Int? {
    switch self {
    case .idle: nil
    case .starting(let attempt), .listening(let attempt), .finishing(let attempt): attempt
    }
  }

  /// Panel flip points (B1): the ✓/✗ panel shows from the accepted tap,
  /// through starting and listening.
  var isRecording: Bool {
    switch self {
    case .starting, .listening: true
    case .idle, .finishing: false
    }
  }

  /// Finishing shows the spinner and disables the panel buttons, so no
  /// typing and no second dictation can begin until delivery.
  var isProcessing: Bool {
    if case .finishing = self { return true }
    return false
  }

  var isActive: Bool {
    self != .idle
  }
}

/// The explicit phase state machine. Each event returns the action the
/// appex layer must perform; `.none` means the event was ignored
/// (double-tap, stale attempt, cancel during finishing, …).
struct InKeyboardSessionMachine: Equatable, Sendable {

  enum Action: Equatable, Sendable {
    case none
    /// Page is ready: issue `startCapture(attempt)` now.
    case beginCapture(attempt: Int)
    /// Page not ready yet: wait bounded (~2 s, M9) for ready.
    case waitForCaptureReady(attempt: Int)
    /// ✓ / auto-stop / dismissal: drain, stop mic, `endAudio()`.
    case stopCaptureAndFinish(attempt: Int)
    /// Capture already ended on its own (interruption): `endAudio()`.
    case finishWithoutCapture(attempt: Int)
    /// ✗: stop mic immediately, discard everything, insert nothing.
    case discardAndStopCapture(attempt: Int)
    /// Final text (or timeout accumulator) is ready to deliver.
    case deliverFinal(attempt: Int)
    /// Capture never started: latch + outcome message, back to idle.
    case failStart(attempt: Int)
    /// Ready-wait expired: this same tap falls back to the app path.
    case fallbackToAppPath
  }

  private(set) var phase = InKeyboardPhase.idle
  private var nextAttempt = 1

  /// A mic tap. Accepted only from idle — that is the double-tap guard,
  /// and it also bars a second dictation during finishing.
  mutating func tapStart(captureReady: Bool) -> Action {
    guard self.phase == .idle else { return .none }
    let attempt = self.nextAttempt
    self.nextAttempt += 1
    self.phase = .starting(attempt: attempt)
    return captureReady ? .beginCapture(attempt: attempt) : .waitForCaptureReady(attempt: attempt)
  }

  /// The capture page reported ready while a tap was waiting (M9).
  mutating func captureBecameReady() -> Action {
    guard case .starting(let attempt) = self.phase else { return .none }
    return .beginCapture(attempt: attempt)
  }

  /// The bounded ready-wait expired: abandon the attempt (its ID is
  /// dead, so a late ready/start cannot revive it) and let the same
  /// tap fall back to the existing app path.
  mutating func readyWaitTimedOut(attempt: Int) -> Action {
    guard self.phase == .starting(attempt: attempt) else { return .none }
    self.phase = .idle
    return .fallbackToAppPath
  }

  /// First audio is flowing (JS `started` for the live attempt).
  mutating func captureStarted(attempt: Int) -> Action {
    guard self.phase == .starting(attempt: attempt) else { return .none }
    self.phase = .listening(attempt: attempt)
    return .none
  }

  /// ✓, the 5-minute auto-stop, or dismissal-finish. Valid while
  /// starting too: ✓ before the mic opened finishes with whatever
  /// accumulated (usually nothing → no-speech outcome).
  mutating func finishRequested() -> Action {
    switch self.phase {
    case .starting(let attempt), .listening(let attempt):
      self.phase = .finishing(attempt: attempt)
      return .stopCaptureAndFinish(attempt: attempt)
    case .idle, .finishing:
      return .none
    }
  }

  /// Capture ended by itself mid-recording (call, lock, track ended).
  /// Finish with the accumulated text; no drain is possible or needed.
  mutating func captureInterrupted(attempt: Int) -> Action {
    switch self.phase {
    case .starting(let current), .listening(let current):
      guard current == attempt else { return .none }
      self.phase = .finishing(attempt: attempt)
      return .finishWithoutCapture(attempt: attempt)
    case .idle, .finishing:
      return .none
    }
  }

  /// ✗. During starting this invalidates the attempt before the mic
  /// can turn on: `startCapture` is either never issued (page not
  /// ready) or `stopCapture(attempt)` races it and the JS cleanup
  /// stops the tracks the moment `getUserMedia` resolves. During
  /// finishing, cancel is ignored — delivery is already committed.
  mutating func cancelRequested() -> Action {
    switch self.phase {
    case .starting(let attempt), .listening(let attempt):
      self.phase = .idle
      return .discardAndStopCapture(attempt: attempt)
    case .idle, .finishing:
      return .none
    }
  }

  /// Capture failed to start (getUserMedia rejected, startup timeout).
  mutating func captureFailed(attempt: Int) -> Action {
    guard self.phase == .starting(attempt: attempt) else { return .none }
    self.phase = .idle
    return .failStart(attempt: attempt)
  }

  /// The final result (or the 4 s no-final timeout, or the error cap)
  /// delivered the accumulated text. Only valid from finishing.
  mutating func finalDelivered(attempt: Int) -> Action {
    guard self.phase == .finishing(attempt: attempt) else { return .none }
    self.phase = .idle
    return .deliverFinal(attempt: attempt)
  }

  /// Hard reset (teardown). The next tap still gets a fresh attempt.
  mutating func reset() {
    self.phase = .idle
  }
}

// MARK: - Route decision (B2, B5, M1, M6, M7, M9)

enum InKeyboardCaptureState: Equatable, Sendable {
  case notAttached
  case attaching
  case ready
  case failed
}

enum InKeyboardSpeechAuth: Equatable, Sendable {
  case authorized
  case notDetermined
  case denied
}

enum InKeyboardRecognizerState: Equatable, Sendable {
  case available(locale: String)
  case unsupportedOnDevice
  case unavailable
  case missing
}

/// Where a mic tap goes. `.blocked` keeps today's blocker UI exactly
/// (B5); `.appPath` is the existing app-switch ladder on the same tap.
enum InKeyboardRoute: Equatable, Sendable {
  case inKeyboard(waitForReady: Bool)
  case appPath(reason: String)
  case blocked(reason: String)
}

struct InKeyboardRouteInputs: Equatable, Sendable {
  var toggleEnabled: Bool
  var hasFullAccess: Bool
  var hasSharedChannel: Bool
  var appSessionActive: Bool
  var heartbeatAge: TimeInterval
  var speechAuth: InKeyboardSpeechAuth
  var recognizer: InKeyboardRecognizerState
  var captureState: InKeyboardCaptureState
  var captureFailedLatched: Bool
  var crashLatched: Bool
  var secureField: Bool
}

enum InKeyboardRouter {

  /// The existing stale-heartbeat threshold from the app path.
  static let heartbeatFreshThreshold: TimeInterval = 1.5

  static func route(_ inputs: InKeyboardRouteInputs) -> InKeyboardRoute {
    guard inputs.toggleEnabled else { return .appPath(reason: "toggleOff") }
    // Blocker states are unchanged (B5): without the shared channel the
    // toggle is unreadable anyway and the mic shows the existing
    // notice; without Full Access the existing blocker replaces the
    // keyboard, so no tap reaches here in practice.
    guard inputs.hasSharedChannel else { return .blocked(reason: "sharedChannel") }
    guard inputs.hasFullAccess else { return .blocked(reason: "fullAccess") }
    // B2 precedence: a live app background session with a fresh
    // heartbeat owns dictation; the experiment does not compete.
    if inputs.appSessionActive, inputs.heartbeatAge <= Self.heartbeatFreshThreshold {
      return .appPath(reason: "appSession")
    }
    guard !inputs.crashLatched else { return .appPath(reason: "crashLatch") }
    guard !inputs.captureFailedLatched else { return .appPath(reason: "captureFailedLatch") }
    guard !inputs.secureField else { return .appPath(reason: "secureField") }
    // Speech authorization is prompted in the app (M1); the keyboard
    // only reads it and falls back so the app can prompt.
    guard inputs.speechAuth == .authorized else { return .appPath(reason: "speechPermission") }
    switch inputs.recognizer {
    case .available:
      break
    case .unsupportedOnDevice:
      return .appPath(reason: "onDeviceUnsupported")
    case .unavailable:
      return .appPath(reason: "recognizerUnavailable")
    case .missing:
      return .appPath(reason: "recognizerMissing")
    }
    // Mic permission is deliberately NOT a gate (M1): reads can lag,
    // so capture is attempted and only failure-without-permission
    // shows the allow-mic message.
    switch inputs.captureState {
    case .ready:
      return .inKeyboard(waitForReady: false)
    case .attaching, .notAttached:
      // M9: brief starting state waiting for ready, bounded, then the
      // same tap falls back to the app path.
      return .inKeyboard(waitForReady: true)
    case .failed:
      return .appPath(reason: "captureFailed")
    }
  }
}

// MARK: - Transcript accumulator (B3, M4)

/// Joins Apple Speech results into one transcript for the whole
/// recording. On-device dictation ends an utterance after a pause and
/// the next result starts from empty, so `bestTranscription` alone
/// would keep only the last sentence. Adapted from Muesli-HQ/muesli-ios
/// `InKeyboardTranscriptAccumulator` (MIT, notice in
/// `SayboardKeyboard/ios-keyboard-dictation-LICENSE.txt`), with the
/// joiner tuned for Arabic marks (M4).
struct TranscriptAccumulator: Equatable, Sendable {

  /// Corrections of one utterance keep its start time; a new utterance
  /// starts at least this much later.
  static let restartThreshold: TimeInterval = 0.5

  private struct Utterance: Equatable, Sendable {
    var text: String
    var start: TimeInterval?
  }

  private var committed: [Utterance] = []
  private var current = Utterance(text: "", start: nil)

  var text: String {
    Self.join((self.committed + [self.current]).map(\.text))
  }

  var isEmpty: Bool {
    self.text.isEmpty
  }

  /// - Parameters:
  ///   - start: timestamp of the result's first segment, if any.
  ///   - endsUtterance: Speech marked this result as utterance-final
  ///     (final result or utterance metadata) — commit it so the next
  ///     utterance appends instead of replacing.
  mutating func apply(_ result: String, start: TimeInterval?, endsUtterance: Bool) {
    let next = Utterance(
      text: result.trimmingCharacters(in: .whitespacesAndNewlines),
      start: start,
    )
    if
      let first = self.committed.first,
      Self.sameStart(start, first.start),
      Self.extends(next.text, Self.join(self.committed.map(\.text)))
    {
      // Speech did not restart: this result covers the whole recording.
      self.committed = []
    } else if
      self.current.text.isEmpty,
      let last = self.committed.last,
      Self.sameStart(start, last.start),
      Self.extends(next.text, last.text)
    {
      // A repeat/continuation of the utterance just committed (the
      // final result after endAudio, or a correction-in-final):
      // replace it instead of adding it twice. Only an exact word
      // continuation counts — a looser match would delete a real
      // sentence, which is worse than an occasional duplicated
      // correction.
      self.committed.removeLast()
    } else if !self.current.text.isEmpty, !Self.sameStart(start, self.current.start) {
      self.commitCurrent()
    }
    if !next.text.isEmpty || self.current.text.isEmpty {
      self.current = next
    }
    if endsUtterance {
      self.commitCurrent()
    }
  }

  /// Commit the in-progress utterance (recognizer restart, B3).
  mutating func commitCurrent() {
    if !self.current.text.isEmpty {
      self.committed.append(self.current)
    }
    self.current = Utterance(text: "", start: nil)
  }

  /// Arabic-aware joining (M4): one space between utterances, except
  /// no space before closing punctuation (، ؟ . ! ؛ : ٪ … » ) ]), no
  /// space after opening punctuation (« ( [ {), and no space around a
  /// tatweel join or before a combining diacritic.
  static func join(_ parts: [String]) -> String {
    var result = ""
    for part in parts where !part.isEmpty {
      if result.isEmpty {
        result = part
      } else if Self.needsSpace(between: result, and: part) {
        result += " " + part
      } else {
        result += part
      }
    }
    return result
  }

  private static let noSpaceBefore: Set<Character> = [
    "،", "؟", ".", "!", "؛", ":", "٪", "…", "»", ")", "]", "}", "ـ",
  ]
  private static let noSpaceAfter: Set<Character> = ["«", "(", "[", "{", "ـ"]

  private static func needsSpace(between lhs: String, and rhs: String) -> Bool {
    guard let last = lhs.last, let first = rhs.first else { return false }
    if self.noSpaceBefore.contains(first) || self.noSpaceAfter.contains(last) {
      return false
    }
    // A combining mark (Arabic diacritic) belongs to the previous
    // letter, never to a new word after a space.
    if first.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .nonspacingMark }) {
      return false
    }
    return true
  }

  /// Results without timing are treated as revisions of the same
  /// utterance.
  private static func sameStart(_ lhs: TimeInterval?, _ rhs: TimeInterval?) -> Bool {
    guard let lhs, let rhs else { return true }
    return abs(lhs - rhs) <= self.restartThreshold
  }

  /// True when `next` repeats or continues `committed`, comparing
  /// whole words. Splitting at punctuation keeps sentence boundaries;
  /// Arabic-Indic digits count as number characters (M4) and
  /// code-switched English compares lowercased.
  private static func extends(_ next: String, _ committed: String) -> Bool {
    let nextWords = self.words(next)
    let committedWords = self.words(committed)
    guard !nextWords.isEmpty, !committedWords.isEmpty else { return false }
    return nextWords.starts(with: committedWords)
  }

  private static func words(_ text: String) -> [String] {
    text.lowercased()
      .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
      .map(String.init)
  }
}

// MARK: - Recognizer restart policy (B3)

/// Decides what a recognizer error mid-recording means. No-speech is
/// an utterance boundary; other errors restart the task, but a rapid
/// error loop finishes with the accumulated text instead of spinning.
struct RecognitionRestartPolicy: Equatable, Sendable {

  enum Decision: Equatable, Sendable {
    case restartSilently
    case restart
    case finishWithAccumulated
  }

  static let maxRapidErrors = 3

  private(set) var consecutiveErrors = 0

  /// Any successful partial proves the recognizer is alive again.
  mutating func notePartial() {
    self.consecutiveErrors = 0
  }

  mutating func noteError(isNoSpeech: Bool) -> Decision {
    if isNoSpeech {
      return .restartSilently
    }
    self.consecutiveErrors += 1
    return self.consecutiveErrors >= Self.maxRapidErrors ? .finishWithAccumulated : .restart
  }

  mutating func reset() {
    self.consecutiveErrors = 0
  }
}

// MARK: - Arabic locale pick (M1)

enum ArabicSpeechLocale {

  /// Egyptian first, because that is what he speaks, then standard
  /// Arabic. A locale is only used when iOS lists it in
  /// `supportedLocales()` AND its recognizer supports on-device
  /// recognition; anything else would either fail or quietly send
  /// audio to a server, which this engine promises never to do.
  static let preferredIdentifiers = ["ar-EG", "ar-SA"]

  struct Candidate: Equatable, Sendable {
    var identifier: String
    var isSupported: Bool
    var supportsOnDevice: Bool
    var isAvailable: Bool
  }

  /// The in-keyboard gate also requires `isAvailable` (M1); the app
  /// path keeps its historical gate (`requireAvailable: false`) so its
  /// behaviour is unchanged.
  static func pick(from candidates: [Candidate], requireAvailable: Bool) -> String? {
    for identifier in self.preferredIdentifiers {
      guard
        let candidate = candidates.first(where: { $0.identifier == identifier }),
        candidate.isSupported,
        candidate.supportsOnDevice,
        !requireAvailable || candidate.isAvailable
      else { continue }
      return identifier
    }
    return nil
  }
}

// MARK: - Level scaling (B2)

/// The app path scales rms by 14 and clamps; the in-keyboard meter
/// matches it, with a light decay so bars fall smoothly between the
/// ~12 chunks/s instead of snapping to silence.
struct DictationLevelScaler: Equatable, Sendable {

  private(set) var level: Float = 0

  mutating func update(rms: Float) -> Float {
    let scaled = min(max(rms * 14, 0), 1)
    self.level = max(scaled, self.level * 0.72)
    return self.level
  }

  mutating func reset() {
    self.level = 0
  }
}

// MARK: - Downsampler math mirror (M3, M8)

/// Swift mirror of the capture page's box-average downsampler, so the
/// math is unit-tested here and the node harness checks the JS against
/// the same cases. Target rate is `min(16000, contextRate)`: an 8 kHz
/// Bluetooth route stays 8 kHz and is labelled 8 kHz to the recognizer
/// instead of being mislabelled 16 kHz (M3).
struct BoxAverageDownsampler: Equatable, Sendable {

  let contextRate: Double
  let targetRate: Double

  private var position = 0.0
  private var sum = 0.0
  private var count = 0

  init(contextRate: Double) {
    self.contextRate = contextRate
    self.targetRate = min(16_000, contextRate)
  }

  private var step: Double {
    self.contextRate / self.targetRate
  }

  mutating func process(_ input: [Float]) -> [Int16] {
    var output: [Int16] = []
    output.reserveCapacity(Int(Double(input.count) / self.step) + 1)
    for sample in input {
      self.sum += Double(sample)
      self.count += 1
      self.position += 1
      if self.position >= self.step {
        self.position -= self.step
        let averaged = self.sum / Double(self.count)
        output.append(Int16(max(-1, min(1, averaged)) * 32_767))
        self.sum = 0
        self.count = 0
      }
    }
    return output
  }

  static func rms(_ input: [Float]) -> Float {
    guard !input.isEmpty else { return 0 }
    let energy = input.reduce(Float(0)) { $0 + $1 * $1 }
    return (energy / Float(input.count)).squareRoot()
  }
}

// MARK: - Latches (B6, M7)

/// Persisted latch state for the experiment. The attach marker is the
/// crash-loop guard (B6): written before the web view is created,
/// cleared when the page reports ready. Finding it still set in a new
/// keyboard process means attach started, never became ready, and the
/// process died — the experiment auto-disables until the toggle is
/// cycled. The capture-failure latch (M7) clears only on a toggle
/// cycle or a successful capture start.
struct InKeyboardLatchState: Equatable, Sendable {
  var attachMarker = false
  var crashLatched = false
  var captureFailedLatched = false

  var isLatched: Bool {
    self.crashLatched || self.captureFailedLatched
  }
}

enum InKeyboardLatch {

  enum Event: Equatable, Sendable {
    case attachStarted
    case attachReady
    case attachTornDown
    case captureStartFailed
    case captureStartSucceeded
    case toggleCycled
  }

  static func reduce(_ state: InKeyboardLatchState, _ event: Event) -> InKeyboardLatchState {
    var state = state
    switch event {
    case .attachStarted:
      state.attachMarker = true
    case .attachReady, .attachTornDown:
      state.attachMarker = false
    case .captureStartFailed:
      state.captureFailedLatched = true
    case .captureStartSucceeded:
      state.captureFailedLatched = false
    case .toggleCycled:
      state = InKeyboardLatchState()
    }
    return state
  }

  /// Run once per keyboard process before any attach: a leftover
  /// marker means the previous process died mid-attach.
  static func recoveredOnLaunch(_ state: InKeyboardLatchState) -> InKeyboardLatchState {
    guard state.attachMarker else { return state }
    var state = state
    state.attachMarker = false
    state.crashLatched = true
    return state
  }
}

// MARK: - Capture script-message decoding (M8)

/// One decoded message from the capture page. Decoding is pure so
/// malformed base64, unknown types and missing attempt IDs are tested
/// without WebKit.
enum CaptureMessage: Equatable, Sendable {
  case ready
  case started(attempt: String, contextRate: Double, trackRate: Double?, channelCount: Int?)
  case audio(attempt: String, data: Data, rms: Float)
  case drained(attempt: String)
  case failed(attempt: String, reason: String)
  case interrupted(attempt: String, reason: String)
}

enum CaptureMessageDecoder {

  static func decode(
    type: String?,
    attemptID: String?,
    dataBase64: String?,
    rms: Double?,
    reason: String?,
    contextRate: Double?,
    trackRate: Double?,
    channelCount: Int?,
  ) -> CaptureMessage? {
    switch type {
    case "ready":
      return .ready
    case "started":
      guard let attemptID, let contextRate, contextRate > 0 else { return nil }
      return .started(
        attempt: attemptID,
        contextRate: contextRate,
        trackRate: trackRate,
        channelCount: channelCount,
      )
    case "audio":
      guard
        let attemptID,
        let dataBase64,
        let data = Data(base64Encoded: dataBase64),
        !data.isEmpty,
        data.count % MemoryLayout<Int16>.size == 0
      else { return nil }
      return .audio(attempt: attemptID, data: data, rms: Float(rms ?? 0))
    case "drained":
      guard let attemptID else { return nil }
      return .drained(attempt: attemptID)
    case "failed":
      guard let attemptID else { return nil }
      return .failed(attempt: attemptID, reason: reason ?? "unknown")
    case "interrupted":
      guard let attemptID else { return nil }
      return .interrupted(attempt: attemptID, reason: reason ?? "unknown")
    default:
      return nil
    }
  }
}
