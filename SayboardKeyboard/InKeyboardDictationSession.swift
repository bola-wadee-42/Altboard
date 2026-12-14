import AVFoundation
import Foundation
import Speech
import UIKit

/// The in-keyboard dictation session (1.29.0 experiment): WebKit
/// capture (`WebAudioCapture`) feeding forced-on-device Apple Speech
/// in the extension, per INKEYBOARD_DICTATION_SPEC.md.
///
/// Process-wide singleton (M6): a host switch or second view
/// controller re-parents the same session instead of orphaning it;
/// the field binding captured at start (B4) decides where text may
/// land. All decisions live in the pure Shared logic
/// (`InKeyboardSessionMachine`, `InKeyboardRouter`,
/// `TranscriptAccumulator`, `RecognitionRestartPolicy`); this class
/// only executes them. Partials are buffered, never shown or typed.
@MainActor
final class InKeyboardDictationSession {

  static let shared = InKeyboardDictationSession()

  enum FinishReason: Equatable, Sendable {
    case userStop
    case autoStop
    case interruption
    case dismissal
    case errorCap
  }

  struct Delivery: Sendable {
    var text: String
    var reason: FinishReason
    var duration: TimeInterval
    /// Field binding captured at start (B4), carried by the session
    /// so a second view controller adopting the session still
    /// verifies against the original field.
    var fieldDocumentID: UUID?
    var fieldHost: String?
  }

  var onPhaseChange: ((InKeyboardPhase) -> Void)?
  var onLevel: ((Float) -> Void)?
  var onDelivery: ((Delivery) -> Void)?
  /// Capture never started. `micPermissionNeeded` is true only when
  /// the failure happened while mic permission reads not-granted (M1).
  var onStartFailed: ((_ micPermissionNeeded: Bool) -> Void)?
  /// The bounded ready-wait expired; the same tap falls back to the
  /// existing app path (M9).
  var onFallbackToAppPath: (() -> Void)?
  /// A previous keyboard process died mid-attach; the experiment
  /// auto-disabled itself (B6). Fired once, on detection.
  var onCrashLatchDetected: (() -> Void)?

  private(set) var phase = InKeyboardPhase.idle

  private static let readyWaitTimeout: Duration = .seconds(2)
  private static let startupDrainTimeout: Duration = .milliseconds(350)
  private static let finalResultTimeout: Duration = .seconds(4)
  private static let autoStopSeconds: TimeInterval = 300
  private static let maxReloads = 3
  private static let reloadBackoff: [Duration] = [.seconds(1), .seconds(3), .seconds(9)]
  private static let maxPendingChunks = 32

  private let capture = WebAudioCapture()
  private var machine = InKeyboardSessionMachine()
  private var accumulator = TranscriptAccumulator()
  private var restartPolicy = RecognitionRestartPolicy()
  private var levelScaler = DictationLevelScaler()

  private var currentAttemptID: String?
  private var recognizer: SFSpeechRecognizer?
  private var resolvedLocale: String?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var generation = 0
  private var audioFormat: AVAudioFormat?
  private var pendingChunks: [Data] = []
  private var isRestartingRecognizer = false
  private var finishReason: FinishReason?
  private var startedAt: Date?
  private var restartCount = 0

  private var readyWaitTask: Task<Void, Never>?
  private var drainTimeoutTask: Task<Void, Never>?
  private var finalTimeoutTask: Task<Void, Never>?
  private var autoStopTask: Task<Void, Never>?
  private var reloadTask: Task<Void, Never>?
  private var reloadCount = 0
  private var reloadBudgetExhausted = false
  private var pendingReloadAfterSession = false
  private var fieldDocumentID: UUID?
  private var fieldHost: String?

  private var didRecoverLatches = false
  private var didLogToggleState = false
  private weak var lastView: UIView?

  private init() {
    self.capture.onMessage = { [weak self] message in
      self?.handleCaptureMessage(message)
    }
    self.capture.onWebContentTerminated = { [weak self] in
      self?.handleWebContentTerminated()
    }
  }

  var captureState: InKeyboardCaptureState {
    if self.capture.isReady { return .ready }
    if self.reloadBudgetExhausted { return .failed }
    if self.capture.isAttached { return .attaching }
    return .notAttached
  }

  // MARK: - Attach / teardown (B6, M9)

  /// Called on every keyboard appearance. With the toggle off this
  /// creates nothing and tears down any previous attach (once idle);
  /// with it on, it attaches the capture page lazily and idempotently
  /// so the first mic tap is instant.
  func prepare(
    view: UIView,
    toggleEnabled: Bool,
    hasFullAccess: Bool,
    hasSharedChannel: Bool,
  ) {
    self.lastView = view
    if toggleEnabled {
      self.recoverLatchesIfNeeded()
    }
    if !self.didLogToggleState {
      self.didLogToggleState = true
      // One budgeted footprint line per process so the toggle-off
      // delta is measurable from diagnostics (B6/M5 gate 1).
      KeyboardTrace.add("ikd toggle=\(toggleEnabled ? "on" : "off")")
    }
    let settings = SharedSettings()
    let latched = settings.inKeyboardLatchState.isLatched
    guard toggleEnabled, hasFullAccess, hasSharedChannel, !latched else {
      if self.phase == .idle, self.capture.isAttached {
        self.teardownCapture(reason: toggleEnabled ? "latchedOrBlocked" : "toggleOff")
      }
      return
    }
    guard !self.capture.isAttached else {
      self.capture.attach(to: view)
      return
    }
    var latch = settings.inKeyboardLatchState
    latch = InKeyboardLatch.reduce(latch, .attachStarted)
    settings.inKeyboardLatchState = latch
    settings.synchronize()
    KeyboardTrace.add("ikd attach avail=\(ProcessFootprint.availableMB())MB")
    self.capture.attach(to: view)
  }

  /// Memory warning (B6): tear the web view down when idle (recreated
  /// next appearance); never kill a live dictation for it.
  func handleMemoryWarning() {
    guard self.phase == .idle, self.capture.isAttached else { return }
    self.teardownCapture(reason: "memoryWarning")
  }

  private func teardownCapture(reason: String) {
    self.reloadTask?.cancel()
    self.reloadTask = nil
    self.capture.tearDown()
    self.reloadBudgetExhausted = false
    self.reloadCount = 0
    let settings = SharedSettings()
    settings.inKeyboardLatchState = InKeyboardLatch.reduce(
      settings.inKeyboardLatchState,
      .attachTornDown,
    )
    KeyboardTrace.add("ikd teardown \(reason)")
  }

  private func recoverLatchesIfNeeded() {
    guard !self.didRecoverLatches else { return }
    self.didRecoverLatches = true
    let settings = SharedSettings()
    let before = settings.inKeyboardLatchState
    let recovered = InKeyboardLatch.recoveredOnLaunch(before)
    guard recovered != before else { return }
    settings.inKeyboardLatchState = recovered
    settings.synchronize()
    KeyboardTrace.add("ikd crashLatch attach never became ready; experiment auto-disabled")
    self.onCrashLatchDetected?()
  }

  private func handleWebContentTerminated() {
    KeyboardTrace.add("ikd webContentTerminated reloads=\(self.reloadCount)")
    guard self.phase == .idle else {
      // The interruption message already finished the dictation;
      // reload once it delivers, under the same budget.
      self.pendingReloadAfterSession = true
      return
    }
    self.scheduleReload()
  }

  private func scheduleReload() {
    guard self.reloadCount < Self.maxReloads else {
      self.reloadBudgetExhausted = true
      let settings = SharedSettings()
      settings.inKeyboardLatchState = InKeyboardLatch.reduce(
        settings.inKeyboardLatchState,
        .captureStartFailed,
      )
      settings.synchronize()
      KeyboardTrace.add("ikd reloadBudgetExhausted latched")
      return
    }
    let backoff = Self.reloadBackoff[min(self.reloadCount, Self.reloadBackoff.count - 1)]
    self.reloadCount += 1
    self.reloadTask?.cancel()
    self.reloadTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: backoff)
      guard !Task.isCancelled, let self, self.phase == .idle else { return }
      self.capture.reload()
    }
  }

  // MARK: - Route inputs (B2, M1)

  func routeInputs(
    toggleEnabled: Bool,
    hasFullAccess: Bool,
    hasSharedChannel: Bool,
    appSessionActive: Bool,
    heartbeatAge: TimeInterval,
    secureField: Bool,
  ) -> InKeyboardRouteInputs {
    InKeyboardRouteInputs(
      toggleEnabled: toggleEnabled,
      hasFullAccess: hasFullAccess,
      hasSharedChannel: hasSharedChannel,
      appSessionActive: appSessionActive,
      heartbeatAge: heartbeatAge,
      speechAuth: Self.speechAuth,
      recognizer: self.recognizerState(),
      captureState: self.captureState,
      captureFailedLatched: SharedSettings().inKeyboardLatchState.captureFailedLatched,
      crashLatched: SharedSettings().inKeyboardLatchState.crashLatched,
      secureField: secureField,
    )
  }

  private static var speechAuth: InKeyboardSpeechAuth {
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized: .authorized
    case .notDetermined: .notDetermined
    case .denied, .restricted: .denied
    @unknown default: .denied
    }
  }

  /// Resolve (and cache) the Arabic recognizer. The gate includes
  /// nil, `supportsOnDeviceRecognition` and `isAvailable` (M1);
  /// a failed resolution is retried on the next tap because on-device
  /// assets can arrive later.
  private func recognizerState() -> InKeyboardRecognizerState {
    if let recognizer = self.recognizer, let locale = self.resolvedLocale {
      guard recognizer.supportsOnDeviceRecognition else { return .unsupportedOnDevice }
      guard recognizer.isAvailable else { return .unavailable }
      return .available(locale: locale)
    }
    let supported = SFSpeechRecognizer.supportedLocales()
    var candidates: [ArabicSpeechLocale.Candidate] = []
    var recognizers: [String: SFSpeechRecognizer] = [:]
    for identifier in ArabicSpeechLocale.preferredIdentifiers {
      let locale = Locale(identifier: identifier)
      let candidate = supported.contains(locale) ? SFSpeechRecognizer(locale: locale) : nil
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
    guard
      let picked = ArabicSpeechLocale.pick(from: candidates, requireAvailable: true),
      let recognizer = recognizers[picked]
    else {
      // Distinguish "no recognizer at all" from "exists but cannot
      // run on-device / is unavailable" for the trace.
      if recognizers.isEmpty { return .missing }
      if candidates.contains(where: { $0.isSupported && !$0.supportsOnDevice }) {
        return .unsupportedOnDevice
      }
      return .unavailable
    }
    self.recognizer = recognizer
    self.resolvedLocale = picked
    return .available(locale: picked)
  }

  // MARK: - Start / finish / cancel (B1)

  /// Begin a dictation. The caller has already routed here via
  /// `InKeyboardRouter`; returns false if a session is already active
  /// (double-tap guard).
  @discardableResult
  func start(fieldDocumentID: UUID?, fieldHost: String?) -> Bool {
    self.fieldDocumentID = fieldDocumentID
    self.fieldHost = fieldHost
    let action = self.machine.tapStart(captureReady: self.capture.isReady)
    guard action != .none, let attempt = self.machine.phase.attempt else { return false }
    self.syncPhase()
    self.accumulator = TranscriptAccumulator()
    self.restartPolicy.reset()
    self.levelScaler.reset()
    self.pendingChunks = []
    self.audioFormat = nil
    self.finishReason = nil
    self.startedAt = nil
    self.restartCount = 0
    self.currentAttemptID = "ikd-\(attempt)-\(UUID().uuidString)"
    self.generation += 1
    guard self.makeRecognitionTask(generation: self.generation) else {
      // Recognizer vanished between route check and start: fail like
      // a capture start failure, without latching capture.
      _ = self.machine.captureFailed(attempt: attempt)
      self.cleanupSession()
      self.syncPhase()
      self.onStartFailed?(false)
      return true
    }
    let locale = self.resolvedLocale ?? "unknown"
    let onDevice = self.recognizer?.supportsOnDeviceRecognition ?? false
    let available = self.recognizer?.isAvailable ?? false
    KeyboardTrace.add(
      "ikd start locale=\(locale) onDevice=\(onDevice) avail=\(available) "
        + "limitEst=\(ProcessFootprint.residentMB() + ProcessFootprint.availableMB())MB"
    )
    SharedSettings().inKeyboardDiagnostics =
      "locale=\(locale) onDevice=\(onDevice) avail=\(available) speech=\(Self.speechAuth)"
    switch action {
    case .beginCapture:
      self.beginCapture()
    case .waitForCaptureReady:
      // M9: bounded wait, then this same tap falls back to the app.
      if let view = self.lastView, !self.capture.isAttached {
        self.prepare(
          view: view,
          toggleEnabled: true,
          hasFullAccess: true,
          hasSharedChannel: true,
        )
      }
      self.readyWaitTask = Task { @MainActor [weak self] in
        try? await Task.sleep(for: Self.readyWaitTimeout)
        guard !Task.isCancelled, let self else { return }
        guard self.machine.readyWaitTimedOut(attempt: attempt) == .fallbackToAppPath else {
          return
        }
        KeyboardTrace.add("ikd fallback captureNotReady")
        self.cleanupSession()
        self.syncPhase()
        self.onFallbackToAppPath?()
      }
    default:
      break
    }
    return true
  }

  func finish(reason: FinishReason) {
    let action = self.machine.finishRequested()
    guard case .stopCaptureAndFinish(let attempt) = action else { return }
    self.finishReason = self.finishReason ?? reason
    self.syncPhase()
    self.readyWaitTask?.cancel()
    self.autoStopTask?.cancel()
    self.levelScaler.reset()
    self.onLevel?(0)
    guard let attemptID = self.currentAttemptID, self.capture.isCapturing else {
      // ✓ before capture ever started (waiting for ready): nothing
      // to drain; end the recognizer and deliver what accumulated.
      self.endAudioAndWaitForFinal(attempt: attempt)
      return
    }
    self.capture.stop(attemptID: attemptID, drain: true)
    self.drainTimeoutTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: Self.startupDrainTimeout)
      guard !Task.isCancelled, let self else { return }
      self.capture.forceClear(attemptID: attemptID)
      self.endAudioAndWaitForFinal(attempt: attempt)
    }
  }

  func cancel() {
    let action = self.machine.cancelRequested()
    guard case .discardAndStopCapture = action else { return }
    if let attemptID = self.currentAttemptID {
      self.capture.stop(attemptID: attemptID, drain: false)
    }
    self.cleanupSession()
    self.syncPhase()
    KeyboardTrace.add("ikd cancel")
  }

  private func beginCapture() {
    guard let attemptID = self.currentAttemptID, let attempt = self.machine.phase.attempt
    else { return }
    guard self.capture.start(attemptID: attemptID) else {
      // Page died between route check and start: bounded wait for a
      // reload-ready, then this tap falls back to the app path (M9)
      // instead of stranding the starting panel.
      self.readyWaitTask = Task { @MainActor [weak self] in
        try? await Task.sleep(for: Self.readyWaitTimeout)
        guard !Task.isCancelled, let self else { return }
        guard self.machine.readyWaitTimedOut(attempt: attempt) == .fallbackToAppPath else {
          return
        }
        KeyboardTrace.add("ikd fallback captureNotReady")
        self.cleanupSession()
        self.syncPhase()
        self.onFallbackToAppPath?()
      }
      return
    }
  }

  private func endAudioAndWaitForFinal(attempt: Int) {
    guard self.machine.phase == .finishing(attempt: attempt) else { return }
    self.drainTimeoutTask?.cancel()
    self.request?.endAudio()
    self.finalTimeoutTask?.cancel()
    self.finalTimeoutTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: Self.finalResultTimeout)
      guard !Task.isCancelled, let self else { return }
      // No final arrived: deliver the accumulator, never strand the
      // spinner (B3).
      self.deliver(attempt: attempt)
    }
  }

  private func deliver(attempt: Int) {
    guard self.machine.finalDelivered(attempt: attempt) == .deliverFinal(attempt: attempt)
    else { return }
    let text = self.accumulator.text
    let reason = self.finishReason ?? .userStop
    let duration = self.startedAt.map { Date().timeIntervalSince($0) } ?? 0
    if let attemptID = self.currentAttemptID, self.capture.isCapturing {
      self.capture.stop(attemptID: attemptID, drain: false)
    }
    let delivery = Delivery(
      text: text,
      reason: reason,
      duration: duration,
      fieldDocumentID: self.fieldDocumentID,
      fieldHost: self.fieldHost,
    )
    self.cleanupSession()
    self.syncPhase()
    KeyboardTrace.add("ikd stop chars=\(text.count) reason=\(reason)")
    self.onDelivery?(delivery)
    if self.pendingReloadAfterSession {
      self.pendingReloadAfterSession = false
      self.scheduleReload()
    }
  }

  private func cleanupSession() {
    self.readyWaitTask?.cancel()
    self.drainTimeoutTask?.cancel()
    self.finalTimeoutTask?.cancel()
    self.autoStopTask?.cancel()
    self.task?.cancel()
    self.task = nil
    self.request = nil
    self.currentAttemptID = nil
    self.fieldDocumentID = nil
    self.fieldHost = nil
    self.audioFormat = nil
    self.pendingChunks = []
    self.accumulator = TranscriptAccumulator()
    self.levelScaler.reset()
    self.onLevel?(0)
  }

  private func syncPhase() {
    self.phase = self.machine.phase
    self.onPhaseChange?(self.phase)
  }

  // MARK: - Capture messages

  private func handleCaptureMessage(_ message: CaptureMessage) {
    switch message {
    case .ready:
      let settings = SharedSettings()
      settings.inKeyboardLatchState = InKeyboardLatch.reduce(
        settings.inKeyboardLatchState,
        .attachReady,
      )
      settings.synchronize()
      KeyboardTrace.add("ikd ready avail=\(ProcessFootprint.availableMB())MB")
      if case .beginCapture = self.machine.captureBecameReady() {
        self.readyWaitTask?.cancel()
        self.beginCapture()
      }
    case .started(let attemptID, let contextRate, let trackRate, let channelCount):
      guard attemptID == self.currentAttemptID, let attempt = self.machine.phase.attempt
      else { return }
      _ = self.machine.captureStarted(attempt: attempt)
      self.syncPhase()
      let targetRate = min(16_000, contextRate)
      self.audioFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: targetRate,
        channels: 1,
        interleaved: true,
      )
      self.startedAt = Date()
      self.reloadCount = 0
      self.reloadBudgetExhausted = false
      let settings = SharedSettings()
      settings.inKeyboardLatchState = InKeyboardLatch.reduce(
        settings.inKeyboardLatchState,
        .captureStartSucceeded,
      )
      settings.synchronize()
      KeyboardTrace.add(
        "ikd started ctx=\(Int(contextRate)) target=\(Int(targetRate)) "
          + "track=\(trackRate.map { String(Int($0)) } ?? "nil") ch=\(channelCount ?? -1)"
      )
      settings.inKeyboardDiagnostics =
        "locale=\(self.resolvedLocale ?? "unknown") ctx=\(Int(contextRate)) "
        + "target=\(Int(targetRate)) track=\(trackRate.map { String(Int($0)) } ?? "nil") "
        + "ch=\(channelCount ?? -1)"
      // 5-minute auto-finish for the experiment (B3); the app path's
      // own session policy is unchanged.
      self.autoStopTask = Task { @MainActor [weak self] in
        try? await Task.sleep(for: .seconds(Self.autoStopSeconds))
        guard !Task.isCancelled else { return }
        self?.finish(reason: .autoStop)
      }
      let buffered = self.pendingChunks
      self.pendingChunks = []
      for chunk in buffered {
        self.appendChunk(chunk)
      }
    case .audio(let attemptID, let data, let rms):
      guard attemptID == self.currentAttemptID, self.machine.phase.isActive else { return }
      self.onLevel?(self.levelScaler.update(rms: rms))
      self.appendChunk(data)
    case .drained(let attemptID):
      guard attemptID == self.currentAttemptID, let attempt = self.machine.phase.attempt
      else { return }
      self.endAudioAndWaitForFinal(attempt: attempt)
    case .failed(let attemptID, let reason):
      guard attemptID == self.currentAttemptID, let attempt = self.machine.phase.attempt
      else { return }
      guard self.machine.captureFailed(attempt: attempt) == .failStart(attempt: attempt) else {
        // Failed after listening began is an interruption, not a
        // start failure.
        self.handleInterruption(attempt: attempt, reason: reason)
        return
      }
      let settings = SharedSettings()
      settings.inKeyboardLatchState = InKeyboardLatch.reduce(
        settings.inKeyboardLatchState,
        .captureStartFailed,
      )
      settings.synchronize()
      settings.inKeyboardDiagnostics = "captureFailed reason=\(String(reason.prefix(64)))"
      KeyboardTrace.add("ikd fail \(String(reason.prefix(48)))")
      self.cleanupSession()
      self.syncPhase()
      // Only failure-without-permission shows the allow-mic message;
      // permission reads can lag, so this is checked at failure time,
      // never as a route gate (M1).
      self.onStartFailed?(AVAudioApplication.shared.recordPermission != .granted)
    case .interrupted(let attemptID, let reason):
      guard attemptID == self.currentAttemptID, let attempt = self.machine.phase.attempt
      else { return }
      self.handleInterruption(attempt: attempt, reason: reason)
    }
  }

  private func handleInterruption(attempt: Int, reason: String) {
    let action = self.machine.captureInterrupted(attempt: attempt)
    guard case .finishWithoutCapture = action else { return }
    self.finishReason = self.finishReason ?? .interruption
    self.syncPhase()
    self.readyWaitTask?.cancel()
    self.autoStopTask?.cancel()
    self.levelScaler.reset()
    self.onLevel?(0)
    KeyboardTrace.add("ikd interrupted \(String(reason.prefix(48)))")
    self.endAudioAndWaitForFinal(attempt: attempt)
  }

  private func appendChunk(_ data: Data) {
    guard let format = self.audioFormat, !self.isRestartingRecognizer else {
      // Format not known yet (started not processed) or a recognizer
      // restart is in flight: buffer in order, bounded (B3).
      self.pendingChunks.append(data)
      if self.pendingChunks.count > Self.maxPendingChunks {
        self.pendingChunks.removeFirst(self.pendingChunks.count - Self.maxPendingChunks)
      }
      return
    }
    guard let request = self.request else { return }
    let frames = AVAudioFrameCount(data.count / MemoryLayout<Int16>.size)
    guard
      frames > 0,
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
      let channel = buffer.int16ChannelData?[0]
    else { return }
    buffer.frameLength = frames
    data.withUnsafeBytes { raw in
      guard let base = raw.bindMemory(to: Int16.self).baseAddress else { return }
      channel.update(from: base, count: Int(frames))
    }
    request.append(buffer)
  }

  // MARK: - Recognizer lifecycle + restart protocol (B3)

  private func makeRecognitionTask(generation: Int) -> Bool {
    guard let recognizer = self.recognizer else { return false }
    let request = SFSpeechAudioBufferRecognitionRequest()
    // Forced on-device, never a silent server fallback.
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.taskHint = .dictation
    request.addsPunctuation = true
    self.request = request
    self.task = recognizer.recognitionTask(
      with: request,
      resultHandler: Self.makeResultHandler { [weak self] update in
        self?.handleRecognition(update, generation: generation)
      },
    )
    return true
  }

  /// A final/error ended the current task mid-recording: commit what
  /// accumulated, start a fresh request+task, drain buffered chunks
  /// into it. Generation guards drop the old task's late callbacks.
  private func restartRecognizer() {
    guard self.machine.phase.isRecording else { return }
    self.restartCount += 1
    if self.restartCount == 1 {
      KeyboardTrace.add("ikd restart")
    }
    self.isRestartingRecognizer = true
    self.task?.cancel()
    self.generation += 1
    let made = self.makeRecognitionTask(generation: self.generation)
    self.isRestartingRecognizer = false
    guard made else {
      self.finish(reason: .errorCap)
      return
    }
    let buffered = self.pendingChunks
    self.pendingChunks = []
    for chunk in buffered {
      self.appendChunk(chunk)
    }
  }

  private func handleRecognition(_ update: RecognitionUpdate, generation: Int) {
    guard generation == self.generation, self.machine.phase.isActive else { return }
    guard let attempt = self.machine.phase.attempt else { return }
    let finishing = self.machine.phase.isProcessing

    if let text = update.text {
      if finishing {
        self.accumulator.apply(
          text,
          start: update.firstSegmentStart,
          endsUtterance: update.isFinal || update.endsUtterance,
        )
        // A partial during finishing is not the end: wait for the
        // final (or an error, or the 4 s timeout) so the tail word
        // is not clipped. Result+error co-delivery: result applied
        // first, then delivery.
        if update.isFinal || update.errorDescription != nil {
          self.deliver(attempt: attempt)
        }
        return
      }
      if !text.isEmpty {
        self.restartPolicy.notePartial()
      }
      self.accumulator.apply(
        text,
        start: update.firstSegmentStart,
        endsUtterance: update.isFinal || update.endsUtterance,
      )
      if update.isFinal {
        // Final mid-recording is an utterance boundary, not the end
        // of the dictation (B3). A co-delivered error is handled
        // after the result, below.
        if update.errorDescription == nil {
          self.restartRecognizer()
          return
        }
      } else if update.errorDescription == nil {
        return
      }
    }

    guard let errorDescription = update.errorDescription else { return }
    if finishing {
      self.deliver(attempt: attempt)
      return
    }
    switch self.restartPolicy.noteError(isNoSpeech: update.isNoSpeechError) {
    case .restartSilently, .restart:
      self.restartRecognizer()
    case .finishWithAccumulated:
      KeyboardTrace.add("ikd errorCap \(String(errorDescription.prefix(48)))")
      self.finish(reason: .errorCap)
    }
  }

  fileprivate struct RecognitionUpdate: Sendable {
    var text: String?
    var firstSegmentStart: TimeInterval?
    var endsUtterance: Bool
    var isFinal: Bool
    var errorDescription: String?
    var isNoSpeechError: Bool
  }

  /// Built outside main-actor isolation: Speech calls this on its own
  /// queue, and a closure inferred as @MainActor would trap there
  /// under Swift 6 (M8). Only Sendable values cross the hop.
  nonisolated private static func makeResultHandler(
    deliver: @escaping @MainActor @Sendable (RecognitionUpdate) -> Void,
  ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
    { result, error in
      let update = RecognitionUpdate(
        text: result?.bestTranscription.formattedString,
        firstSegmentStart: result?.bestTranscription.segments.first?.timestamp,
        endsUtterance: result?.speechRecognitionMetadata != nil,
        isFinal: result?.isFinal ?? false,
        errorDescription: error.map { ($0 as NSError).localizedDescription },
        isNoSpeechError: error.map(Self.isNoSpeechError) ?? false,
      )
      Task { @MainActor in deliver(update) }
    }
  }

  /// kAFAssistantErrorDomain 1110: "No speech detected".
  nonisolated private static func isNoSpeechError(_ error: Error) -> Bool {
    let nsError = error as NSError
    return nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 1110
  }
}
