import AVFoundation
import Combine

import SwiftUI

@MainActor
protocol ModelLoading: AnyObject {
  func loadModel(variant: ModelVariant, from url: URL) async -> Bool
}

@MainActor
final class SpeechRecognitionService: ObservableObject {

  init() {
    self.setupDarwinObservers()
    self.setupSessionCallbacks()
    self.forwardSessionState()
  }

  static let maxRecordingDuration: TimeInterval = 30 * 60

  @Published var isRecording = false
  @Published var isSessionActive = false
  @Published var historySaveGeneration = 0

  let session = BackgroundAudioSession()
  let whisperService = WhisperKitTranscriptionService()
  let appleService = AppleSpeechTranscriptionService()
  weak var downloadService: ModelDownloadService?

  let settings = SharedSettings()
  let accumulator = AudioBufferAccumulator()
  let audioRecorder = AudioRecorder()
  var currentTranscription = ""
  var currentAudioFileName: String?
  var currentWordBoundaries: (start: Float, end: Float)?

  @Published private(set) var isStopping = false

  var activeLoadState: ModelLoadState {
    switch self.settings.selectedVariant.engine {
    case .whisperKit: self.whisperService.loadState
    case .parakeet: .unloaded // Lean build: Parakeet engine removed; case kept so saved settings still decode.
    case .moonshine: .unloaded // Lean build: Moonshine engine removed; case kept so saved settings still decode.
    case .appleSpeech: self.appleService.loadState
    }
  }

  func startRecording() {
    let _ = String(describing: self.activeLoadState)
    let micAuth = self.settings.isMicrophoneAuthorized
    let _ = self.session.isSessionActive
    let _ = self.session.audioEngine.isRunning

    guard !self.isRecording, !self.isStopping else {
      return
    }
    guard micAuth else {
      self.errorMessage = "Microphone access is required for voice input."
      return
    }
    guard self.activeLoadState == .loaded else {
      return
    }

    self.errorMessage = nil
    self.currentTranscription = ""
    self.currentAudioFileName = "\(UUID().uuidString).caf"

    guard self.ensureSessionActive() else {
      return
    }

    self.accumulator.reset()
    self.startAudioCapture()
    self.isRecording = true
    self.settings.isRecording = true
    self.armMaxDurationTimer()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStarted)
  }

  func startCapture() {
    let micAuth = self.settings.isMicrophoneAuthorized
    let _ = self.session.isSessionActive
    let _ = self.session.audioEngine.isRunning
    let _ = String(describing: self.activeLoadState)

    guard !self.isRecording, !self.isStopping else {
      return
    }
    guard micAuth else {
      self.errorMessage = "Microphone access is required for voice input."
      return
    }

    self.errorMessage = nil
    self.currentTranscription = ""
    self.currentAudioFileName = "\(UUID().uuidString).caf"

    guard self.ensureSessionActive() else {
      return
    }

    self.accumulator.reset()
    self.startAudioCapture()

    self.isRecording = true
    self.settings.isRecording = true
    self.armMaxDurationTimer()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStarted)
  }

  /// How long a stop may wait for a model that is still loading before it gives up and lets the
  /// transcription fail plainly instead of hanging. Loading a model is the app's job while it is
  /// in the foreground; a stop must never wait on it without a bound (see UI_WORKLOG.md: the
  /// unbounded wait in this method is what froze the first 1.21.0 dictation on the phone).
  private static let stopLoadGrace: TimeInterval = 5

  func stopRecording() async {
    let _ = String(describing: self.activeLoadState)

    self.settings.synchronize()
    let discardRequested = self.settings.dictationDiscardRequested
    if discardRequested {
      self.settings.dictationDiscardRequested = false
      self.settings.synchronize()
    }

    guard !self.isStopping else {
      return
    }
    guard self.isRecording else {
      self.settings.isRecording = false
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      return
    }
    self.isRecording = false
    self.isStopping = true
    let stopGeneration = self.stopGeneration
    self.armStopWatchdog()

    self.cancelMaxDurationTimer()
    self.session.deactivateTap()

    if discardRequested {
      DictationTrace.add("app: stop requested as discard, dropping the recording untranscribed")
      self.discardRecordingFile()
      self.isStopping = false
      self.stopWatchdog?.invalidate()
      self.stopWatchdog = nil
      self.settings.isRecording = false
      self.settings.dictationSessionToken = nil
      self.settings.synchronize()
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      return
    }

    let savedSamples = self.accumulator.samples
    let stylingHost = OnboardingTextEntry.stylingHost(self.settings.hostBundleId)

    if self.activeLoadState == .loading {
      await self.waitForModelReady(grace: Self.stopLoadGrace)
      guard stopGeneration == self.stopGeneration else { return }
    }

    await self.runFinalTranscription(samples: savedSamples, stylingHost: stylingHost)

    guard stopGeneration == self.stopGeneration else { return }

    self.saveHistoryRecord()

    self.isStopping = false
    self.stopWatchdog?.invalidate()
    self.stopWatchdog = nil
    self.settings.isRecording = false
    self.settings.dictationSessionToken = nil
    self.settings.synchronize()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
  }

  /// Polls the load state until the model is ready or the grace period runs out. Unlike
  /// `awaitModelLoad()` this always returns: awaiting a WhisperKit load task's value cannot be
  /// interrupted, and a load that is stuck (for example on damaged model files) would otherwise
  /// suspend the stop forever.
  private func waitForModelReady(grace: TimeInterval) async {
    let deadline = Date().addingTimeInterval(grace)
    while self.activeLoadState == .loading, Date() < deadline {
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
    if self.activeLoadState == .loading {
      DictationTrace.add("app: stop proceeding while model still loading after \(Int(grace))s grace")
    }
  }

  private func discardRecordingFile() {
    self.currentTranscription = ""
    self.currentWordBoundaries = nil
    if let result = self.audioRecorder.stopRecording() {
      try? FileManager.default.removeItem(at: result.url)
    }
    self.currentAudioFileName = nil
  }

  /// Last-resort safety only: every await on the stop path is now bounded well below this
  /// interval, so a firing watchdog means something unforeseen wedged. Firing bumps
  /// `stopGeneration`, which makes the original stop task bail out silently at its next
  /// checkpoint instead of resuming later and posting a second `dictationStopped`.
  private func armStopWatchdog() {
    self.stopWatchdog?.invalidate()
    self.stopWatchdog = Timer.scheduledTimer(withTimeInterval: 25, repeats: false) { [weak self] _ in
      Task { @MainActor [weak self] in
        guard let self, self.isStopping else { return }
        DictationTrace.add("app: stop watchdog fired, clearing the stuck stopping state")
        self.stopGeneration += 1
        self.isStopping = false
        self.settings.isRecording = false
        self.settings.dictationSessionToken = nil
        self.settings.synchronize()
        TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      }
    }
  }

  func loadModelIfAvailable(downloadService: ModelDownloadService) async {
    let selected = self.settings.selectedVariant
    if selected.engine == .appleSpeech {
      await self.appleService.loadModel(variant: selected)
      self.settings.modelLoaded = self.appleService.loadState == .loaded
      return
    }
    guard let url = downloadService.activeModelFolderURL else { return }
    _ = await self.loadModel(variant: selected, from: url)
    self.settings.modelLoaded = self.activeLoadState == .loaded
    DictationTrace.add("app: load finished, state=\(String(describing: self.activeLoadState))")
  }

  func reloadModel(variant: ModelVariant, folderURL: URL?) async {
    await self.unloadAllEngines()
    guard let folderURL else { return }
    _ = await self.loadModel(variant: variant, from: folderURL)
  }

  func deactivateCompletely() async {
    await self.unloadAllEngines()
    self.session.endSession()
  }

  func startRecordingAfterModelLoad() async {
    let _ = String(describing: self.activeLoadState)
    DictationTrace.add("app: start requested, load=\(String(describing: self.activeLoadState)) variant=\(self.settings.selectedVariant.rawValue)")
    guard !self.isStopping else {
      DictationTrace.add("app: ignored start, already stopping")
      return
    }
    if self.activeLoadState == .loaded {
      DictationTrace.add("app: recording starts, model loaded")
      self.startRecording()
    } else {
      DictationTrace.add("app: capturing while model loads")
      self.startCapture()
      if let downloadService {
        self.settings.isModelLoading = true
        Task {
          defer { self.settings.isModelLoading = false }
          downloadService.verifyExistingModels()
          await self.loadModelIfAvailable(downloadService: downloadService)
        }
      }
    }
  }

  private var errorMessage: String?
  private var sessionCancellable: AnyCancellable?

  private var requestStartObserver: DarwinNotificationObserver?
  private var requestStopObserver: DarwinNotificationObserver?
  private var sessionStatusObserver: DarwinNotificationObserver?

  private var maxDurationTimer: Timer?
  private var stopWatchdog: Timer?
  private var stopGeneration = 0

  private func armMaxDurationTimer() {
    self.maxDurationTimer?.invalidate()
    let cap = Self.maxRecordingDuration
    self.maxDurationTimer = Timer.scheduledTimer(
      withTimeInterval: cap,
      repeats: false,
    ) { [weak self] _ in
      Task { @MainActor [weak self] in await self?.stopRecording() }
    }
  }

  private func cancelMaxDurationTimer() {
    self.maxDurationTimer?.invalidate()
    self.maxDurationTimer = nil
  }

  private func unloadAllEngines() async {
    await self.whisperService.unloadModel()
  }

  private func ensureSessionActive() -> Bool {
    guard !self.session.isSessionActive else {
      return true
    }
    do {
      try self.session.startSession()
      return true
    } catch {
      self.errorMessage = String(
        localized: "Failed to configure audio session.",
        comment: "Error when audio session setup fails",
      )
      return false
    }
  }

  private func startAudioCapture() {
    let inputNode = self.session.audioEngine.inputNode
    let recordingFormat = inputNode.outputFormat(forBus: 0)

    if let fileName = currentAudioFileName {
      _ = self.audioRecorder.startRecording(fileName: fileName, format: recordingFormat)
    }

    self.session.activateTap(accumulator: self.accumulator, recorder: self.audioRecorder)
  }

}

extension SpeechRecognitionService {

  func setupDarwinObservers() {
    self.setupDictationObservers()
    self.sessionStatusObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestSessionStatus
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else { return }
        let active = self.session.isSessionActive
        let recording = self.isRecording
        if active {
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.sessionStarted)
        }
        if recording {
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStarted)
        }
      }
    }
  }

  func setupSessionCallbacks() {
    self.session.onInterruptionBegan = { [weak self] in
      Task { @MainActor [weak self] in await self?.stopRecording() }
    }
    self.session.onSessionEnded = { [weak self] in
      Task { @MainActor [weak self] in await self?.stopRecording() }
    }
  }

  func forwardSessionState() {
    self.sessionCancellable = self.session.$isSessionActive
      .receive(on: DispatchQueue.main)
      .sink { [weak self] active in
        self?.isSessionActive = active
      }
  }

  private func hasValidSessionToken(caller _: String) -> Bool {
    let tokenSettings = SharedSettings()
    tokenSettings.synchronize()
    guard tokenSettings.dictationSessionToken != nil else {
      return false
    }
    return true
  }

  private func setupDictationObservers() {
    self.requestStartObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestStartDictation
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else {
          return
        }
        guard self.hasValidSessionToken(caller: "requestStartDictation") else { return }
        guard !self.settings.isDictationLocked else {
          TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationLockChanged)
          return
        }
        let _ = String(describing: self.activeLoadState)
        await self.startRecordingAfterModelLoad()
      }
    }

    self.requestStopObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.requestStopDictation
    ) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self else {
          return
        }
        guard self.hasValidSessionToken(caller: "requestStopDictation") else { return }
        await self.stopRecording()
      }
    }
  }

}

extension SpeechRecognitionService: ModelLoading {

  func loadModel(variant: ModelVariant, from url: URL) async -> Bool {
    switch variant.engine {
    case .whisperKit:
      await self.whisperService.loadModel(variant: variant, from: url.path)
      return self.whisperService.loadState == .loaded

    case .parakeet:
      // Lean build: Parakeet was removed (no Arabic, too heavy for a 3 GB phone). Saved
      // selections of it are already redirected to Whisper Base by SharedSettings.
      return false

    case .moonshine:
      // Lean build: Moonshine was removed (English-only). Saved selections of it are already
      // redirected to Whisper Base by SharedSettings.
      return false

    case .appleSpeech:
      await self.appleService.loadModel(variant: variant)
      return self.appleService.loadState == .loaded
    }
  }
}
