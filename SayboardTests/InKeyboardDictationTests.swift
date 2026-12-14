import Foundation
import Testing

/// 1.29.0: Arabic-Indic number-row long-press removal, plus the
/// in-keyboard dictation experiment's pure logic (see
/// INKEYBOARD_DICTATION_SPEC.md, revised after adversarial review).
/// Everything here runs without WebKit, Speech or a microphone —
/// that is the point of keeping the decisions in Shared (B1/M8).
@Suite("In-keyboard dictation (1.29.0)")
@MainActor
struct InKeyboardDictationTests {

  private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "inkeyboard-tests-\(UUID().uuidString)"))
  }

  // MARK: - Item 1: no Arabic-Indic digits on the number row

  @Test
  func `arabic long-press variants keep آ and ة, digits have none`() {
    #expect(KeyboardLongPressVariants.arabic["ا"] == "آ")
    #expect(KeyboardLongPressVariants.arabic["ه"] == "ة")
    #expect(KeyboardLongPressVariants.arabic["ي"] == "ئ")
    #expect(KeyboardLongPressVariants.arabic["ل"] == "لا")
    // Bola, 1.29.0: no ١٢٣ on number-row long-press.
    for digit in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"] {
      #expect(KeyboardLongPressVariants.arabic[digit] == nil)
    }
    #expect(KeyboardLongPressVariants.arabic.count == 4)
  }

  // MARK: - B1 phase machine

  @Test
  func `tap accepted once, double-tap and finishing taps ignored`() {
    var machine = InKeyboardSessionMachine()
    #expect(machine.tapStart(captureReady: true) == .beginCapture(attempt: 1))
    #expect(machine.phase == .starting(attempt: 1))
    #expect(machine.phase.isRecording)
    #expect(!machine.phase.isProcessing)
    #expect(machine.tapStart(captureReady: true) == .none)
    #expect(machine.captureStarted(attempt: 1) == .none)
    #expect(machine.phase == .listening(attempt: 1))
    #expect(machine.finishRequested() == .stopCaptureAndFinish(attempt: 1))
    #expect(machine.phase == .finishing(attempt: 1))
    #expect(!machine.phase.isRecording)
    #expect(machine.phase.isProcessing)
    // No second dictation during finishing.
    #expect(machine.tapStart(captureReady: true) == .none)
    #expect(machine.cancelRequested() == .none)
    #expect(machine.finalDelivered(attempt: 1) == .deliverFinal(attempt: 1))
    #expect(machine.phase == .idle)
    // Next tap gets a fresh attempt.
    #expect(machine.tapStart(captureReady: true) == .beginCapture(attempt: 2))
  }

  @Test
  func `cancel during starting invalidates the attempt`() {
    var machine = InKeyboardSessionMachine()
    #expect(machine.tapStart(captureReady: false) == .waitForCaptureReady(attempt: 1))
    #expect(machine.cancelRequested() == .discardAndStopCapture(attempt: 1))
    #expect(machine.phase == .idle)
    // Late callbacks for the dead attempt can never revive it or
    // turn the mic on.
    #expect(machine.captureBecameReady() == .none)
    #expect(machine.captureStarted(attempt: 1) == .none)
    #expect(machine.finalDelivered(attempt: 1) == .none)
    #expect(machine.phase == .idle)
  }

  @Test
  func `ready wait begins capture, timeout falls back to app path`() {
    var machine = InKeyboardSessionMachine()
    #expect(machine.tapStart(captureReady: false) == .waitForCaptureReady(attempt: 1))
    #expect(machine.captureBecameReady() == .beginCapture(attempt: 1))

    var timedOut = InKeyboardSessionMachine()
    #expect(timedOut.tapStart(captureReady: false) == .waitForCaptureReady(attempt: 1))
    #expect(timedOut.readyWaitTimedOut(attempt: 1) == .fallbackToAppPath)
    #expect(timedOut.phase == .idle)
    #expect(timedOut.captureBecameReady() == .none)
  }

  @Test
  func `capture failure and interruption transitions`() {
    var failed = InKeyboardSessionMachine()
    _ = failed.tapStart(captureReady: true)
    #expect(failed.captureFailed(attempt: 1) == .failStart(attempt: 1))
    #expect(failed.phase == .idle)

    var interrupted = InKeyboardSessionMachine()
    _ = interrupted.tapStart(captureReady: true)
    _ = interrupted.captureStarted(attempt: 1)
    #expect(interrupted.captureInterrupted(attempt: 1) == .finishWithoutCapture(attempt: 1))
    #expect(interrupted.phase == .finishing(attempt: 1))
    #expect(interrupted.finalDelivered(attempt: 1) == .deliverFinal(attempt: 1))
  }

  // MARK: - Route decision (B2/B5/M1/M6/M7/M9)

  private func routeInputs(
    toggle: Bool = true,
    fullAccess: Bool = true,
    shared: Bool = true,
    appSession: Bool = false,
    heartbeatAge: TimeInterval = 99,
    speech: InKeyboardSpeechAuth = .authorized,
    recognizer: InKeyboardRecognizerState = .available(locale: "ar-EG"),
    capture: InKeyboardCaptureState = .ready,
    captureLatched: Bool = false,
    crashLatched: Bool = false,
    secure: Bool = false,
  ) -> InKeyboardRouteInputs {
    InKeyboardRouteInputs(
      toggleEnabled: toggle,
      hasFullAccess: fullAccess,
      hasSharedChannel: shared,
      appSessionActive: appSession,
      heartbeatAge: heartbeatAge,
      speechAuth: speech,
      recognizer: recognizer,
      captureState: capture,
      captureFailedLatched: captureLatched,
      crashLatched: crashLatched,
      secureField: secure,
    )
  }

  @Test
  func `route table: blockers, precedence, latches, gates`() {
    #expect(InKeyboardRouter.route(self.routeInputs()) == .inKeyboard(waitForReady: false))
    #expect(
      InKeyboardRouter.route(self.routeInputs(capture: .attaching))
        == .inKeyboard(waitForReady: true)
    )
    #expect(
      InKeyboardRouter.route(self.routeInputs(capture: .notAttached))
        == .inKeyboard(waitForReady: true)
    )
    #expect(InKeyboardRouter.route(self.routeInputs(toggle: false)) == .appPath(reason: "toggleOff"))
    #expect(InKeyboardRouter.route(self.routeInputs(shared: false)) == .blocked(reason: "sharedChannel"))
    #expect(InKeyboardRouter.route(self.routeInputs(fullAccess: false)) == .blocked(reason: "fullAccess"))
    // App background session precedence only with a fresh heartbeat.
    #expect(
      InKeyboardRouter.route(self.routeInputs(appSession: true, heartbeatAge: 0.5))
        == .appPath(reason: "appSession")
    )
    #expect(
      InKeyboardRouter.route(self.routeInputs(appSession: true, heartbeatAge: 30))
        == .inKeyboard(waitForReady: false)
    )
    #expect(InKeyboardRouter.route(self.routeInputs(crashLatched: true)) == .appPath(reason: "crashLatch"))
    #expect(
      InKeyboardRouter.route(self.routeInputs(captureLatched: true))
        == .appPath(reason: "captureFailedLatch")
    )
    #expect(InKeyboardRouter.route(self.routeInputs(secure: true)) == .appPath(reason: "secureField"))
    #expect(
      InKeyboardRouter.route(self.routeInputs(speech: .notDetermined))
        == .appPath(reason: "speechPermission")
    )
    #expect(
      InKeyboardRouter.route(self.routeInputs(recognizer: .unsupportedOnDevice))
        == .appPath(reason: "onDeviceUnsupported")
    )
    #expect(
      InKeyboardRouter.route(self.routeInputs(recognizer: .unavailable))
        == .appPath(reason: "recognizerUnavailable")
    )
    #expect(
      InKeyboardRouter.route(self.routeInputs(recognizer: .missing))
        == .appPath(reason: "recognizerMissing")
    )
    #expect(
      InKeyboardRouter.route(self.routeInputs(capture: .failed)) == .appPath(reason: "captureFailed")
    )
  }

  // MARK: - Accumulator, Arabic (M4)

  @Test
  func `accumulator correction in final replaces, next utterance appends`() {
    var accumulator = TranscriptAccumulator()
    accumulator.apply("أنا رايح السوق", start: 0, endsUtterance: false)
    accumulator.apply("أنا رايح السوق بكرة", start: 0, endsUtterance: true)
    #expect(accumulator.text == "أنا رايح السوق بكرة")
    accumulator.apply("وهجيب خضار", start: 5, endsUtterance: true)
    #expect(accumulator.text == "أنا رايح السوق بكرة وهجيب خضار")
  }

  @Test
  func `accumulator short utterance and repeated final`() {
    var accumulator = TranscriptAccumulator()
    accumulator.apply("تمام", start: 0, endsUtterance: true)
    accumulator.apply("تمام", start: 0, endsUtterance: true)
    #expect(accumulator.text == "تمام")
  }

  @Test
  func `accumulator arabic punctuation joining`() {
    #expect(TranscriptAccumulator.join(["إزيك؟", "أنا كويس"]) == "إزيك؟ أنا كويس")
    #expect(TranscriptAccumulator.join(["أنا كويس", "، الحمد لله"]) == "أنا كويس، الحمد لله")
    #expect(TranscriptAccumulator.join(["قال «تمام", "» ومشي"]) == "قال «تمام» ومشي")
    var accumulator = TranscriptAccumulator()
    accumulator.apply("إزيك؟", start: 0, endsUtterance: true)
    accumulator.apply("أنا كويس، الحمد لله", start: 3, endsUtterance: true)
    #expect(accumulator.text == "إزيك؟ أنا كويس، الحمد لله")
  }

  @Test
  func `accumulator diacritics and tatweel join without space`() {
    #expect(TranscriptAccumulator.join(["الســ", "لام"]) == "الســلام")
    #expect(TranscriptAccumulator.join(["كتاب", "\u{064B}ا"]) == "كتاب\u{064B}ا")
    var accumulator = TranscriptAccumulator()
    accumulator.apply("بِسْمِ ٱللَّهِ", start: 0, endsUtterance: true)
    #expect(accumulator.text == "بِسْمِ ٱللَّهِ")
  }

  @Test
  func `accumulator arabic-indic digits and code-switched english`() {
    var digits = TranscriptAccumulator()
    digits.apply("عندي ٣ كتب", start: 0, endsUtterance: true)
    digits.apply("عندي ٣ كتب جداد", start: 0, endsUtterance: true)
    #expect(digits.text == "عندي ٣ كتب جداد")

    var switched = TranscriptAccumulator()
    switched.apply("أنا هعمل meeting بكرة", start: 0, endsUtterance: true)
    switched.apply("أنا هعمل Meeting بكرة الصبح", start: 0, endsUtterance: true)
    #expect(switched.text == "أنا هعمل Meeting بكرة الصبح")
  }

  @Test
  func `accumulator cumulative result replaces committed utterances`() {
    var accumulator = TranscriptAccumulator()
    accumulator.apply("صباح الخير", start: 0, endsUtterance: true)
    accumulator.apply("إزيك", start: 3, endsUtterance: true)
    #expect(accumulator.text == "صباح الخير إزيك")
    accumulator.apply("صباح الخير إزيك عامل إيه", start: 0, endsUtterance: false)
    #expect(accumulator.text == "صباح الخير إزيك عامل إيه")
  }

  // MARK: - Restart policy + callback sequences (B3/M8)

  @Test
  func `restart policy: no-speech silent, error cap, partial resets`() {
    var policy = RecognitionRestartPolicy()
    #expect(policy.noteError(isNoSpeech: true) == .restartSilently)
    #expect(policy.consecutiveErrors == 0)
    #expect(policy.noteError(isNoSpeech: false) == .restart)
    #expect(policy.noteError(isNoSpeech: false) == .restart)
    policy.notePartial()
    #expect(policy.consecutiveErrors == 0)
    #expect(policy.noteError(isNoSpeech: false) == .restart)
    #expect(policy.noteError(isNoSpeech: false) == .restart)
    #expect(policy.noteError(isNoSpeech: false) == .finishWithAccumulated)
  }

  @Test
  func `callback sequence: final mid-recording restarts and keeps both`() {
    var machine = InKeyboardSessionMachine()
    var accumulator = TranscriptAccumulator()
    _ = machine.tapStart(captureReady: true)
    _ = machine.captureStarted(attempt: 1)
    // Final while listening = utterance boundary + restart, not delivery.
    accumulator.apply("أول جملة", start: 0, endsUtterance: true)
    accumulator.commitCurrent()
    #expect(machine.phase == .listening(attempt: 1))
    accumulator.apply("تاني جملة", start: 4, endsUtterance: false)
    #expect(machine.finishRequested() == .stopCaptureAndFinish(attempt: 1))
    accumulator.apply("تاني جملة كاملة", start: 4, endsUtterance: true)
    #expect(machine.finalDelivered(attempt: 1) == .deliverFinal(attempt: 1))
    #expect(accumulator.text == "أول جملة تاني جملة كاملة")
  }

  @Test
  func `callback sequence: result plus error applies result first`() {
    var accumulator = TranscriptAccumulator()
    var policy = RecognitionRestartPolicy()
    // Co-delivered final + error: commit the text, then restart.
    accumulator.apply("الكلام وصل", start: 0, endsUtterance: true)
    #expect(policy.noteError(isNoSpeech: false) == .restart)
    #expect(accumulator.text == "الكلام وصل")
  }

  @Test
  func `callback sequence: no final timeout delivers accumulator`() {
    var machine = InKeyboardSessionMachine()
    var accumulator = TranscriptAccumulator()
    _ = machine.tapStart(captureReady: true)
    _ = machine.captureStarted(attempt: 1)
    accumulator.apply("مفيش نتيجة أخيرة", start: 0, endsUtterance: false)
    _ = machine.finishRequested()
    // 4 s timeout path: deliver whatever accumulated.
    #expect(machine.finalDelivered(attempt: 1) == .deliverFinal(attempt: 1))
    #expect(accumulator.text == "مفيش نتيجة أخيرة")
  }

  // MARK: - Locale, level, downsampler (M1/B2/M3)

  @Test
  func `arabic locale pick prefers egyptian, gates on-device and availability`() {
    let both = [
      ArabicSpeechLocale.Candidate(
        identifier: "ar-EG", isSupported: true, supportsOnDevice: true, isAvailable: true,
      ),
      ArabicSpeechLocale.Candidate(
        identifier: "ar-SA", isSupported: true, supportsOnDevice: true, isAvailable: true,
      ),
    ]
    #expect(ArabicSpeechLocale.pick(from: both, requireAvailable: true) == "ar-EG")

    var egyptianUnavailable = both
    egyptianUnavailable[0].isAvailable = false
    #expect(ArabicSpeechLocale.pick(from: egyptianUnavailable, requireAvailable: true) == "ar-SA")
    // The app path's historical gate ignores availability.
    #expect(ArabicSpeechLocale.pick(from: egyptianUnavailable, requireAvailable: false) == "ar-EG")

    var noOnDevice = both
    noOnDevice[0].supportsOnDevice = false
    noOnDevice[1].supportsOnDevice = false
    #expect(ArabicSpeechLocale.pick(from: noOnDevice, requireAvailable: true) == nil)
  }

  @Test
  func `level scaler matches app rms times fourteen with decay`() {
    var scaler = DictationLevelScaler()
    #expect(scaler.update(rms: 0) == 0)
    #expect(abs(scaler.update(rms: 0.05) - 0.7) < 0.001)
    #expect(scaler.update(rms: 1) == 1)
    let decayed = scaler.update(rms: 0)
    #expect(abs(decayed - 0.72) < 0.001)
    scaler.reset()
    #expect(scaler.level == 0)
  }

  @Test
  func `downsampler mirror matches the page js cases`() {
    var downsampler = BoxAverageDownsampler(contextRate: 48_000)
    #expect(downsampler.targetRate == 16_000)
    #expect(downsampler.process([0.3, 0.3, 0.3, -0.6, 0, 0.6]) == [9_830, 0])

    var carry = BoxAverageDownsampler(contextRate: 48_000)
    #expect(carry.process([0.9, 0.9]).isEmpty)
    #expect(carry.process([0.9, 0, 0, 0]) == [29_490, 0])

    var bluetooth = BoxAverageDownsampler(contextRate: 8_000)
    #expect(bluetooth.targetRate == 8_000)
    #expect(bluetooth.process([0.5, -0.5, 2, -2]) == [16_383, -16_383, 32_767, -32_767])

    #expect(abs(BoxAverageDownsampler.rms([0.5, -0.5]) - 0.5) < 0.001)
    #expect(BoxAverageDownsampler.rms([]) == 0)
  }

  // MARK: - Latches (B6/M7)

  @Test
  func `latch transitions and crash recovery`() {
    var state = InKeyboardLatchState()
    state = InKeyboardLatch.reduce(state, .attachStarted)
    #expect(state.attachMarker)
    // Process died mid-attach: next launch auto-disables.
    let recovered = InKeyboardLatch.recoveredOnLaunch(state)
    #expect(recovered.crashLatched)
    #expect(!recovered.attachMarker)
    // Only a toggle cycle clears the crash latch.
    #expect(InKeyboardLatch.reduce(recovered, .captureStartSucceeded).crashLatched)
    #expect(!InKeyboardLatch.reduce(recovered, .toggleCycled).isLatched)

    var ready = InKeyboardLatch.reduce(state, .attachReady)
    #expect(!ready.attachMarker)
    #expect(InKeyboardLatch.recoveredOnLaunch(ready) == ready)

    ready = InKeyboardLatch.reduce(ready, .captureStartFailed)
    #expect(ready.captureFailedLatched)
    ready = InKeyboardLatch.reduce(ready, .captureStartSucceeded)
    #expect(!ready.captureFailedLatched)
  }

  // MARK: - Capture message decoding (M8)

  @Test
  func `capture message decoder validates shape`() {
    #expect(
      CaptureMessageDecoder.decode(
        type: "ready", attemptID: nil, dataBase64: nil, rms: nil,
        reason: nil, contextRate: nil, trackRate: nil, channelCount: nil,
      ) == .ready
    )
    let pcm = Data([1, 0, 2, 0])
    #expect(
      CaptureMessageDecoder.decode(
        type: "audio", attemptID: "a1", dataBase64: pcm.base64EncodedString(),
        rms: 0.25, reason: nil, contextRate: nil, trackRate: nil, channelCount: nil,
      ) == .audio(attempt: "a1", data: pcm, rms: 0.25)
    )
    // Malformed base64, odd byte count, unknown type, missing attempt.
    #expect(
      CaptureMessageDecoder.decode(
        type: "audio", attemptID: "a1", dataBase64: "!!!", rms: nil,
        reason: nil, contextRate: nil, trackRate: nil, channelCount: nil,
      ) == nil
    )
    #expect(
      CaptureMessageDecoder.decode(
        type: "audio", attemptID: "a1", dataBase64: Data([1]).base64EncodedString(),
        rms: nil, reason: nil, contextRate: nil, trackRate: nil, channelCount: nil,
      ) == nil
    )
    #expect(
      CaptureMessageDecoder.decode(
        type: "mystery", attemptID: "a1", dataBase64: nil, rms: nil,
        reason: nil, contextRate: nil, trackRate: nil, channelCount: nil,
      ) == nil
    )
    #expect(
      CaptureMessageDecoder.decode(
        type: "failed", attemptID: nil, dataBase64: nil, rms: nil,
        reason: "x", contextRate: nil, trackRate: nil, channelCount: nil,
      ) == nil
    )
    #expect(
      CaptureMessageDecoder.decode(
        type: "started", attemptID: "a1", dataBase64: nil, rms: nil,
        reason: nil, contextRate: 48_000, trackRate: 48_000, channelCount: 1,
      ) == .started(attempt: "a1", contextRate: 48_000, trackRate: 48_000, channelCount: 1)
    )
  }

  // MARK: - Pipeline parity, history, defaults (M2/B4)

  @Test
  func `final text pipeline sanitize style cleanup snippets in order`() {
    let options = DictationCleanup.Options()
    #expect(
      DictationFinalTextPipeline.process(
        "أنا رايح السوق",
        style: .formal,
        cleanupOptions: options,
        snippets: [],
      ) == "أنا رايح السوق."
    )
    #expect(
      DictationFinalTextPipeline.process(
        "إيه الأخبار النهاردة",
        style: .formal,
        cleanupOptions: options,
        snippets: [],
      ) == "إيه الأخبار النهاردة؟"
    )
    let snippet = Snippet(trigger: "العنوان", replacement: "١٢ شارع النيل")
    #expect(
      DictationFinalTextPipeline.process(
        "ابعت على العنوان",
        style: .formal,
        cleanupOptions: options,
        snippets: [snippet],
      ) == "ابعت على ١٢ شارع النيل."
    )
  }

  @Test
  func `history text-only records have no usable audio file`() {
    #expect(!HistoryStore.hasUsableAudioFileName(""))
    #expect(!HistoryStore.hasUsableAudioFileName("../history.json"))
    #expect(HistoryStore.hasUsableAudioFileName("recording.m4a"))
    #expect(HistoryStore.shared.audioFileURL(for: "") == nil)
  }

  @Test
  func `in-keyboard toggle defaults off and latches persist`() throws {
    let defaults = try self.freshDefaults()
    let settings = SharedSettings(defaults: defaults)
    #expect(!settings.inKeyboardDictationEnabled)
    settings.inKeyboardDictationEnabled = true
    #expect(SharedSettings(defaults: defaults).inKeyboardDictationEnabled)

    settings.inKeyboardLatchState = InKeyboardLatchState(
      attachMarker: true,
      crashLatched: false,
      captureFailedLatched: true,
    )
    let reloaded = SharedSettings(defaults: defaults).inKeyboardLatchState
    #expect(reloaded.attachMarker)
    #expect(reloaded.captureFailedLatched)
    #expect(!reloaded.crashLatched)

    settings.inKeyboardPendingOutcome = .inKeyboardFieldChangedSaved
    #expect(
      SharedSettings(defaults: defaults).inKeyboardPendingOutcome
        == .inKeyboardFieldChangedSaved
    )
  }
}
