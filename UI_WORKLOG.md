# Altboard 1.22.0 worklog

Branch: `ui-1.22.0` (from `lean-1.21.0`, the shipped 1.21.0 / build 32).
Release target: **1.22.0 (build 33)**, tag `sayboard-ipa-11`.
Not compiled locally (no Xcode on this machine) — verification is via the
GitHub Actions test + build workflows, same as 1.21.0.

## Scope findings before coding

- **Parked features were never actually removed by the lean commits.** The
  lean diff (`main..lean-1.21.0`) only removed engines (Parakeet/Moonshine)
  and LLM features. Verified still present and reachable on the lean branch:
  - Scan Text: `Sayboard/Views/ScanTextView.swift` (Vision OCR, ar+en,
    PhotosPicker in the host app, "Send to Keyboard" hands text to the
    keyboard through `TranscriptionBridge`), linked from Settings → Text
    (`TextOutputSection`). This is the correct host-app routing — a keyboard
    extension cannot use the camera.
  - History search: `HistoryListView` still has `.searchable` with real
    filtering in `displayedRecords`.
  - Snippets: `SnippetsView` editor (app Settings → Text / Dictation
    Cleanup), `SnippetExpander` spoken-trigger expansion in the
    transcription pipeline, Whisper prompt biasing. **Gap:** no way to pick
    a snippet from the keyboard and insert it by tap. Added in this build
    (snippets panel in the typing keyboard).
- **Arabic-first:** `SharedSettings.typingLanguage` already defaults to
  `.arabic`; the keyboard opened on English because a swiped choice is
  persisted and `bootstrapLayoutSettings()` resurrects it every session.
  Fix: each new keyboard session starts on Arabic (swipe still switches
  within the session).
- **Stuck stop root cause:** `SpeechRecognitionService.stopRecording()`
  awaited an *unbounded* model load before transcribing: when the load
  state was `.loading` it called `awaitModelLoad()` →
  `WhisperKitTranscriptionService.waitForLoad()` → `await loadTask.value`,
  and a `Task.value` await cannot be interrupted. With the broken Whisper
  model files that were on Bola's phone (cleared later as a 318.5 MB
  cache), the CoreML load spun, so stop hung until the 25 s watchdog
  flipped the flags and posted `dictationStopped` — with no transcription
  ever run, hence no text. The watchdog also left the original stop task
  suspended, free to resume later and post a second `dictationStopped`.
  The non-loading branch had the same shape (verify + full load during
  stop). Apple Speech added a second 25 s cliff: its `recognize` timeout
  was 25 s, the same as the watchdog.

## Commits

(appended as they land)

| Commit | Step |
| --- | --- |
| `d45999d` | Stop fix: bounded 5s load grace on the stop path, stop-generation guard against the watchdog's double-finalize, Apple Speech timeout 25s → 12s, `dictationDiscardRequested` flag + app-side discard path (for the keyboard's new Cancel button) |
| `63408ec` | Light auto punctuation: `DictationCleanup` end-of-utterance step (؟ for question openers, else `.`), new `endPunctuation` option + settings toggle |
| `fb552df` | Typing keyboard restyle (theme colours, emoji strip, toolbar, bottom row with ؟123 / emoji-comma / globe / labelled spacebar / period / blue circular return), recording panel (waveform + ✓/✗ only), snippets panel, Arabic-first session start |
| `a5da3b3` | Version 1.22.0 (build 33), both Info.plists |

Notes:
- The DictationOutcomeLabel overlay was removed from the typing layout only
  (it is a status sentence inside the keyboard, which Bola rejected). The
  standard/extended layouts keep their status strip.
- Scan Text and history search needed no code: both were verified present,
  reachable and functional on the lean branch (see findings above).

## Verification (2026-12-09)

- Simulator tests, run 48177121483: **333/341 passed, 42 suites** — the only
  8 issues are the known stale ones (2 in ModelVariantRankingTests, 6 in
  SpeechModelRecommendationTests), identical to the 1.21.0 baseline. No new
  failures; all new code compiled (app + keyboard extension + tests).
- Build IPA, run 48179987585: **success**.
- IPA checked by hand: keyboard appex present; app and appex both
  **1.22.0 (33)**; `RequestsOpenAccess` true; microphone and speech-recognition
  usage descriptions present in the app plist (the appex plist carries none,
  same as 1.21.0); background audio mode present.
- Release `sayboard-ipa-11` published on `ui-1.22.0`; the published asset was
  downloaded back and its SHA-256 matches the CI artifact byte-for-byte:
  `1e803162ccb3b00fce6920928703ef47d2bac5e94742e57376d6052185ca1cfc`,
  5,517,481 bytes.
