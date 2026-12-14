// Adapted from stephancill/ios-keyboard-dictation and
// Muesli-HQ/muesli-ios (both MIT; see ios-keyboard-dictation-LICENSE.txt
// in this folder), with BolaBoard's drain ack, actual-rate handling and
// scoped permission grant from INKEYBOARD_DICTATION_SPEC.md (M3, minors).

import UIKit
import WebKit

/// Captures microphone audio from inside the keyboard extension by
/// running `getUserMedia` in a hidden `WKWebView` (1.29.0 experiment,
/// toggle «الإملاء من جوه الكيبورد», default off).
///
/// A keyboard extension has no native microphone access; WebKit
/// captures in its own WebContent/GPU processes, so the keyboard only
/// receives mono Int16 PCM over a script message handler. The web view
/// is created lazily on first attach — with the toggle off this class
/// is never instantiated and no web view ever exists.
@MainActor
final class WebAudioCapture: NSObject {

  /// Decoded page messages (ready/started/audio/drained/failed/
  /// interrupted), already validated by `CaptureMessageDecoder`.
  var onMessage: ((CaptureMessage) -> Void)?
  /// The WebContent process died; the session owns the reload budget.
  var onWebContentTerminated: (() -> Void)?

  private(set) var isReady = false
  private(set) var isAttached = false
  var isCapturing: Bool {
    self.activeAttemptID != nil
  }

  static let captureHost = "bolaboard-keyboard-capture.invalid"
  private static let baseURL = URL(string: "https://\(captureHost)/")
  private static let startupTimeout: Duration = .seconds(5)

  private var webView: WKWebView?
  private var activeAttemptID: String?
  private var heartbeat: Timer?
  private var startupTimeoutTask: Task<Void, Never>?

  /// Attach-once semantics (M9): idempotent across appearances and
  /// view controllers; re-parents the existing web view instead of
  /// creating a second one. The view must stay in the keyboard's
  /// window — WebKit throttles detached web views and capture never
  /// starts.
  func attach(to view: UIView) {
    let webView = self.webView ?? self.makeWebView()
    self.webView = webView
    if webView.superview !== view {
      webView.removeFromSuperview()
      view.addSubview(webView)
      view.sendSubviewToBack(webView)
    }
    guard !self.isAttached else { return }
    self.isAttached = true
    // An https base URL gives the page the secure context
    // getUserMedia requires. Nothing is ever loaded from the network:
    // the host is `.invalid` and navigation is denied (see delegate).
    webView.loadHTMLString(Self.page, baseURL: Self.baseURL)
  }

  /// Reload the page after WebContent termination. The session calls
  /// this under its reload budget/backoff (B6), never in a loop here.
  func reload() {
    guard self.isAttached, let webView = self.webView else { return }
    self.isReady = false
    webView.loadHTMLString(Self.page, baseURL: Self.baseURL)
  }

  func tearDown() {
    if let attemptID = self.activeAttemptID {
      self.stop(attemptID: attemptID, drain: false)
    }
    self.webView?.stopLoading()
    self.webView?.configuration.userContentController
      .removeScriptMessageHandler(forName: "capture")
    self.webView?.removeFromSuperview()
    self.webView = nil
    self.isAttached = false
    self.isReady = false
  }

  /// Begin capture for one attempt. The caller (session) owns the
  /// attempt ID; stale messages for other attempts are dropped here
  /// and again in the session.
  @discardableResult
  func start(attemptID: String) -> Bool {
    guard self.isReady, self.activeAttemptID == nil, let webView = self.webView else {
      return false
    }
    self.activeAttemptID = attemptID
    self.heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.activeAttemptID == attemptID else { return }
        self.webView?.evaluateJavaScript(
          "captureHeartbeat('\(attemptID)')",
          completionHandler: nil,
        )
      }
    }
    self.startupTimeoutTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: Self.startupTimeout)
      guard !Task.isCancelled else { return }
      self?.failStart(attemptID: attemptID, reason: "start timed out")
    }
    webView.evaluateJavaScript("startCapture('\(attemptID)'); 0") { [weak self] _, error in
      guard let error else { return }
      Task { @MainActor in
        self?.failStart(attemptID: attemptID, reason: "start failed: \(error.localizedDescription)")
      }
    }
    return true
  }

  /// Stop capture. With `drain`, JS posts any final chunk then a
  /// `drained` ack before releasing the mic, so the tail word is not
  /// clipped before `endAudio()` (M3); the attempt stays active until
  /// the ack (or the session's bounded wait calls `forceClear`).
  /// Without drain (✗), the mic stops immediately.
  func stop(attemptID: String, drain: Bool) {
    guard self.activeAttemptID == attemptID else { return }
    self.clearStartupTimeout()
    self.webView?.evaluateJavaScript(
      "stopCapture('\(attemptID)', \(drain ? "true" : "false")); 0",
      completionHandler: nil,
    )
    if !drain {
      self.clearActiveAttempt()
    }
  }

  /// The drain ack never came within the session's bound: forget the
  /// attempt so late chunks are dropped as stale.
  func forceClear(attemptID: String) {
    guard self.activeAttemptID == attemptID else { return }
    self.clearStartupTimeout()
    self.clearActiveAttempt()
  }

  private func makeWebView() -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    configuration.websiteDataStore = .nonPersistent()
    configuration.userContentController.add(WeakCaptureMessageHandler(self), name: "capture")
    let webView = WKWebView(
      frame: CGRect(x: 0, y: 0, width: 1, height: 1),
      configuration: configuration,
    )
    webView.uiDelegate = self
    webView.navigationDelegate = self
    webView.alpha = 0.01
    webView.isOpaque = false
    webView.isUserInteractionEnabled = false
    webView.accessibilityElementsHidden = true
    return webView
  }

  private func failStart(attemptID: String, reason: String) {
    guard self.activeAttemptID == attemptID else { return }
    self.clearStartupTimeout()
    self.webView?.evaluateJavaScript(
      "stopCapture('\(attemptID)', false); 0",
      completionHandler: nil,
    )
    self.clearActiveAttempt()
    self.onMessage?(.failed(attempt: attemptID, reason: reason))
  }

  private func clearActiveAttempt() {
    self.activeAttemptID = nil
    self.heartbeat?.invalidate()
    self.heartbeat = nil
  }

  private func clearStartupTimeout() {
    self.startupTimeoutTask?.cancel()
    self.startupTimeoutTask = nil
  }

  fileprivate func handle(_ body: Any) {
    guard let message = body as? [String: Any] else { return }
    guard
      let decoded = CaptureMessageDecoder.decode(
        type: message["type"] as? String,
        attemptID: message["attemptID"] as? String,
        dataBase64: message["data"] as? String,
        rms: (message["rms"] as? NSNumber)?.doubleValue,
        reason: message["reason"] as? String,
        contextRate: (message["sampleRate"] as? NSNumber)?.doubleValue,
        trackRate: (message["trackSampleRate"] as? NSNumber)?.doubleValue,
        channelCount: (message["channelCount"] as? NSNumber)?.intValue,
      )
    else { return }

    switch decoded {
    case .ready:
      guard self.isAttached else { return }
      self.isReady = true
      self.onMessage?(decoded)
    case .started(let attempt, _, _, _):
      guard self.activeAttemptID == attempt else { return }
      self.clearStartupTimeout()
      self.onMessage?(decoded)
    case .audio(let attempt, _, _), .drained(let attempt):
      guard self.activeAttemptID == attempt else { return }
      self.onMessage?(decoded)
      if case .drained = decoded {
        self.clearActiveAttempt()
      }
    case .failed(let attempt, _), .interrupted(let attempt, _):
      guard self.activeAttemptID == attempt else { return }
      self.clearStartupTimeout()
      self.clearActiveAttempt()
      self.onMessage?(decoded)
    }
  }

  // The page. The downsampler is a pure function mirrored in Shared
  // (`BoxAverageDownsampler`) and checked by
  // scripts/test-inkeyboard-js.js; keep the math identical.
  private static let page = """
    <!doctype html><html><body><script>
    'use strict';
    const createDownsampler = contextRate => {
      const targetRate = Math.min(16000, contextRate);
      const step = contextRate / targetRate;
      let position = 0, sum = 0, count = 0;
      return {
        targetRate,
        process(input) {
          const output = new Int16Array(Math.ceil(input.length / step) + 1);
          let written = 0;
          for (const sample of input) {
            sum += sample; count += 1; position += 1;
            if (position >= step) {
              position -= step;
              output[written++] = Math.max(-1, Math.min(1, sum / count)) * 32767;
              sum = 0; count = 0;
            }
          }
          return output.subarray(0, written);
        },
        rms(input) {
          if (!input.length) return 0;
          let energy = 0;
          for (const sample of input) energy += sample * sample;
          return Math.sqrt(energy / input.length);
        },
      };
    };
    const encodePCM = samples => {
      const bytes = new Uint8Array(samples.buffer, samples.byteOffset, samples.length * 2);
      let binary = '';
      for (let i = 0; i < bytes.length; i += 0x8000) {
        binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      }
      return btoa(binary);
    };
    if (typeof module !== 'undefined' && module.exports) {
      module.exports = { createDownsampler, encodePCM };
    }
    if (typeof window !== 'undefined' && window.webkit?.messageHandlers?.capture) {
      const post = message => window.webkit.messageHandlers.capture.postMessage(message);
      let activeCapture;
      window.captureHeartbeat = attemptID => {
        if (activeCapture?.attemptID === attemptID) {
          activeCapture.lastHeartbeat = performance.now();
        }
      };
      window.stopCapture = (attemptID, drain) => {
        if (activeCapture?.attemptID === attemptID) activeCapture.stop(drain);
      };
      window.startCapture = async attemptID => {
        activeCapture?.stop(false);
        let stopping = false, drainRequested = false, drainTimer;
        let stream, context, source, processor, sink;
        const audioSession = navigator.audioSession;
        const previousType = audioSession?.type ?? 'auto';
        const cleanup = ackDrain => {
          if (stopping) return;
          stopping = true;
          activeCapture = undefined;
          clearInterval(watchdog);
          clearTimeout(drainTimer);
          window.removeEventListener('pagehide', onPageHide);
          document.removeEventListener('visibilitychange', onVisibility);
          if (processor) { processor.onaudioprocess = null; processor.disconnect(); }
          source?.disconnect();
          sink?.disconnect();
          stream?.getTracks().forEach(track => track.stop());
          context?.close().catch(() => {});
          if (audioSession) {
            audioSession.onstatechange = null;
            try { audioSession.type = previousType; } catch (_) {}
          }
          if (ackDrain) post({ type: 'drained', attemptID });
        };
        const interrupted = reason => {
          if (!stopping) { cleanup(false); post({ type: 'interrupted', attemptID, reason }); }
        };
        const onPageHide = () => interrupted('pagehide');
        const onVisibility = () => {
          if (document.visibilityState === 'hidden') interrupted('hidden');
        };
        const capture = {
          attemptID,
          lastHeartbeat: performance.now(),
          stop(drain) {
            if (stopping) return;
            if (!drain) { cleanup(false); return; }
            // Drain: let one more audio callback post its chunk, then
            // ack. The timer bounds the wait if no callback comes.
            drainRequested = true;
            drainTimer = setTimeout(() => cleanup(true), 250);
          },
        };
        activeCapture = capture;
        window.addEventListener('pagehide', onPageHide);
        document.addEventListener('visibilitychange', onVisibility);
        // Dead-man's switch, startup included: if the keyboard process
        // stops pinging, the page releases the mic itself. This is a
        // device-verify claim, not a guarantee (spec M6).
        const watchdog = setInterval(() => {
          if (performance.now() - capture.lastHeartbeat > 3000) {
            interrupted('native-heartbeat-expired');
          }
        }, 500);
        try {
          try { if (audioSession) audioSession.type = 'play-and-record'; } catch (_) {}
          stream = await navigator.mediaDevices.getUserMedia({
            audio: {
              echoCancellation: true,
              noiseSuppression: true,
              autoGainControl: true,
              channelCount: { ideal: 1 },
            },
          });
          // ✗ during startup: never let the mic turn on for a dead
          // attempt — stop the tracks the moment they arrive.
          if (stopping) { stream.getTracks().forEach(track => track.stop()); return; }
          const track = stream.getAudioTracks()[0];
          const settings = track?.getSettings?.() ?? {};
          track.onended = () => interrupted('track-ended');
          // Defer the AudioContext until capture: creating one can
          // take audio focus / change the Bluetooth route.
          context = new AudioContext({ latencyHint: 'interactive' });
          await context.resume();
          if (stopping) { cleanup(false); return; }
          const downsampler = createDownsampler(context.sampleRate);
          // Started goes out before the processor is connected, so
          // native knows the actual rate before the first chunk (M3).
          post({
            type: 'started',
            attemptID,
            sampleRate: context.sampleRate,
            targetRate: downsampler.targetRate,
            trackSampleRate: settings.sampleRate ?? null,
            channelCount: settings.channelCount ?? null,
          });
          processor = context.createScriptProcessor(4096, 1, 1);
          sink = context.createGain();
          sink.gain.value = 0;
          processor.connect(sink);
          sink.connect(context.destination);
          source = context.createMediaStreamSource(stream);
          source.connect(processor);
          context.onstatechange = () => {
            if (context.state !== 'running') interrupted('context-' + context.state);
          };
          if (audioSession) {
            audioSession.onstatechange = () => {
              if (audioSession.state === 'interrupted') {
                interrupted('audio-session-interrupted');
              }
            };
          }
          processor.onaudioprocess = event => {
            const input = event.inputBuffer.getChannelData(0);
            const output = downsampler.process(input);
            if (output.length > 0) {
              post({
                type: 'audio',
                attemptID,
                data: encodePCM(output),
                rms: downsampler.rms(input),
              });
            }
            if (drainRequested) cleanup(true);
          };
        } catch (error) {
          if (stopping) return;
          cleanup(false);
          post({
            type: 'failed',
            attemptID,
            reason: (error?.name ?? 'error') + ': ' + (error?.message ?? String(error)),
          });
        }
      };
      post({ type: 'ready' });
    }
    </script></body></html>
    """
}

extension WebAudioCapture: WKUIDelegate, WKNavigationDelegate {

  func webView(
    _ webView: WKWebView,
    requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo,
    type: WKMediaCaptureType,
    decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void,
  ) {
    // Skip WebKit's per-page prompt only for our own capture page:
    // the `.invalid` origin, the main frame, microphone only. The
    // app-level TCC microphone permission still applies.
    let isCapturePage = origin.protocol == "https" && origin.host == Self.captureHost
    decisionHandler(isCapturePage && frame.isMainFrame && type == .microphone ? .grant : .deny)
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void,
  ) {
    // The inline capture page is the only thing this web view ever
    // shows. Deny every navigation away from it.
    let url = navigationAction.request.url
    let isCapturePage = url == Self.baseURL || url?.absoluteString == "about:blank"
    decisionHandler(isCapturePage ? .allow : .cancel)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    self.isReady = false
    if let attemptID = self.activeAttemptID {
      self.clearStartupTimeout()
      self.clearActiveAttempt()
      self.onMessage?(.interrupted(attempt: attemptID, reason: "web content process terminated"))
    }
    self.onWebContentTerminated?()
  }
}

/// Breaks the retain cycle between `WKUserContentController` and its
/// handler.
@MainActor
private final class WeakCaptureMessageHandler: NSObject, WKScriptMessageHandler {

  weak var target: WebAudioCapture?

  init(_ target: WebAudioCapture) {
    self.target = target
  }

  func userContentController(
    _ controller: WKUserContentController,
    didReceive message: WKScriptMessage,
  ) {
    self.target?.handle(message.body)
  }
}
