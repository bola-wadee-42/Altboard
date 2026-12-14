
import ObjectiveC

import SwiftUI
import UIKit

final class KeyboardViewController: UIInputViewController {

  nonisolated(unsafe) static weak var activeInstance: KeyboardViewController?

  var isPerformingHistoryNavigation = false
  var previousSpaceTap: PeriodShortcut.Tap?

  let keyboardState = KeyboardState()

  var processingTimeoutTimer: Timer?
  var processingStartTime: Date?
  var receivedPingDuringProcessing = false

  /// Which dictation path owns the recording UI (1.29.0, B1/B2).
  /// Stop/cancel route by this ownership, never by current
  /// availability; availability only decides a new start.
  enum DictationOwner {
    case none
    case app
    case inKeyboard
  }

  var dictationOwner = DictationOwner.none
  /// Field binding captured at in-keyboard start (B4): text may only
  /// be inserted if both still match at delivery.
  var inKeyboardField: (documentID: UUID, host: String?)?
  var isKeyboardVisible = false
  private static var lastInKeyboardFallbackReason: String?

  override func loadView() {
    super.loadView()
    view.backgroundColor = .clear
    view.clipsToBounds = true

    if let inputView = view as? UIInputView {
      inputView.allowsSelfSizing = true
    }
  }

  override func updateViewConstraints() {
    super.updateViewConstraints()
    if self.heightConstraint == nil {
      for constraint in view.constraintsAffectingLayout(for: .vertical) {
        constraint.priority = .defaultHigh
      }
      let kind = self.keyboardState.keyboardKind
      let initialHeight = KeyboardMetrics.totalHeight(actionBarVisible: false, kind: kind)
      let hc = view.heightAnchor.constraint(equalToConstant: initialHeight)
      hc.priority = UILayoutPriority(rawValue: 999)
      hc.isActive = true
      self.heightConstraint = hc
    }
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    // Extension-process evidence (1.26.0): if iOS jetsams this keyboard
    // mid-typing, the trace shows the footprint it died at. See KeyboardTrace.
    KeyboardTrace.add("kb load")
    Self.lastLoggedFootprintMB = ProcessFootprint.residentMB()
    KeyboardMetrics.refreshScale()
    self.keyboardState.bootstrapLayoutSettings()
    Self.activeInstance = self
    self.setupTranscriptionObserver()
    self.setupSessionObservers()
    self.setupForegroundObserver()
    self.keyboardState.onStaleLevelDetected = { [weak self] in
      guard let self, self.dictationOwner != .inKeyboard else { return }
      self.resetProcessingState()
    }
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    Self.logFootprintIfMoved("kb appear")
    Self.activeInstance = self
    self.isKeyboardVisible = true
    KeyboardMetrics.refreshScale()
    if self.hostingController == nil {
      self.setupKeyboardView()
    }
    self.adoptInKeyboardSessionIfActive()
    self.keyboardState.refresh()
    self.keyboardState.isTranslationMode = SharedSettings().isTranslationMode
    self.updateKeyboardHeight(actionBarVisible: false)
    self.syncFullAccessIfChanged()
    self.wireInKeyboardSession()
    InKeyboardDictationSession.shared.prepare(
      view: self.view,
      toggleEnabled: SharedSettings().inKeyboardDictationEnabled,
      hasFullAccess: self.hasFullAccess,
      hasSharedChannel: self.keyboardState.hasSharedChannel,
    )
    self.showPendingInKeyboardOutcomeIfNeeded()
    if self.dictationOwner != .inKeyboard {
      // B2: while an in-keyboard session owns the UI, the app path's
      // ping/PingValidator must not fight it.
      self.pingMainAppForSessionStatus()
      self.pingValidator.startIfNeeded(for: self.keyboardState)
    }
    self.keyboardState.appearedAt = CFAbsoluteTimeGetCurrent()
    saveHostBundleId()
    self.keyboardState.syncOnboardingPractice(hostProcessID: self.hostProcess?.pid)
    self.hasDeferredAppearanceInsert = true
    self.fetchSupplementaryLexicon()
  }

  /// His contact names and iOS text-replacement shortcuts (1.28.0),
  /// fetched once per appearance. The system hands these to any
  /// keyboard, Full Access or not; they feed suggestions and shortcut
  /// expansion in the typing layout. Failure or an empty lexicon
  /// simply leaves the engine as it was.
  private func fetchSupplementaryLexicon() {
    self.requestSupplementaryLexicon { [weak self] lexicon in
      let entries = lexicon.entries.map {
        SupplementaryLexicon.Entry(userInput: $0.userInput, documentText: $0.documentText)
      }
      Task { @MainActor [weak self] in
        self?.keyboardState.suggestionEngine.supplementary =
          SupplementaryLexicon(entries: entries)
      }
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    Self.logFootprintIfMoved("kb hide")
    self.isKeyboardVisible = false
    if self.dictationOwner == .inKeyboard, InKeyboardDictationSession.shared.phase.isRecording {
      // Dismissal finishes like ✓ (B4); delivery verifies the field
      // and saves to history instead of inserting into a gone field.
      InKeyboardDictationSession.shared.finish(reason: .dismissal)
    }
    if !self.keyboardState.isRecording, !self.keyboardState.isProcessing {
      self.keyboardState.stopLevelPolling()
    }
  }

  /// The extension is being squeezed (1.26.0): record it with the footprint
  /// that provoked it, then shed every convenience cache before iOS
  /// decides to kill the keyboard and fall back to Apple's.
  override func didReceiveMemoryWarning() {
    super.didReceiveMemoryWarning()
    KeyboardTrace.add("kb MEMORY WARNING")
    Self.lastLoggedFootprintMB = ProcessFootprint.residentMB()
    self.keyboardState.shedCaches()
    // B6: shed the capture web view too when idle; a live dictation
    // is never killed for a memory warning.
    InKeyboardDictationSession.shared.handleMemoryWarning()
  }

  /// Appearance logging, throttled to material footprint moves (>= 5 MB)
  /// so the 40-line trace covers days of use, not one busy hour.
  private static var lastLoggedFootprintMB = 0

  private static func logFootprintIfMoved(_ event: String) {
    let footprint = ProcessFootprint.residentMB()
    guard abs(footprint - self.lastLoggedFootprintMB) >= 5 else { return }
    self.lastLoggedFootprintMB = footprint
    KeyboardTrace.add(event)
  }

  func insertTranscribedText() {
    // B2/B4: app-path text arriving mid-in-keyboard-session is
    // deferred until the session delivers, never inserted into the
    // recording panel's field from under it.
    guard self.dictationOwner != .inKeyboard else {
      self.hasDeferredAppearanceInsert = true
      return
    }
    let text = TranscriptionBridge.readTranscription()
    let _ = text?.isEmpty ?? true
    guard let text, !text.isEmpty else {
      DiagnosticLog.write("keyboard: NO TEXT available to insert")
      let settings = SharedSettings()
      settings.synchronize()
      if let outcome = settings.lastDictationOutcome {
        self.keyboardState.dictationOutcome = outcome
      }
      return
    }
    self.keyboardState.dictationOutcome = nil
    if !self.isPerformingHistoryNavigation {
      self.keyboardState.clearLLMHistory()
    }
    TranscriptionBridge.clearTranscription()

    DiagnosticLog.write("keyboard: inserting \(text.count) chars into textDocumentProxy")
    self.insertSpacedText(text)
    self.copyFinalTextToClipboardIfEnabled(text)
  }

  func copyFinalTextToClipboardIfEnabled(_ text: String) {
    guard SharedSettings().alsoCopyToClipboard else { return }
    UIPasteboard.general.string = text
  }

  func pingMainAppForSessionStatus() {
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestSessionStatus)
  }

  private static let staleFallbackTimeout: TimeInterval = 5
  private static let heartbeatStaleThreshold: TimeInterval = 1.5
  private static var lastDictationRequestAt: CFAbsoluteTime = 0

  private static var transcriptionObserver: DarwinNotificationObserver?
  private static var dictationStartedObserver: DarwinNotificationObserver?
  private static var dictationStoppedObserver: DarwinNotificationObserver?
  private static var sessionStartedObserver: DarwinNotificationObserver?
  private static var sessionEndedObserver: DarwinNotificationObserver?
  private static var modelLoadingFailedObserver: DarwinNotificationObserver?

  private var heightConstraint: NSLayoutConstraint?
  private var hostingHeightConstraint: NSLayoutConstraint?
  private var actionBarVisible = false
  private var statusStripHeight: CGFloat = 0

  private var hostingController: UIHostingController<KeyboardView>?
  private var staleFallbackTimer: Timer?
  private var lastSyncedFullAccess = false
  private var hasPerformedInitialFullAccessSync = false
  private var hasDeferredAppearanceInsert = false
  private let pingValidator = PingValidator()

  private func syncFullAccessIfChanged() {
    let current = self.hasFullAccess
    self.keyboardState.hasFullAccess = current
    guard !self.hasPerformedInitialFullAccessSync || current != self.lastSyncedFullAccess else { return }
    self.hasPerformedInitialFullAccessSync = true
    self.lastSyncedFullAccess = current
    let settings = SharedSettings()
    settings.hasFullAccess = current
    settings.synchronize()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.fullAccessChanged)
  }

  private func setupTranscriptionObserver() {
    Self.transcriptionObserver?.stopObserving()
    Self.transcriptionObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.transcriptionReady
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else {
          return
        }
        guard vc.dictationOwner != .inKeyboard else {
          vc.hasDeferredAppearanceInsert = true
          return
        }
        let _ = vc.keyboardState.isRecording
        let _ = vc.keyboardState.isProcessing
        vc.cancelProcessingTimeout()
        vc.insertTranscribedText()
        vc.finalizeProcessingPipeline()
        vc.dictationOwner = .none
      }
    }
  }

  private func setupForegroundObserver() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(self.hostDidEnterForeground),
      name: UIApplication.willEnterForegroundNotification,
      object: nil,
    )
  }

  @objc
  private func hostDidEnterForeground() {
    self.syncFullAccessIfChanged()
    self.adoptInKeyboardSessionIfActive()
    self.keyboardState.refresh()
    self.keyboardState.syncOnboardingPractice(hostProcessID: self.hostProcess?.pid)
    if self.dictationOwner != .inKeyboard {
      self.pingMainAppForSessionStatus()
      self.pingValidator.startIfNeeded(for: self.keyboardState)
    }
    self.keyboardState.appearedAt = CFAbsoluteTimeGetCurrent()
    self.insertTranscribedText()
  }

  private func setupSessionObservers() {
    Self.dictationStartedObserver?.stopObserving()
    Self.dictationStoppedObserver?.stopObserving()
    Self.dictationStartedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.dictationStarted
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else {
          return
        }
        guard vc.dictationOwner != .inKeyboard else { return }
        vc.staleFallbackTimer?.invalidate()
        vc.staleFallbackTimer = nil
        vc.pingValidator.cancel()
        vc.cancelProcessingTimeout()
        vc.keyboardState.isProcessing = false
        vc.keyboardState.isRecording = true
        if !vc.isPerformingHistoryNavigation {
          vc.keyboardState.clearLLMHistory()
        }
        vc.keyboardState.isSessionActive = true
        vc.keyboardState.startLevelPolling()
      }
    }

    Self.dictationStoppedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.dictationStopped
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else {
          return
        }
        guard vc.dictationOwner != .inKeyboard else {
          vc.hasDeferredAppearanceInsert = true
          return
        }
        vc.cancelProcessingTimeout()
        vc.keyboardState.stopLevelPolling()
        vc.keyboardState.isRecording = false
        vc.keyboardState.syncModelLoading()
        vc.insertTranscribedText()
        vc.finalizeProcessingPipeline()
        vc.dictationOwner = .none
      }
    }

    self.setupSessionLifecycleObservers()
    self.setupModelLoadingObservers()
  }

  private func finalizeProcessingPipeline() {
    self.keyboardState.isProcessing = false
  }

  private func deleteAllText() {
    while textDocumentProxy.hasText {
      textDocumentProxy.deleteBackward()
    }
    if !self.isPerformingHistoryNavigation {
      self.keyboardState.clearLLMHistory()
    }
  }

  private func startDictationViaDarwin() {
    let processing = self.keyboardState.isProcessing
    let recording = self.keyboardState.isRecording
    let _ = self.keyboardState.isSessionActive
    let now = CFAbsoluteTimeGetCurrent()
    if now - Self.lastDictationRequestAt < 2.5, !recording {
      DictationTrace.add("kb: ignoring repeated mic tap")
      return
    }
    Self.lastDictationRequestAt = now

    guard !processing, !recording else {
      return
    }
    saveHostBundleId()
    let settings = SharedSettings()
    settings.synchronize()

    let heartbeatAge = CFAbsoluteTimeGetCurrent() - settings.mainAppHeartbeat
    DictationTrace.add("kb: mic tapped, heartbeatAge=\(Int(heartbeatAge))s variant=\(settings.selectedVariant.rawValue)")
    if heartbeatAge > Self.heartbeatStaleThreshold {
      DictationTrace.add("kb: heartbeat stale (\(Int(heartbeatAge))s), reopening app")
      self.openDictateDeepLinkFallback(reason: "heartbeat stale (\(heartbeatAge)s)")
      return
    }

    settings.dictationSessionToken = UUID().uuidString
    settings.synchronize()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestStartDictation)

    self.staleFallbackTimer?.invalidate()
    self.staleFallbackTimer = Timer.scheduledTimer(
      withTimeInterval: Self.staleFallbackTimeout,
      repeats: false,
    ) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self else { return }
        let sessionActive = self.keyboardState.isSessionActive
        let isRec = self.keyboardState.isRecording
        self.openDictateDeepLinkFallback(
          reason: "stale fallback fired (no response in \(Self.staleFallbackTimeout)s, session=\(sessionActive) rec=\(isRec))"
        )
      }
    }
  }

  private func openDictateDeepLinkFallback(reason: String) {
    DictationTrace.add("kb: reopening app, \(reason)")
    let settings = SharedSettings()
    settings.isSessionActive = false
    settings.keyboardRequestedDictationAt = CFAbsoluteTimeGetCurrent()
    settings.keyboardRequestedDictation = true
    settings.dictationSessionToken = UUID().uuidString
    settings.synchronize()
    self.keyboardState.isSessionActive = false
    self.keyboardState.isProcessing = false
    guard let url = DeepLink.dictateURL else { return }
    if let openAction = self.keyboardState.openURLAction {
      openAction(url)
    } else {
      self.openURL(url)
    }
  }

}

extension KeyboardViewController {

  func stopDictationViaDarwin() {
    let _ = self.keyboardState.isRecording
    let _ = self.keyboardState.isSessionActive
    self.saveHostBundleId()
    self.keyboardState.isProcessing = true
    self.keyboardState.syncModelLoading()
    self.keyboardState.stopLevelPolling()
    let _ = self.keyboardState.isModelLoading
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestStopDictation)
    self.startProcessingTimeout()
  }

  /// The recording panel's Cancel: same stop request, but flagged so the app drops the
  /// recording untranscribed instead of inserting its text.
  func cancelDictationViaDarwin() {
    self.saveHostBundleId()
    let settings = SharedSettings()
    settings.dictationDiscardRequested = true
    settings.synchronize()
    self.keyboardState.isProcessing = true
    self.keyboardState.stopLevelPolling()
    TranscriptionBridge.postDarwinNotification(DarwinNotificationName.requestStopDictation)
    self.startProcessingTimeout()
  }

  private func setupSessionLifecycleObservers() {
    Self.sessionStartedObserver?.stopObserving()
    Self.sessionEndedObserver?.stopObserving()
    Self.sessionStartedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.sessionStarted
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        guard vc.dictationOwner != .inKeyboard else { return }
        let _ = vc.keyboardState.isSessionActive
        let isProc = vc.keyboardState.isProcessing
        vc.pingValidator.cancel()
        vc.keyboardState.isSessionActive = true
        if isProc {
          vc.receivedPingDuringProcessing = true
        } else {
          vc.cancelProcessingTimeout()
        }
      }
    }

    Self.sessionEndedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.sessionEnded
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        guard vc.dictationOwner != .inKeyboard else { return }
        let _ = vc.keyboardState.isSessionActive
        vc.cancelProcessingTimeout()
        vc.keyboardState.stopLevelPolling()
        vc.keyboardState.isSessionActive = false
        vc.keyboardState.isRecording = false
        vc.keyboardState.isProcessing = false
        vc.dictationOwner = .none
      }
    }
  }

  private func setupModelLoadingObservers() {
    Self.modelLoadingFailedObserver?.stopObserving()
    Self.modelLoadingFailedObserver = TranscriptionBridge.observeDarwinNotification(
      DarwinNotificationName.modelLoadingFailed
    ) {
      DispatchQueue.main.async {
        guard let vc = Self.activeInstance else { return }
        guard vc.dictationOwner != .inKeyboard else { return }
        vc.resetProcessingState()
      }
    }
  }
}

extension KeyboardViewController {

  func updateKeyboardHeight(actionBarVisible: Bool) {
    self.actionBarVisible = actionBarVisible
    self.applyKeyboardHeight()
  }

  func updateStatusStripHeight(_ height: CGFloat) {
    let rounded = height.rounded(.up)
    guard self.statusStripHeight != rounded else { return }
    self.statusStripHeight = rounded
    self.applyKeyboardHeight()
  }

  func setupKeyboardView() {
    let proxy = self.makeKeyboardProxy()
    let keyboardView = KeyboardView(proxy: proxy, keyboardState: self.keyboardState)
    let hosting = UIHostingController(rootView: keyboardView)
    hosting.safeAreaRegions = []
    hosting.view.backgroundColor = .clear
    hosting.view.translatesAutoresizingMaskIntoConstraints = false

    self.addChild(hosting)
    self.view.addSubview(hosting.view)
    hosting.didMove(toParent: self)

    let kind = self.keyboardState.keyboardKind
    let initialHeight = KeyboardMetrics.totalHeight(actionBarVisible: false, kind: kind)
    let hostingHeight = hosting.view.heightAnchor.constraint(equalToConstant: initialHeight)
    NSLayoutConstraint.activate([
      hosting.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
      hosting.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
      hosting.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),
      hostingHeight,
    ])
    self.hostingHeightConstraint = hostingHeight

    self.hostingController = hosting
  }

  private func applyKeyboardHeight() {
    guard let hc = self.heightConstraint else { return }
    let base = KeyboardMetrics.totalHeight(
      actionBarVisible: self.actionBarVisible,
      kind: self.keyboardState.keyboardKind,
    )
    let target = base + self.statusStripHeight
    guard hc.constant != target else { return }
    hc.constant = target
    self.hostingHeightConstraint?.constant = target
    UIView.performWithoutAnimation {
      self.view.layoutIfNeeded()
      self.view.superview?.layoutIfNeeded()
    }
  }

  private func makeKeyboardProxy() -> KeyboardProxy {
    KeyboardProxy(
      insertText: { [weak self] text in
        self?.previousSpaceTap = nil
        self?.textDocumentProxy.insertText(text)
      },
      insertSpace: { [weak self] in
        self?.insertSpace()
      },
      deleteBackward: { [weak self] in
        self?.previousSpaceTap = nil
        self?.textDocumentProxy.deleteBackward()
      },
      deleteAll: { [weak self] in
        self?.previousSpaceTap = nil
        self?.deleteAllText()
      },
      deletePreviousWord: { [weak self] in
        guard let self else { return }
        self.previousSpaceTap = nil
        let context = self.textDocumentProxy.documentContextBeforeInput ?? ""
        let count = DeleteRepeat.wordDeletionCount(beforeInput: context)
        for _ in 0..<count {
          self.textDocumentProxy.deleteBackward()
        }
      },
      textBeforeInput: { [weak self] in
        self?.textDocumentProxy.documentContextBeforeInput
      },
      replaceTextBeforeInput: { [weak self] count, text in
        guard let self else { return }
        self.previousSpaceTap = nil
        for _ in 0..<count {
          self.textDocumentProxy.deleteBackward()
        }
        self.textDocumentProxy.insertText(text)
      },
      autocorrectSuppressed: { [weak self] in
        guard let self else { return true }
        let proxy = self.textDocumentProxy
        if proxy.keyboardType == .emailAddress || proxy.keyboardType == .URL {
          return true
        }
        let contentType = proxy.textContentType
        return contentType == .password || contentType == .newPassword || contentType == .oneTimeCode
      },
      capitalizationMode: { [weak self] in
        switch self?.textDocumentProxy.autocapitalizationType {
        case .none: .none
        case .words: .words
        case .allCharacters: .allCharacters
        case .sentences, nil: .sentences
        @unknown default: .sentences
        }
      },
      advanceToNextInputMode: { [weak self] in
        self?.advanceToNextInputMode()
      },
      openURL: { [weak self] url in
        self?.openURL(url)
      },
      startDictation: { [weak self] in
        self?.startDictation()
      },
      stopDictation: { [weak self] in
        self?.stopDictation()
      },
      cancelDictation: { [weak self] in
        self?.cancelDictation()
      },
      resolveHost: { [weak self] in
        self?.saveHostBundleId()
      },
      adjustTextPosition: { [weak self] offset in
        self?.previousSpaceTap = nil
        self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
      },
      setActionBarVisible: { [weak self] visible in
        self?.updateKeyboardHeight(actionBarVisible: visible)
      },
      setStatusStripHeight: { [weak self] height in
        self?.updateStatusStripHeight(height)
      },
      keyboardSizeChanged: { [weak self] in
        self?.applyKeyboardHeight()
      },
    )
  }
}

extension KeyboardViewController {

  override func textDidChange(_ textInput: (any UITextInput)?) {
    super.textDidChange(textInput)
    self.syncInputModeSwitchKey()
    self.insertDeferredAppearanceText()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.insertDeferredAppearanceText()
  }

  private func syncInputModeSwitchKey() {
    let needsKey = self.needsInputModeSwitchKey
    guard needsKey != self.keyboardState.needsInputModeSwitchKey else { return }
    self.keyboardState.needsInputModeSwitchKey = needsKey
    SharedSettings().needsInputModeSwitchKey = needsKey
  }

  private func insertDeferredAppearanceText() {
    guard self.hasDeferredAppearanceInsert else { return }
    guard self.dictationOwner != .inKeyboard else { return }
    self.hasDeferredAppearanceInsert = false
    self.insertTranscribedText()
  }
}

// MARK: - In-keyboard dictation experiment (1.29.0)

extension KeyboardViewController {

  /// A second view controller (host switch) adopts a live in-keyboard
  /// session instead of orphaning it (M6): panel state syncs from the
  /// phase machine, and the B4 field binding still decides delivery.
  func adoptInKeyboardSessionIfActive() {
    let session = InKeyboardDictationSession.shared
    guard session.phase.isActive else { return }
    self.dictationOwner = .inKeyboard
    self.keyboardState.dictationOwnedLocally = true
    self.keyboardState.isRecording = session.phase.isRecording
    self.keyboardState.isProcessing = session.phase.isProcessing
    self.wireInKeyboardSession()
  }

  func wireInKeyboardSession() {
    let session = InKeyboardDictationSession.shared
    session.onPhaseChange = { [weak self] phase in
      guard let self, self.dictationOwner == .inKeyboard else { return }
      self.keyboardState.isRecording = phase.isRecording
      self.keyboardState.isProcessing = phase.isProcessing
    }
    session.onLevel = { [weak self] level in
      guard let self, self.dictationOwner == .inKeyboard else { return }
      self.keyboardState.audioLevel = level
    }
    session.onDelivery = { [weak self] delivery in
      self?.handleInKeyboardDelivery(delivery)
    }
    session.onStartFailed = { [weak self] micPermissionNeeded in
      guard let self else { return }
      self.endInKeyboardOwnership()
      self.keyboardState.dictationOutcome =
        micPermissionNeeded ? .inKeyboardMicPermissionNeeded : .inKeyboardCaptureFailed
      self.insertDeferredAppearanceText()
    }
    session.onFallbackToAppPath = { [weak self] in
      guard let self else { return }
      self.endInKeyboardOwnership()
      self.dictationOwner = .app
      self.startDictationViaAppLadder()
    }
    session.onCrashLatchDetected = { [weak self] in
      let settings = SharedSettings()
      settings.inKeyboardPendingOutcome = .inKeyboardCrashLatched
      settings.synchronize()
      self?.showPendingInKeyboardOutcomeIfNeeded()
    }
  }

  func showPendingInKeyboardOutcomeIfNeeded() {
    guard self.dictationOwner != .inKeyboard else { return }
    let settings = SharedSettings()
    guard settings.inKeyboardDictationEnabled else { return }
    guard let pending = settings.inKeyboardPendingOutcome else { return }
    settings.inKeyboardPendingOutcome = nil
    settings.synchronize()
    self.keyboardState.dictationOutcome = pending
  }

  private func endInKeyboardOwnership() {
    self.dictationOwner = .none
    self.inKeyboardField = nil
    self.keyboardState.dictationOwnedLocally = false
    self.keyboardState.isRecording = false
    self.keyboardState.isProcessing = false
    self.keyboardState.audioLevel = 0
  }

  private var isSecureField: Bool {
    let contentType = self.textDocumentProxy.textContentType
    return contentType == .password || contentType == .newPassword
      || contentType == .oneTimeCode
  }

  /// Mic tap routing. Availability decides a new start only (B1);
  /// stop/cancel below route by ownership.
  func startDictation() {
    guard self.dictationOwner != .inKeyboard else { return }
    guard !InKeyboardDictationSession.shared.phase.isActive else { return }
    guard !self.keyboardState.isRecording, !self.keyboardState.isProcessing else { return }
    let settings = SharedSettings()
    let session = InKeyboardDictationSession.shared
    let route = InKeyboardRouter.route(
      session.routeInputs(
        toggleEnabled: settings.inKeyboardDictationEnabled,
        hasFullAccess: self.hasFullAccess,
        hasSharedChannel: self.keyboardState.hasSharedChannel,
        appSessionActive: settings.isSessionActive,
        heartbeatAge: CFAbsoluteTimeGetCurrent() - settings.mainAppHeartbeat,
        secureField: self.isSecureField,
      )
    )
    switch route {
    case .inKeyboard:
      self.saveHostBundleId()
      self.inKeyboardField = (
        documentID: self.textDocumentProxy.documentIdentifier,
        host: SharedSettings().hostBundleId,
      )
      self.dictationOwner = .inKeyboard
      self.keyboardState.dictationOwnedLocally = true
      self.keyboardState.isModelLoading = false
      self.keyboardState.dictationOutcome = nil
      self.keyboardState.stopLevelPolling()
      self.pingValidator.cancel()
      self.wireInKeyboardSession()
      session.prepare(
        view: self.view,
        toggleEnabled: true,
        hasFullAccess: self.hasFullAccess,
        hasSharedChannel: self.keyboardState.hasSharedChannel,
      )
      if !session.start(
        fieldDocumentID: self.inKeyboardField?.documentID,
        fieldHost: self.inKeyboardField?.host,
      ) {
        self.endInKeyboardOwnership()
      }
    case .appPath(let reason):
      if settings.inKeyboardDictationEnabled, reason != Self.lastInKeyboardFallbackReason {
        Self.lastInKeyboardFallbackReason = reason
        KeyboardTrace.add("ikd fallback \(reason)")
      }
      self.dictationOwner = .app
      self.startDictationViaAppLadder()
    case .blocked:
      // B5: blocker states keep today's behaviour. The shared-channel
      // notice is normally shown by the mic button before this point;
      // the Full Access blocker replaces the keyboard entirely.
      if !self.keyboardState.hasSharedChannel {
        self.keyboardState.showSharedChannelNotice = true
      }
    }
  }

  /// The existing app-switch ladder, exactly as the mic button ran it
  /// before 1.29.0: live session + model → Darwin request; otherwise
  /// open the app via the dictate deep link.
  func startDictationViaAppLadder() {
    if self.keyboardState.isSessionActive, SharedSettings().modelLoaded {
      self.startDictationViaDarwin()
    } else if let url = DeepLink.dictateURL {
      let settings = SharedSettings()
      if OperatingSystem.isHostBundleIdBroken {
        self.saveHostBundleId()
      }
      settings.keyboardRequestedDictationAt = CFAbsoluteTimeGetCurrent()
      settings.keyboardRequestedDictation = true
      settings.dictationSessionToken = UUID().uuidString
      settings.synchronize()
      if let openAction = self.keyboardState.openURLAction {
        openAction(url)
      } else {
        self.openURL(url)
      }
    }
  }

  func stopDictation() {
    if self.dictationOwner == .inKeyboard || InKeyboardDictationSession.shared.phase.isActive {
      self.adoptInKeyboardSessionIfActive()
      InKeyboardDictationSession.shared.finish(reason: .userStop)
    } else {
      self.stopDictationViaDarwin()
    }
  }

  func cancelDictation() {
    if self.dictationOwner == .inKeyboard || InKeyboardDictationSession.shared.phase.isActive {
      self.adoptInKeyboardSessionIfActive()
      InKeyboardDictationSession.shared.cancel()
      // Cancel during finishing is ignored by the machine; ownership
      // ends only when the session actually returned to idle.
      if InKeyboardDictationSession.shared.phase == .idle {
        self.endInKeyboardOwnership()
        self.insertDeferredAppearanceText()
      }
    } else {
      self.cancelDictationViaDarwin()
    }
  }

  /// Final text delivery (B4/M2): identical pipeline to the app path,
  /// history saved text-only for parity, insert only into the exact
  /// field the dictation started in — otherwise history + an honest
  /// message, never the bridge stash and never the new field.
  func handleInKeyboardDelivery(_ delivery: InKeyboardDictationSession.Delivery) {
    let field: (documentID: UUID, host: String?)? = delivery.fieldDocumentID.map {
      (documentID: $0, host: delivery.fieldHost)
    }
    let wasVisible = self.isKeyboardVisible
    self.endInKeyboardOwnership()

    guard !delivery.text.isEmpty else {
      self.keyboardState.dictationOutcome =
        delivery.reason == .interruption || delivery.reason == .errorCap
        ? .inKeyboardInterruptedEmpty
        : .noSpeech
      self.insertDeferredAppearanceText()
      return
    }

    let settings = SharedSettings()
    let style = AppStyleStore().resolvedStyle(
      hostBundleId: field?.host ?? settings.hostBundleId,
      defaultStyle: settings.defaultWritingStyle,
    )
    let finalText = DictationFinalTextPipeline.process(
      delivery.text,
      style: style,
      cleanupOptions: settings.dictationCleanupOptions,
      snippets: settings.snippets,
    )
    guard !finalText.isEmpty else {
      self.keyboardState.dictationOutcome = .noSpeech
      self.insertDeferredAppearanceText()
      return
    }
    settings.chargeFreeWords(finalText.split(whereSeparator: { $0.isWhitespace }).count)

    let saved = HistoryStore.shared.saveRecord(
      HistoryRecord(
        id: UUID(),
        date: Date(),
        duration: delivery.duration,
        transcription: finalText,
        audioFileName: "",
        waveformSamples: [],
      )
    )
    if saved {
      HistoryStore.shared.applyRetentionPolicy()
    }

    let currentHost = settings.hostBundleId
    let fieldMatches =
      wasVisible
      && field != nil
      && self.textDocumentProxy.documentIdentifier == field?.documentID
      && (field?.host == nil || currentHost == nil || field?.host == currentHost)

    if fieldMatches {
      self.keyboardState.dictationOutcome = nil
      if !self.isPerformingHistoryNavigation {
        self.keyboardState.clearLLMHistory()
      }
      self.insertSpacedText(finalText)
      self.copyFinalTextToClipboardIfEnabled(finalText)
      switch delivery.reason {
      case .autoStop:
        self.keyboardState.dictationOutcome = .inKeyboardAutoStopped
      case .interruption, .errorCap:
        self.keyboardState.dictationOutcome = .inKeyboardInterruptedInserted
      case .userStop, .dismissal:
        break
      }
    } else {
      let outcome: DictationOutcome =
        saved ? .inKeyboardFieldChangedSaved : .inKeyboardFieldChangedNotSaved
      if wasVisible {
        self.keyboardState.dictationOutcome = outcome
      } else {
        settings.inKeyboardPendingOutcome = outcome
        settings.synchronize()
      }
      KeyboardTrace.add("ikd fieldChanged saved=\(saved) chars=\(finalText.count)")
    }
    self.insertDeferredAppearanceText()
  }
}
