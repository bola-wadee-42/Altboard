# In-keyboard dictation — research + spec (2026-12-14, revised after adversarial review)

Status: **revised spec for 1.29.0 implementation.** BolaBoard 1.28.0
(`features-1.28.0`), iPhone SE 2, 3 GB RAM, iOS 18.6.2, AltStore sideload,
free Apple ID. The first draft of this spec was adversarially reviewed;
verdict was *implement-after-fixes*. This revision incorporates every
must-fix from that review (B1–B6, M1–M9 and the minors), each labelled
where it lands. Implementation follows this revision, not the first draft;
where they differ, this file wins and the difference is deliberate.

Constraints carried over, unchanged: Egyptian Arabic first; Apple Speech
only, fully on-device, no cloud/API keys/paid services; light end
punctuation only, words never rewritten; no live recognised words shown
in the keyboard; lean on the SE 2; existing app-switch dictation stays as
the fallback; bundle IDs, app group, Gboard order, no globe, no GIF, no
paywall, type-on-press, clipboard policy, opening-state Arabic letters
and the 1.26.0 memory fixes are all untouched. Toggle
«الإملاء من جوه الكيبورد» defaults **OFF**; toggle OFF is today's
behaviour modulo the measured framework-link cost (B6/M5).

## Recommendation: GO — as a default-off experiment, not as the new default

A fully on-device path is viable in principle and is already shipping in
TestFlight in one project (Muesli, forced on-device Apple Speech). Every
link of the candidate chain is demonstrated in real code by at least one
project; no link requires cloud, a model download, a new entitlement, or
a paid account. What is **not** proven anywhere: Arabic (`ar-EG`/`ar-SA`)
on-device recognition driven from a keyboard extension, iOS 18.6.2
specifically, and the memory cost on a 3 GB SE 2. Those three are exactly
what a default-off toggle + `kbTrace` footprint logging can answer on
Bola's phone with zero risk to the dictation he uses today. NO-GO on
removing or demoting the app-switch path until that device evidence
exists. If implementation hits a genuine blocker making the on-device
path non-viable, 1.29.0 ships the Arabic-Indic long-press removal alone
with an honest worklog — never a cloud path.

The technique is undocumented behaviour: Apple states a keyboard has "no
access to microphone and speaker" with or without Full Access
([Configuring open access](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)).
WebKit capturing on the keyboard's behalf is a side effect Apple can
close in any iOS update — which is why the fallback is a design
requirement, not a nice-to-have.

## Evidence: how the three projects actually do it

All three use the same capture trick, discovered Nov 2026 (Raycast first,
per stephancill's README): a hidden `WKWebView` in the keyboard's view
hierarchy runs `getUserMedia`; WebKit captures in its own
WebContent/GPU processes, outside the keyboard sandbox; JS downsamples to
16 kHz mono Int16 PCM and posts base64 chunks via
`WKScriptMessageHandler`. No project found a native-audio route:
`AVAudioEngine`/`AudioQueue` in the extension process gets
invalidated/killed even with Full Access (stephancill README; Muesli
`docs/keyboard-mic-session.md`). Contrast: getdictus/dictus-ios has no
`WKWebView`/`getUserMedia` at all — app-switch, i.e. the architecture
BolaBoard already has.

| | stephancill/ios-keyboard-dictation | plotarmordev/inplace-dictation-keyboard | Muesli-HQ/muesli-ios |
|---|---|---|---|
| Commit read | `03b68c7` (2026-11-30), MIT, iOS 17+ | `767932e` (2026-11-21), MIT, iOS 17+ | `06ac864` (2026-12-10), MIT, iOS 17+, early TestFlight |
| Capture | `WebAudioCapture.swift`: 1×1 pt, alpha 0.01, in-window; inline HTML, `https://…invalid/` base URL (secure context); `ScriptProcessorNode` 1024, box-average to 16 kHz Int16, base64; `navigator.audioSession.type='play-and-record'`; EC/NS/AGC on | Custom URL scheme handler serves bundled page; AudioWorklet downsampler, 100 ms chunks; `getUserMedia({audio:true})` (no EC/NS/AGC) | Adapted from stephancill (MIT notice kept): same inline page/ScriptProcessor, plus per-attempt UUIDs, 5 s startup timeout, stale-message rejection |
| Recognizer | `SFSpeechRecognizer` en-US in the **extension**, partials typed live. ⚠️ Does **not** set `requiresOnDeviceRecognition` — on-device not guaranteed | `requiresOnDeviceRecognition = supportsOnDeviceRecognition` — on-device when supported, **silent Apple-server fallback otherwise** | `requiresOnDeviceRecognition = true` **forced**, availability gate requires `supportsOnDeviceRecognition`; optional in-process model for final text. Audio never leaves the phone |
| Permissions | App requests mic + Speech once; extension only reads status; usage strings in **both** plists; Full Access required | Same pattern; usage strings in both targets; Full Access required | Same; app asks for Speech once when foreground because "the keyboard extension cannot show permission prompts"; usage strings in both plists; Full Access required |
| Mic grant in page | `WKUIDelegate.requestMediaCapturePermissionFor` → `.grant` microphone, `.deny` camera | Grants only own scheme + microphone | Same as stephancill |
| Dead-man's switch | Native heartbeat 1 s; page stops mic after 3 s silence; `pagehide`, track-ended, interruption, context state change | Every chunk acked; page releases mic after 2.5 s unacked; `pagehide`/`visibilitychange` close | 1 s heartbeat / 3 s expiry incl. startup; attempt IDs |
| Dismissal mid-recording | `viewWillDisappear` → stop, `endAudio()`, final inserted | `viewWillDisappear` → finish, keep text; cancel removes typed partial | Dismissal releases mic, keeps partial in history instead of inserting into a gone field |
| Failure handling | Status label; speech error keeps capture running (demo) | Problem string; walks away if focus moved (`documentIdentifier` check) | Typed availability enum; any unavailability → app handoff; failed mic start latches; 4 s final timeout; fallback reasons logged |
| Memory notes | None published | None published | Only numbers anywhere: in-process model loads only if keyboard memory limit ≥ 131 MB and ≥ 60 MB free; memory warning unloads model. No footprint figures for the WebView itself |

Verified-in-code vs inferred: everything in the table is read from
source at the commits named. Inferred (flagged where used): Speech
recognition runs out-of-process in a system daemon, so the model doesn't
sit in the extension footprint; WebKit's processes have their own jetsam
limits and don't count against the extension's `phys_footprint`, but
compete for the SE 2's 3 GB system-wide. The heartbeat dead-man's switch
is a **device-verify claim, not a guarantee** (M6): nobody has proven on
iOS 18.6.2/SE 2 that the mic indicator clears within ~3 s of the
extension dying; that is on the device checklist, not assumed here.

## The key question, link by link

Candidate: hidden `WKWebView` `getUserMedia` → PCM via script message →
`SFSpeechAudioBufferRecognitionRequest` in the extension, forced
on-device.

**(a) getUserMedia in a keyboard-hosted WKWebView — yes, with Full
Access.** Demonstrated by all three, incl. a real-iPhone demo video
(stephancill) and TestFlight distribution (Muesli). Requirements, all
verified in code: web view in the window hierarchy at 1×1 pt, alpha
0.01, not hidden/detached (WebKit throttles out-of-window pages); secure
context (inline HTML with an `https://…invalid/` base URL);
`WKUIDelegate` grants microphone; `RequestsOpenAccess = true` (already
set) and Allow Full Access on (already true for BolaBoard dictation
today). The system mic indicator lights while recording — honest, and a
useful device check.

**(b) Speech authorization from an extension — read-only; prompt in the
app (M1).** No project calls `requestAuthorization` from the extension.
BolaBoard already prompts for mic + Speech in the app. Additionally,
when Bola turns the toggle **on** in Settings → Keyboard, the app prompts
for Speech authorization then and there if it is still undetermined (and
mic if undetermined), so the keyboard never faces a first-run prompt it
cannot show. Usage strings: app plist already has both; **add both to
`SayboardKeyboard/Info.plist`** (minor). On-device: gate on
`supportsOnDeviceRecognition` for the resolved locale, gate also on
`recognizer != nil` and `recognizer.isAvailable` (M1), and set
`requiresOnDeviceRecognition = true` unconditionally (Muesli pattern).
Never copy plotarmordev's `= supportsOnDeviceRecognition` (silent server
fallback) or stephancill's omission. The resolved locale (`ar-EG` vs
`ar-SA`), `supportsOnDeviceRecognition` and `isAvailable` are logged in
`kbTrace` at start and persisted for diagnostics (M1). Mic permission is
**not** a route gate: permission reads can lag reality, so the session
attempts capture and only a capture failure *while permission reads
not-granted* shows the allow-mic message (M1); any other capture failure
shows the capture-failed message and latches (M7). The existing
full-screen mic-denied blocker (driven by the shared
`isMicrophoneAuthorized` flag) is unchanged (B5).

**(c) Audio format (M3).** JS box-average downsamples from the *actual*
`AudioContext.sampleRate`, carried to native in the `started` message
together with the track's `getSettings()` (sampleRate, channelCount).
Target rate is `min(16000, contextRate)` — an 8 kHz Bluetooth route
stays 8 kHz and native builds its `AVAudioFormat` at that rate instead
of mislabelling 8 kHz audio as 16 kHz. `getUserMedia` asks for
`channelCount: {ideal: 1}` plus EC/NS/AGC on (majority + Muesli; A/B on
device later). `ScriptProcessorNode` at 4096 frames (~85 ms at 48 kHz,
~12 msgs/s). Mono Int16, base64. Stop drains before `endAudio()`: native
asks JS to stop, JS posts any final chunk then a `drained` ack, native
waits for the ack with a bounded 350 ms timeout, so the tail word is not
clipped (M3). Cancel stops immediately, no drain. Sample rate + track
settings are logged once per dictation (budgeted, M3).

**(d) Memory / jetsam on the SE 2 — the real unknown (B6/M5).**
Extension ceiling assumed ~50–60 MB `phys_footprint` (device-dependent;
nobody publishes an SE 2 number). Mitigations: lazy web-view creation
only when the toggle is on; no PCM retention (stream straight to the
recognizer); teardown on memory warning when idle; footprint logging at
every transition; pre-registered numeric gates (below) so the first
device build answers this with numbers. Honest toggle-off cost: linking
WebKit/Speech/AVFoundation into the appex is not free even if no web
view is ever created. `Shared` stays free of WebKit/Speech/AVFoundation
imports (pure logic only, B1/M8); the appex weak-links the three
frameworks in `project.yml` if XcodeGen expresses it (it does:
`sdk:` dependency with `weak: true`). Weak-linking is **not** lazy
loading — dyld still maps a present framework — so the claim is only
"no worse than strong-link, tolerant if absent", and the actual
toggle-off delta is *measured*: `kbTrace` records one
`ikd toggle=on|off` footprint line per keyboard process (rare, budgeted)
so Bola's diagnostics can compare toggle-off footprint against the
1.28.0 baseline and against toggle-on-idle. A persisted attach-failure
latch guards the crash loop: a marker is written before the web view is
created and cleared when the page reports ready; if a later keyboard
process finds the marker still set (attach started, never ready, process
died), the experiment auto-disables — no attach, mic tap routes to the
app path, honest Arabic message once — until Bola cycles the toggle off
and on in the app (B6). Web-view reloads after WebContent termination
are budgeted (max 3 per process, backoff 1 s/3 s/9 s) and then latch as
capture-failed instead of looping (B6).

**(e) Dismissal / backgrounding / call (B4, M6).** Dismissal
(`viewWillDisappear`) while starting/listening finishes like ✓ *if the
field is still the captured one*; the insert is verified against the
captured `documentIdentifier` + host (B4) and, if either changed or the
keyboard is gone, the text is **not** inserted into whatever field is
current and **not** stashed in `TranscriptionBridge` (whose next-
appearance insert is exactly the wrong-field hazard). Instead it is
saved text-only to the existing `HistoryStore` (see B4 below) and an
honest Arabic message shows at next appearance. Heartbeat expiry (3 s)
is the backstop if the extension is suspended/killed — a device-verify
claim (M6), not a guarantee. Host backgrounding / screen lock / call
ends capture (page `pagehide`, context interrupted, track ended) →
interruption finish: accumulated text kept, no auto-resume.

**(f) Sideload vs App Store.** No new entitlement: mic/Speech are TCC
permissions; the only entitlement remains the app group, which AltStore
already grants (SideStore doesn't — see fallback). Free Apple ID
provisioning covers everything here; usage strings in the appex plist
survive re-signing. App Review risk (guideline 4.4.1) is real for a
store submission but irrelevant to Bola's AltStore install. If Apple
closes the WebKit hole in an iOS update, capture fails, the latch routes
to app-switch dictation, and nothing else breaks. `PrivacyInfo.xcprivacy`
was checked (minor): no new required-reason API category is introduced
(UserDefaults and DiskSpace reasons already declared in both targets;
`os_proc_available_memory()` is not a required-reason API), so no
privacy-manifest change.

## Architecture

```
Settings (app)                Keyboard extension (appex)
┌──────────────────┐          ┌────────────────────────────────────────────┐
│ Toggle (default  │ app      │ Mic tap → KeyboardViewController route     │
│ OFF) «الإملاء من │ group    │   decision (pure, Shared)                  │
│ جوه الكيبورد»    ├─────────►│   ├─ app path (existing, untouched)        │
│ + Speech/mic     │ defaults │   └─ InKeyboardDictationSession (singleton)│
│   prompt on enable│         │        ├─ WebAudioCapture (hidden WKWebView)│
│ + latch clear on │          │        │    getUserMedia → Int16 PCM ──┐   │
│   toggle cycle   │          │        ├─ SFSpeechRecognizer ar-EG→ar-SA│   │
└──────────────────┘          │        │    requiresOnDevice=true,      │   │
        fallback (existing):  │        │    restart protocol (B3)       │   │
        deep link → app       │        └─ level rms*14 → audioLevel     │   │
        records → app group   │   ✓/✗ panel reused; final text pipeline │   │
        → insertTranscribed…  │   parity (M2); history text-only (B4)   │   │
                              └────────────────────────────────────────────┘
WebKit WebContent/GPU processes: actual mic capture (outside appex sandbox)
System Speech daemon (inferred): on-device Arabic recognition
```

### B1 — Explicit phase state machine (pure, in Shared)

`Shared/InKeyboardDictation.swift` holds the whole decision logic with
**Foundation imports only** — no WebKit/Speech/AVFoundation/UIKit
anywhere in the new Shared files (B6/M8). The session phase machine:

```
        tap accepted          capture started         ✓ / auto-stop /
idle ───────────────► starting ─────────────► listening ──interruption──► finishing
 ▲                      │  ✗                     │  ✗                        │
 └──────────────────────┴────────────────────────┘    final / timeout /      │
 └───────────────────────────────────────────────────── error-cap ───────────┘
        capture failed (from starting) ──► idle + latch + outcome
```

- Phases: `idle`, `starting(attempt)`, `listening`, `finishing`.
  Every start takes a fresh attempt ID (generation); callbacks, chunks
  and JS messages carrying a stale attempt are ignored.
- `isRecording` / `isProcessing` flip points, exactly: tap accepted →
  `isRecording = true, isProcessing = false` (the ✓/✗ panel shows
  immediately, including while starting); ✓ / 5-minute auto-stop /
  interruption / dismissal-finish → `isRecording = false,
  isProcessing = true` (spinner, panel buttons disabled); final
  delivered, cancel, or start failure → both `false`.
- Double-tap guard: a start tap is accepted only from `idle`. Taps
  during `starting`/`listening` are the panel's ✓/✗, never a second
  start; during `finishing` the panel covers the keys, so no typing
  and no second dictation can begin until delivery returns to `idle`.
- ✗ during `starting` prevents the mic turning on: the attempt is
  invalidated and `stopCapture(attempt)` is sent before/without ever
  issuing `startCapture` if the page wasn't ready yet; if
  `getUserMedia` is already in flight, the JS cleanup flag stops the
  tracks the moment the stream resolves (reference-project behaviour),
  and any late `started`/audio for the dead attempt is dropped native-
  side. Nothing is inserted, nothing saved to history: a real cancel
  discards.
- Stop/cancel routing is by **session ownership**, never by current
  availability: the view controller records owner = `.app` or
  `.inKeyboard` when a start is accepted and routes ✓/✗ to that owner
  until the session returns to idle. Availability is consulted only to
  decide a *new* start.

### B2 — Coexistence with the app background session

- Precedence: if the app session is active **and** its heartbeat is
  fresh (age ≤ 1.5 s, the existing threshold), the mic tap uses the
  existing app path even with the toggle on. A stale heartbeat is not
  precedence (the app is gone; PingValidator would clear it anyway).
- While an in-keyboard session owns the UI, the app path must not fight
  it: Darwin observers (`dictationStarted`, `dictationStopped`,
  `sessionStarted`, `sessionEnded`, `transcriptionReady`,
  `modelLoadingFailed`), `KeyboardState.refresh()`'s recording-flag
  mirroring, `PingValidator`, and level-polling writes are all
  suppressed/guarded by the ownership flag. A `transcriptionReady`
  arriving mid-session is deferred, not inserted; the existing
  next-appearance insert picks it up after the session ends.
- `SharedSettings.isRecording` / `isSessionActive` decision: the
  in-keyboard session **never writes them**. They remain the app
  session's flags, so the app, its heartbeat logic and the existing
  stale-flag cleanup in `refresh()` keep their exact current meaning.
  In-keyboard state lives only in `KeyboardState` (local) plus the
  session machine. `lastDictationOutcome` is likewise not written by
  the in-keyboard path; its outcomes are local (plus the persisted
  pending-message slot in B4).
- Level meter: chunk rms scaled `min(rms * 14, 1)` — the same scaling
  the app path uses (`BackgroundAudioSession`) — with light decay
  smoothing, written directly to `KeyboardState.audioLevel`. Level
  polling (the app-path display link) is never started for an
  in-keyboard session.

### B3 — Recognizer final/error mid-recording: restart protocol

On-device Speech can end an utterance — and the recognition task — at a
pause, well before Bola taps ✓. The first draft's "no 1-minute server
limit" claim was un-evidenced and is **removed**: whatever the task
lifetime actually is on iOS 18.6.2, the protocol below handles it.

- Partials are buffered in the transcript accumulator, never shown,
  never typed live (his standing ask). The ✓/✗ panel is reused as-is.
- A **final** result while `starting`/`listening` is not the end of the
  dictation: commit the utterance to the accumulator, create a fresh
  request + task (new generation), keep capturing. Chunks arriving
  during the restart are buffered in order (bounded, ~2 s) and drained
  into the new request; stale-generation callbacks are ignored.
- An **error** while recording: if a result is co-delivered with the
  error, the result is applied first (committed if final), then the
  error is handled. No-speech (`kAFAssistantErrorDomain` 1110) is an
  utterance boundary, not a failure: restart silently, doesn't count
  toward the error cap. Any other error restarts the task too, but
  **3 rapid consecutive errors** (no successful partial in between)
  finish the dictation with the accumulated text and an honest message
  (or the engine-failed message if nothing accumulated) instead of
  looping forever.
- During `finishing`, a final/error delivers the accumulated text
  (result applied first); no final within 4 s of `endAudio()` delivers
  the accumulator as-is — the spinner is never stranded. Late callbacks
  after cancel are generation-stale and ignored.
- Cap: **5-minute auto-finish** (stop-like-✓) for the experiment,
  stated in the toggle footer and the worklog. The app path's own
  session policy is unchanged.

### B4 — Field binding, history, and where text may land

- At start acceptance, capture `textDocumentProxy.documentIdentifier`
  and the resolved host bundle ID. At insert, verify both still match
  (host compared only when known at both ends). Match → insert.
  Mismatch (field/host changed, keyboard dismissed, second view
  controller in a different field) → **do not insert** into the new
  field and **do not** use the `TranscriptionBridge` stash. Save the
  final text to the existing `HistoryStore` and show an honest Arabic
  message («المكان اتغير فمكتبتش هنا — النص محفوظ في سجل التطبيق») at
  next appearance (persisted pending-outcome slot, shown and cleared on
  `viewWillAppear`; shown immediately if the keyboard is still up).
- History feasibility, assessed in code: `HistoryRecord.audioFileName`
  is a non-optional `String`, and before this change an empty name was
  **not** safe — `audioFileURL(for: "")` resolved to the audio
  *directory*, the history row would have shown a bogus player for it,
  and retention cleanup would have tried to delete the directory. With
  three small guards (empty name → no URL, delete is a no-op, row shows
  no player when there's no URL — the last falls out of the first),
  text-only records are safe. So: normal in-keyboard dictations are
  also saved to history for parity (text, date, duration, no audio, no
  waveform), honouring the retention policy; `saveRecord` reports
  whether it actually saved so the field-changed message never claims
  a save that retention (`never`) refused — that case says so plainly.
  Cancel and no-speech save nothing. The one parity omission is the
  audio itself, documented in the worklog.

### B5 — Outcome messages render in the typing layout

`DictationOutcomeLabel` previously rendered only in the standard/
extended layouts' status strip; Bola's default is the typing layout,
where outcomes were invisible. The typing layout now shows the outcome
label in place of the suggestion/emoji strip (same slot, same height,
keyboard never jumps) for its usual 4 s. New outcome cases carry
Egyptian-Arabic `Text(verbatim:)` messages (minor: verbatim precedent
from «حفظ الحافظة تلقائيًا»): capture-failed («الكيبورد معرفش يفتح
المايك — دوس تاني وهيفتح التطبيق», M7), interrupted-with-text,
interrupted-empty, field-changed-saved, field-changed-not-saved,
mic-permission-needed, 5-minute auto-stop, crash-latch auto-disable.
Blocker states keep today's behaviour exactly: no Full Access → the
existing full-screen blocker; no shared channel → the existing notice
on mic tap and typing unaffected. The in-keyboard route is never
offered in either state (the toggle itself is unreadable without the
app group, so SideStore installs simply stay on today's behaviour).

### M2 — Final-text pipeline parity

Final text goes through the identical pipeline as the app path, in the
identical order, via one shared pure function both paths call:
sanitize (`TextSanitizer`) → writing style (`TextStyleFormatter` with
the per-host resolved style) → cleanup (`DictationCleanup` with
`SharedSettings.dictationCleanupOptions`, light end punctuation only) →
snippet expansion (`SnippetExpander`) → `insertSpacedText` →
copy-to-clipboard if enabled. Free-words charging is called for parity
(it is a no-op in this build). History per B4. Any omission is listed
in the worklog; the known one is history audio/waveform.

### M4 — Arabic accumulator

The accumulator (adapted from Muesli's, MIT notice kept) joins committed
utterances + current with Arabic-aware joining: no space before
`، ؟ . ! ؛ : ٪ … » ) ]`, no space after `« ( [ {`, no space around a
tatweel join or before a combining diacritic. Its word-splitting for
the extends/repeat checks treats Arabic-Indic digits as number
characters and Arabic punctuation as separators, and lowercases
code-switched English. Tests cover: correction-in-final, short
utterance, diacritics/tatweel, `؟`/`،` punctuation, Arabic-Indic
digits, code-switched English, repeated final after commit, cumulative
result replacement.

### M6 — Failure rows (all device-verify, none assumed)

| Failure | Behaviour |
|---|---|
| Host switch / second view controller | Session is a process-wide singleton; the new VC re-parents the web view, syncs panel state from the phase machine, and the B4 field check decides insert vs history. |
| Toggle flipped mid-session | Active session completes under its owner; the new toggle value applies from the next tap/appearance; teardown after delivery if now off. |
| Full Access revoked | Capture fails/interrupts → finish with accumulated text; next appearance shows the existing blocker. |
| Secure field (password/new-password/one-time-code content type) | In-keyboard route not offered; existing app path unchanged; reason logged. |
| Host audio playing/recording, call, screen lock | Interruption finish, partial kept, no auto-resume. |
| Extension jetsammed mid-recording | Mic stops via heartbeat expiry *(device-verify claim)*; accumulated text lost (same loss as any jetsam today); trace shows footprint at death; attach marker only guards attach-time death, not this. |
| Apple closes the WebKit hole | Capture fails → latch → permanent app-switch fallback until toggle cycle; nothing else breaks. |

### M7 — Capture-failure latch

A capture start failure (getUserMedia rejected, startup timeout > 5 s,
page never ready after reload budget) sets a persisted latch. It clears
**only** on a toggle cycle in the app or on a successful capture start —
not on appearance, page reload, or process restart. While latched, the
mic tap routes to the app path, and the failure message matches that
reality: «دوس تاني وهيفتح التطبيق» (the second tap really does open
the app path). Mid-recording interruptions do not set the latch (the
mic demonstrably worked).

### M8 — Testability

Pure logic in `Shared` (phase machine, route/availability decision,
accumulator, locale pick, level scaler, downsampler math mirror, latch
transitions, final-text pipeline) with unit tests, including
callback-sequence tests against the machine: result+error co-delivery,
final-mid-recording restart, no-final timeout, late-after-cancel,
✗-during-starting, double-tap, error-cap. The JS downsampler's math is
mirrored in Shared Swift and tested there; the page JS exposes the same
pure function and a node harness (`scripts/test-inkeyboard-js.js`)
extracts and checks it against the mirror's cases during development.
The Speech result handler is a `nonisolated` static factory extracting
Sendable values before hopping to the main actor (Swift 6 strict
concurrency; Muesli pattern).

### M9 — Attach-once, ready state, tap-before-ready

Attach is once per toggle-on period: `viewWillAppear` with toggle on,
Full Access, shared channel and no latch attaches the web view (warm
page = instant first tap) and is idempotent across appearances/VCs.
Ready state is published from the session (`captureState`:
notAttached/attaching/ready/failed) and logged. A mic tap before ready
(if every other gate passes) enters `starting` and waits bounded ~2 s
for ready, then begins capture; if still not ready, that same tap falls
back to the existing app path — never a dead mic, never a second tap
required. Teardown: toggle off (checked each appearance and after
delivery), memory warning while idle (recreate next appearance), latch
set. AudioContext is created only at capture start and closed at stop.
`websiteDataStore = .nonPersistent()`, no network loads ever.

### Minors

- `WKUIDelegate` grants microphone only for the `.invalid` capture
  origin, main frame, microphone type; camera and everything else
  denied. Navigation delegate denies all navigation except the initial
  inline page load.
- `setMicrophoneCaptureState` is **dropped** — unverified in a keyboard
  extension; the JS stop + track stop is the mechanism.
- Arabic strings are `Text(verbatim:)`; appex `Info.plist` gains both
  usage descriptions; `PrivacyInfo.xcprivacy` checked, no change (see
  (f)).
- Locale resolution reuses the app rule, extracted pure:
  `ar-EG` then `ar-SA`, only if in `supportedLocales()` **and**
  `supportsOnDeviceRecognition` **and** `isAvailable`.
  `addsPunctuation = true`, `taskHint = .dictation`,
  `shouldReportPartialResults = true` (needed for the accumulator),
  unlike the app path's batch `false`.
- `kbTrace` budget: `ikd toggle=…` once per process, `ikd attach` /
  `ikd ready` once per attach, `ikd start locale=… onDevice=… avail=…`
  + `ikd started ctx=… target=… track=…` + `ikd stop chars=…` per
  dictation, `ikd fail <reason>` / `ikd fallback <reason>` on change
  only, `ikd teardown`. No transcript text, no audio, ever.

## Pre-registered numeric gates (B6/M5)

Recorded before the device build exists, judged from `kbTrace` +
diagnostics on Bola's SE 2; failing any gate keeps the feature
default-off permanently or removes it — typing stability outranks
dictation convenience:

1. Toggle-off `kb load`/`ikd toggle=off` footprint within **+3 MB** of
   the 1.28.0 baseline on the same phone.
2. Attach delta (`ikd ready` − pre-attach footprint) ≤ **15 MB**;
   toggle-on-idle footprint ≤ toggle-off + **15 MB**.
3. Recording peak footprint at least **10 MB below** the estimated
   limit (`footprint + os_proc_available_memory()` logged at start).
4. **Zero** memory warnings during dictation, and zero jetsam evidence
   (`kb load` following an `ikd start` with no `ikd stop`).
5. First audio chunk ≤ **2 s** after tap in normal use (page warm);
   startup timeout stays 5 s.
6. A full typing day with toggle on but dictation unused: no memory
   warning, no keyboard fallback to Apple's.

## Permission flow (step by step)

1. Toggle off (default): nothing changes. No web view is ever created;
   mic tap is today's behaviour modulo measured link cost.
2. Bola turns on «الإملاء من جوه الكيبورد» in Settings → Keyboard
   (Egyptian-Arabic footer: dictation happens inside the keyboard, on
   the phone only, needs Full Access + mic + speech permissions already
   granted to BolaBoard, 5-minute cap per dictation, text saved to
   history without audio, any failure falls back to opening the app).
   The app prompts for Speech (and mic if undetermined) at that moment
   if still undetermined (M1), and clears both latches (toggle cycle).
3. Next keyboard appearance with toggle on: session attaches the web
   view lazily; page loads → ready. Availability is decided per tap by
   the pure route function (toggle × Full Access × shared channel ×
   app-session precedence × speech auth × recognizer × capture state ×
   latches × secure field).
4. Mic tap + in-keyboard route: recording panel shows immediately
   (`starting`), capture starts (waiting ≤ 2 s for ready first if
   needed, M9), waveform from chunk rms × 14. 5 s startup timeout →
   failure path + latch (M7).
5. ✓: drain (≤ 350 ms) → mic stops → `endAudio()` → final awaited
   ≤ 4 s → pipeline (M2) → field check (B4) → insert or history.
   ✗: mic stops, recognizer cancelled, nothing inserted or saved.
6. Any gate failing: mic tap falls through to the existing app-switch
   flow on the same tap, which prompts in the app exactly as today.
   The keyboard never prompts. Reason in `kbTrace`/diagnostics.

## Files the implementation touches (real names)

New:
- `Shared/InKeyboardDictation.swift` — phase machine, route decision,
  accumulator, locale pick, level scaler, downsampler mirror, latch
  logic (Foundation only).
- `Shared/DictationFinalTextPipeline.swift` — M2 parity pipeline.
- `SayboardKeyboard/WebAudioCapture.swift` — adapted from
  stephancill/Muesli (MIT notice alongside), 4096-frame processor,
  attempt IDs, drain ack, origin/frame/type-scoped grant, navigation
  denial.
- `SayboardKeyboard/InKeyboardDictationSession.swift` — singleton
  session, recognizer lifecycle + restart protocol, generation guards,
  nonisolated Speech handler.
- `SayboardKeyboard/ios-keyboard-dictation-LICENSE.txt` — MIT notice.
- `SayboardTests/InKeyboardDictationTests.swift`.
- `scripts/test-inkeyboard-js.js` — node harness for the page JS math.
- `INKEYBOARD_WORKLOG.md` — review summary, gates, release record.

Changed:
- `SayboardKeyboard/Views/Layouts/KeyboardLayouts.swift` +
  `TypingKeyboardLayout.swift` — remove Arabic-Indic number-row
  long-press (1.29.0 item 1; ا→آ and ه→ة stay); outcome label in the
  typing strip slot (B5).
- `SayboardKeyboard/Info.plist` — both usage descriptions; version.
- `Sayboard/Info.plist` — version only.
- `SayboardKeyboard/KeyboardViewController.swift` (+ Timeout/Spacing
  as needed) — own routing/ownership, attach/teardown, Darwin/refresh/
  PingValidator suppression (B2), field binding + history (B4),
  pending outcome, memory-warning teardown.
- `SayboardKeyboard/KeyboardState.swift` — local-ownership flag for
  `refresh()` suppression; outcome state already exists.
- `SayboardKeyboard/Views/Layouts/MicAnimatedButton.swift` — tap
  delegates to the VC route decision; shared-channel notice unchanged.
- `Shared/Constants.swift` + `Shared/SharedSettings.swift` —
  `inKeyboardDictationEnabled` (default false), latch/marker/pending-
  outcome/diagnostics keys.
- `Shared/DictationOutcome.swift` +
  `SayboardKeyboard/Views/DictationOutcomeLabel.swift` — new cases,
  Arabic verbatim messages, compact typing-strip rendering.
- `Shared/HistoryStore.swift` — empty-audio guards, `saveRecord`
  reports success (B4).
- `Shared/ProcessFootprint.swift` — `availableMB()` via
  `os_proc_available_memory()` for limit estimation in trace lines.
- `Shared/KeyboardDiagnostics.swift` — in-keyboard toggle/latch/locale
  line for Copy Diagnostics (M1).
- `Sayboard/Views/KeyboardSettingsView.swift` — toggle + Arabic footer,
  Speech/mic prompt on enable, latch clear on cycle (M1/M7/B6).
- `Sayboard/Services/AppleSpeechTranscriptionService.swift` +
  `SpeechRecognitionService+Transcription.swift` — shared locale pick
  and final-text pipeline (behaviour unchanged).
- `project.yml` — appex weak-links WebKit/Speech/AVFoundation (B6).

Not touched: Darwin handshake semantics, `TranscriptionBridge`, app
recording path, cleanup rules, typing/suggestions, bundle IDs,
entitlements, Gboard order, clipboard policy, opening state.

## Test strategy

Unit-testable (pure, in `SayboardTests`, following the 1.28.0 pattern):
phase-machine transitions and callback sequences (B1/M8), route
decision table (B2/M1/M9), accumulator incl. Arabic cases (M4),
downsampler mirror + level scaler (M3/B2), locale pick (M1), latch
transitions (B6/M7), pipeline parity order (M2), history empty-audio
guard (B4), toggle default off, script-message decoding validation
(malformed base64, wrong attempt, unknown type — pure decoder in
Shared). JS math via the node harness (M8).

Only Bola's iPhone can verify: getUserMedia actually opens the mic on
iOS 18.6.2/SE 2; `ar-EG` (or fallback `ar-SA`) on-device quality from
the extension vs the app path, incl. code-switched English; EC/NS/AGC
on vs off; footprint numbers against the gates above; first-tap and
first-chunk latency; mic indicator behaviour and heartbeat expiry;
call/lock/AirPods/host-audio interruptions; dismissal mid-recording and
field-changed history save; long dictation with pauses (restart
protocol in the wild); 5-minute auto-stop; toggle-off footprint delta;
that typing feel/memory is unchanged with toggle on idle, and identical
with toggle off.

## Alternatives if this fails on device

Cloud STT: rejected by constraints — cost, keys, privacy, network.
In-process Whisper/Parakeet model in the extension: Muesli proves it's
possible on bigger phones, but its own gate (≥131 MB limit, ≥60 MB
free) says the SE 2 keyboard almost certainly can't hold it. Status quo
app-switch: already works, remains the fallback either way. The honest
fork is: this experiment, or keep the app-switch.

## Sources

- stephancill/ios-keyboard-dictation @ `03b68c7` (MIT).
- plotarmordev/inplace-dictation-keyboard @ `767932e` (MIT).
- Muesli-HQ/muesli-ios @ `06ac864` (MIT; TestFlight) —
  `WebAudioCapture.swift`, `InKeyboardDictationSession.swift`,
  `docs/keyboard-mic-session.md`.
- getdictus/dictus-ios — contrast (app-switch, no WKWebView).
- Apple: Configuring open access for a custom keyboard; Asking
  permission to use speech recognition;
  `WKUIDelegate.requestMediaCapturePermissionFor` (iOS 15+);
  `SFSpeechRecognitionRequest.requiresOnDeviceRecognition`.
- BolaBoard: `FEATURES_WORKLOG.md`, `STABILITY_WORKLOG.md`,
  `AppleSpeechTranscriptionService.swift`, `MicAnimatedButton.swift`,
  `TypingKeyboardLayout.swift`, `Shared/KeyboardTrace.swift`,
  `Shared/HistoryStore.swift`.
