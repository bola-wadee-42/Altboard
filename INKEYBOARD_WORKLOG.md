# INKEYBOARD_WORKLOG — 1.29.0 (2026-12-14)

Two items: (1) remove the Arabic-Indic digits (١٢٣) number-row
long-press added in 1.28.0 — Bola doesn't want them; ا→آ and ه→ة stay.
(2) The in-keyboard dictation experiment from
`INKEYBOARD_DICTATION_SPEC.md`, implemented to the spec **as revised
after adversarial review** (verdict: implement-after-fixes). Branch
`inkeyboard-1.29.0` off `features-1.28.0`, version 1.29.0 build 42.
Constraints honoured: toggle «الإملاء من جوه الكيبورد» default OFF;
toggle OFF = today's behaviour modulo measured framework-link cost;
forced on-device recognition, never silent server fallback; ar-EG →
ar-SA gated on `supportsOnDeviceRecognition` + `isAvailable`; partials
never shown/typed live; ✓/✗ panel reused, real cancel discards;
bundle IDs/app group/Gboard order/no globe/no GIF/no paywall/
type-on-press/clipboard policy/opening-state Arabic letters/1.26.0
memory fixes unchanged; lazy web view only when the toggle is on.

## Adversarial review summary (what the first spec got wrong)

The first draft was reviewed adversarially before any code; every
must-fix was folded into the revised spec first, then implemented:

- **B1** No explicit phase machine → pure `InKeyboardSessionMachine`
  (idle/starting/listening/finishing) in Shared, attempt IDs,
  ownership-routed stop/cancel, defined `isRecording`/`isProcessing`
  flip points, double-tap guard, ✗-during-startup cannot turn the
  mic on, no typing/second dictation during finishing.
- **B2** App-session coexistence undefined → fresh-heartbeat app
  session takes precedence; Darwin observers/`refresh()`/
  PingValidator/level-polling suppressed while in-keyboard owns the
  UI; in-keyboard never writes `SharedSettings.isRecording`; level
  scaling matches the app path (rms×14, clamped, decay-smoothed).
- **B3** Recognizer final/error mid-recording unhandled and an
  un-evidenced "no 1-minute limit" claim → claim removed, restart
  protocol implemented (commit utterance, new request/task, buffered
  chunks, generation guards, result+error co-delivery, 3-rapid-error
  cap finishing with accumulated text). 5-minute auto-finish kept for
  the experiment, stated in the toggle footer and here; the app
  path's session policy is unchanged.
- **B4** Dismissal stash via `TranscriptionBridge` could insert into
  the wrong field → `documentIdentifier`+host captured at start and
  verified at insert; mismatch saves text-only to `HistoryStore`
  (empty-audio guards added after assessing `HistoryRecord` — before
  this change an empty `audioFileName` resolved to the audio
  *directory* and retention would have tried to delete it) and shows
  an honest Arabic message at next appearance. Normal in-keyboard
  dictations also save to history for parity.
- **B5** Outcome label invisible in Bola's default typing layout →
  renders in the typing strip slot; blocker states unchanged.
- **B6/M5** Toggle-off cost hand-waved → Shared stays free of
  WebKit/Speech/AVFoundation imports (grep-verified), appex
  weak-links the three frameworks in `project.yml`, one budgeted
  `ikd toggle=…` kbTrace footprint line per process, persisted
  attach-failure crash latch (auto-disable until toggle cycle),
  web-view reload budget/backoff (3, 1 s/3 s/9 s), teardown on
  memory warning when idle, numeric gates pre-registered below.
- **M1** Gate now includes `recognizer.isAvailable` + nil; app
  prompts Speech (and mic if undetermined) when the toggle is
  enabled; mic permission is attempted, only failure-without-
  permission shows the allow-mic message; resolved locale +
  on-device + availability logged in kbTrace/diagnostics.
- **M2** Final-text pipeline parity via one shared function:
  sanitize → writing-style → cleanup → snippet expansion →
  insertSpaced → clipboard; history per B4. Omissions: history
  audio/waveform (text-only records, no player in the row);
  free-words charging counts whitespace-split words in the keyboard
  (the app's `WordCounter` is app-target-only; charging is a no-op
  in this build anyway).
- **M3** Actual context sampleRate carried to native,
  `rate = min(16000, ctxRate)` (8 kHz Bluetooth stays 8 kHz),
  `channelCount: {ideal: 1}`, JS drain ack (bounded 350 ms) before
  `endAudio()` so the tail isn't clipped, rate+track settings logged
  once per dictation.
- **M4** Arabic accumulator tests: correction-in-final, short
  utterance, diacritics/tatweel, ؟/، punctuation, Arabic-Indic
  digits, code-switched English; joiner tuned for Arabic marks.
- **M6** Heartbeat treated as a device-verify claim, not a
  guarantee; failure rows implemented/documented: host switch/second
  VC (singleton session owner), toggle flip mid-session, Full Access
  revoked, secure field (routes to existing app path), host audio/
  call/lock interruption, jetsam.
- **M7** Capture-failure latch persists; clears only on toggle cycle
  or successful capture start; message matches (second tap opens
  the app path).
- **M8** Pure logic in Shared with tests; JS downsampler math
  mirrored in Shared Swift + node harness
  (`scripts/test-inkeyboard-js.js`, extracts the page JS from the
  Swift source — all checks pass); callback-sequence tests against
  the machine; nonisolated Speech handler extracting Sendable values.
- **M9** Attach-once, ready-state publication, tap-before-ready:
  brief starting state waiting ≤2 s for ready, then honest fallback
  to the app path on the same tap.
- **Minors** WKUIDelegate grants only `.invalid` origin + main frame
  + microphone; navigation denied except the inline page;
  `setMicrophoneCaptureState` dropped (unverified); Arabic strings
  `Text(verbatim:)`; appex Info.plist gains both usage strings;
  PrivacyInfo checked — no new required-reason category, no change.

Reference projects (MIT, notices in
`SayboardKeyboard/ios-keyboard-dictation-LICENSE.txt`):
stephancill/ios-keyboard-dictation @ `03b68c7`,
plotarmordev/inplace-dictation-keyboard @ `767932e`,
Muesli-HQ/muesli-ios @ `06ac864`. Capture/session/accumulator adapted
from stephancill+Muesli; plotarmordev's silent server fallback and
stephancill's missing `requiresOnDeviceRecognition` deliberately not
copied.

## Pre-registered numeric gates (judge from kbTrace on the SE 2)

1. Toggle-off `kb load`/`ikd toggle=off` footprint within **+3 MB**
   of the 1.28.0 baseline on the same phone.
2. Attach delta (`ikd ready` − pre-attach) ≤ **15 MB**; toggle-on-
   idle ≤ toggle-off + **15 MB**.
3. Recording peak footprint ≥ **10 MB below** the estimated limit
   (`footprint + available`, logged at `ikd start` as `limitEst`).
4. **Zero** memory warnings during dictation; zero jetsam evidence
   (`kb load` after `ikd start` with no `ikd stop`).
5. First audio chunk ≤ **2 s** after tap (page warm).
6. A full typing day, toggle on, dictation unused: no memory
   warning, no fallback to Apple's keyboard.

Failing any gate keeps the feature default-off permanently or removes
it. Typing stability outranks dictation convenience.

## Implemented

1. **Item 1** — number-row long-press variants deleted
   (`KeyboardLayouts`, typing layout passes `onLongPressVariant:
   nil`); Arabic variants moved to pure
   `Shared/KeyboardLongPressVariants.swift` and pinned by test
   (ا→آ, ه→ة, ي→ئ, ل→لا, no digit keys). No pre-existing test
   referenced the digit variants, so no test was removed.
2. **Shared pure logic** (`Shared/InKeyboardDictation.swift`,
   Foundation only): phase machine, route decision, transcript
   accumulator, restart policy, Arabic locale pick, level scaler,
   box-average downsampler mirror, latch state machine, capture
   script-message decoder. `Shared/DictationFinalTextPipeline.swift`
   is the one M2 pipeline both paths call.
3. **Capture** (`SayboardKeyboard/WebAudioCapture.swift`): lazy
   hidden WKWebView (1×1, alpha 0.01, non-persistent store, inline
   page on `https://bolaboard-keyboard-capture.invalid/`), attempt
   IDs, 1 s heartbeat / 3 s page watchdog, 4096-frame
   ScriptProcessor, actual-rate downsampling, drain ack, scoped
   mic grant, navigation denial.
4. **Session** (`SayboardKeyboard/InKeyboardDictationSession.swift`):
   process-wide singleton, recognizer lifecycle + B3 restart
   protocol, generation guards, 5 s startup timeout, 2 s ready-wait,
   350 ms drain bound, 4 s final timeout, 5-minute auto-stop,
   attach/capture latches, reload budget, kbTrace budget
   (~3 lines/dictation + attach/ready + 1 toggle line/process).
5. **View controller**: ownership routing, B2 suppression (Darwin
   observers, `refresh()` via `KeyboardState.dictationOwnedLocally`,
   PingValidator, level polling), B4 field binding + history
   delivery + pending outcome, dismissal-finish, memory-warning
   teardown, app ladder moved verbatim from the mic button.
6. **UI**: toggle «الإملاء من جوه الكيبورد» in Settings → Keyboard
   with Egyptian-Arabic footer (experiment, on-phone only, 5-minute
   cap, history without audio, app fallback); outcome label in the
   typing strip slot with Arabic verbatim messages; mic button
   delegates routing to the VC.
7. **Plumbing**: settings keys (toggle default off, latches, pending
   outcome, diagnostics line), history empty-audio guards +
   `saveRecord` success reporting, `ProcessFootprint.availableMB()`,
   diagnostics line, appex usage strings, weak-linked frameworks,
   version 1.29.0 (42) in both Info.plists.

Not touched: Darwin handshake semantics, `TranscriptionBridge`, app
recording path, cleanup rules, typing/suggestions, bundle IDs, app
group, Gboard order, clipboard policy, opening state, type-on-press.

## Tests

- New `SayboardTests/InKeyboardDictationTests.swift`: 24 tests
  (371 → 395 expected). No existing test changed or removed; the
  digit-variant removal had no test to update, and the Arabic
  variants are now pinned instead.
- `node scripts/test-inkeyboard-js.js`: all checks pass (48 kHz box
  average, chunk carry, 8 kHz passthrough/clamp, 44.1 kHz, rms,
  base64 round-trip).

### If the device hits a wall — next attempts, in order

Bola: «حاول كتير في الموضوع ده». One failed approach is not a verdict.
If his iPhone shows capture/recognition failing, the kbTrace
`ikd fail/interrupted/fallback` reason names the wall, and the next
attempts are, in order, each keeping on-device-only + toggle-off +
app fallback intact:

1. **Capture route variants**: AudioWorklet downsampler served via a
   custom URL scheme handler (plotarmordev's shipped route) instead
   of ScriptProcessor; `MediaRecorder` chunks decoded in-page;
   EC/NS/AGC off (plotarmordev ships none) vs on; larger/smaller
   processor buffers; `navigator.audioSession` type variations.
2. **Recognizer feeding variants**: accumulate PCM to a temp file in
   the app group and run `SFSpeechURLRecognitionRequest` at ✓
   (batch, like the app path) instead of streaming buffer appends;
   16 kHz Float32 buffers instead of Int16; ar-SA first if ar-EG
   assets are the wall.
3. **Permission-flow variants**: prompt order/timing in the app,
   usage-string placement, Full Access re-toggle, checking whether
   the appex bundle ID after AltStore re-signing is what TCC keys on.
4. **Memory variants**: tear the web view down after every dictation
   instead of keeping it warm; attach only on mic tap (accept first-
   tap latency); drop the level meter's chunk rate.
5. Only after each wall is evidenced in kbTrace/diagnostics from his
   phone would "not viable" be an honest conclusion, with the exact
   failure per approach recorded here. Simulator unprovability is
   not a wall: CI-green + spec-complete + device checklist is this
   round's success bar.

### Release record

Published 2026-12-14: **sayboard-ipa-20**,
https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-20
— BolaBoard 1.29.0 (42), `Sayboard.ipa` 10,016,107 bytes,
SHA-256 `d98ea9fe28d1ab8184c59dc1d11a923cfd9f378e59b7857fcbcc5f0f2fe49fbc`
(release asset re-downloaded and hash-verified against the CI
artifact). Verified in the IPA: app `app.sayboard` 1.29.0 (42),
appex `app.sayboard.keyboard` 1.29.0 (42) in `PlugIns/`,
`arabic-words.txt` in both app and appex.

CI: GitHub macOS queues starved all labels for hours (queued jobs
cancelled at ~15 min with no runner); a keeper re-dispatched dead
labels (macos-26 / 15 / 15-intel / 26-intel + Test) without
duplicating live runs. Winning run: **Build IPA (macos-26-intel)
49387040795** on commit `e08e136` — **395 tests in 47 suites
passed**, then archive/sign/package in the same job. The separate
Test (Simulator) workflow never got a runner; its coverage is the
same suite inside the build job. Remaining queued runs were
cancelled after the win.

Fixes made on the way (minimal, each evidenced by a run):
1. `1006210` compile fix: `WKNavigationActionPolicy` has `.cancel`,
   not `.deny` (run 49364775047, the first job to get a runner).
2. `e08e136` test-expectation fix: end-punctuation `؟` requires a
   question-starter first word; «إزيك عامل إيه» gets `.` under the
   settled cleanup rules, so the pipeline test now pins
   «إيه الأخبار النهاردة؟» (run 49380393692: 395 tests, 1 issue).
3. CI-only: Build IPA jobs install xcodegen only (swiftlint is
   warning-only in `project.yml`; source-building it stalled Intel
   runners 25+ min, xcodegen alone ~10 min), and the test step now
   greps failing-test lines into the log instead of `tail -n 100`
   hiding them. The parallel variant workflows
   (build-ipa-15/intel/26intel) are still in the tree; remove them
   in a later cleanup if the shortage eases.

Not proven by CI (device-only, checklist below): capture inside
the appex, on-device ar-EG availability, mic TCC for the extension,
memory gates. Toggle ships default OFF; app dictation fallback
untouched.

### Only Bola's iPhone can verify

Install via AltStore over the existing copy, Keep App Extensions.
Then: Settings → Keyboard → «الإملاء من جوه الكيبورد» on; open the
keyboard in any app, tap the mic — the ✓/✗ panel should appear
without switching apps, mic indicator lit; dictate Arabic with
pauses (restart protocol), code-switched English, a long dictation
toward the 5-minute cap; ✓ inserts, ✗ discards, ✗ immediately after
tap never lights the mic; dismiss mid-dictation (text lands in app
history + message next open); switch field mid-dictation; call/lock
interruption; AirPods route; toggle off = today's app-switch exactly;
typing feel/memory unchanged toggle-on-idle. Send Copy Diagnostics
afterwards — the `ikd …` kbTrace lines carry the footprint numbers
the gates above are judged by.

## 1.29.1 — experiment removed from the appex (2026-12-19)

Device verdict on 1.29.0 (SE 2, installed via AltStore over the
expired copy): the keyboard flashed ~1 s and disappeared repeatedly,
**including with the toggle off**. kbTrace: repeated `kb load`
7–9 MB from the first open (toggle off), one `ikd attach
avail=71MB`, then `ikd crashLatch` auto-disable — and no attach
after the latch, yet the flashing continued toggle-off; footprint
spiked to 22–25 MB on hide/load, well under the ~79 MB estimated
limit. Code review found no load-path smoking gun: persisted latch
reads are plain bools, `prepare()` does zero attach work when
latched/off, decoders are all `try?`. What 1.29.0 did add to every
appearance, toggle off included: weak-linked WebKit/Speech/
AVFoundation in the appex and touching the session singleton
(prepare/wire/adopt) in `viewWillAppear`. 1.26–1.28 were also never
device-verified, so an older unverified change cannot be excluded.

Per the pre-registered gates (typing stability outranks the
experiment; failing a gate removes it), 1.29.1 removes in-keyboard
dictation from the keyboard extension entirely: session/capture
files deleted, VC/KeyboardState/mic button/settings toggle reverted
to the 1.28.0 surface, weak-links removed, Arabic-Indic long-press
removal kept, persisted ikd state cleared once on load, dictionary
warm-up and supplementary-lexicon fetch deferred 0.6 s past first
render, `kb shown` stage marker added so any recurrence is
pinpointable from diagnostics. Shared pure ikd logic and its tests
stay for a future re-attempt; app-switch dictation untouched.
