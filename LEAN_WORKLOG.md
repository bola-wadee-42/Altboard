# Lean 1.21.0 worklog

Branch: `lean-1.21.0` (from `main` @ c49e16b). **Not pushed** (no GitHub token).
Not compiled — there is no Xcode on this machine. All checks below are static
(grep sweeps, brace/paren balance per edited file, YAML parse). Net diff vs main:
41 files changed, 72 insertions, 4036 deletions.

## Commits

| Commit | Step |
| --- | --- |
| `494300e` | 1. Remove Parakeet engine + FluidAudio package |
| `c245c2c` | 2. Remove Moonshine engine + moonshine-swift package; trim `offered` |
| `eb41e32` | 3. Remove LlamaCpp package + LLM features |
| (fix, after eb41e32) | 3b. Remove `AIButtonOfferCard` usage from HistoryListView (caught by the dangling-reference sweep) |
| `1752342` | 4. Apple Speech: runtime locale check, ar-EG preferred |
| `f9341f3` | 5. Version 1.21.0, build 32 |

## Step 1 — Parakeet / FluidAudio

Deleted: `Sayboard/Services/ParakeetTranscriptionService.swift`,
`Sayboard/Services/ParakeetV3JointMigration.swift` (it imported FluidAudio's
`ModelNames`), `SayboardTests/ParakeetWarmUpTests.swift`.
Changed: `project.yml` (FluidAudio package + Sayboard target dependency removed),
`Sayboard/SayboardApp.swift` (FluidAudio import, `ModelHub.offlineMode`,
`ParakeetV3JointMigration.runIfNeeded()` removed),
`Sayboard/Services/SpeechRecognitionService.swift` (service property, routing,
`parakeetModelVersion`, warm-up call removed),
`Sayboard/Services/SpeechRecognitionService+Transcription.swift` (routing).
Remaining "FluidAudio" strings are only on-disk folder names in
`LegacyModelMigration.swift` (legacy download paths — no import, intentional).

## Step 2 — Moonshine

Deleted: `Sayboard/Services/MoonshineTranscriptionService.swift`.
Changed: `project.yml` (Moonshine package + dependency removed),
`Shared/ModelVariant.swift` — `offered` is now
`[.appleArabic, .whisperBase, .whisperTiny]` (Moonshine Tiny removed),
`SpeechRecognitionService.swift` / `+Transcription.swift` (routing).
Fallback verified: `SharedSettings.selectedVariant` (SharedSettings.swift)
returns `.whisperBase` for any saved variant not in `ModelVariant.offered`,
so a saved Moonshine (or Parakeet) selection lands on Whisper Base safely.

## Step 3 — LlamaCpp / LLM

Deleted: `Packages/LlamaCpp/` (whole local package), `project.yml` localPackages
entry + `llama` product dependency; services `LLMInferenceService` (the only file
that imported `llama`), `LLMProcessingCoordinator`, `LLMDownloadService`,
`LLMModelStorageManager`, `LLMPromptTemplates`; views `LLMSettingsView`,
`LLMModelsSection`, `LLMModelCardView`, `AIButtonOfferCard`, keyboard
`KeyboardViewController+LLM`, `LLMActionBar`, `AIButton`; LLM-only tests
(`LLMActionSelectionTests`, `LLMGenerationBudgetTests`, `LLMModelEntryTests`,
`LLMModelVariantCatalogTests`, `SharedSettingsLLMUpgradeTests`, `ChatTemplateTests`).
Wiring removed in: `SayboardApp` (services + environment objects + launch calls),
`ModelsView` (section), `TextOutputSection` (AI row + struct), `MainTabView`
("AI enabled" alert), `HistoryListView` (offer card — step 3b),
`SpeechRecognitionService.unloadForLLMProcessing`, `KeyboardViewController`
(observers, proxy callbacks, auto-apply), `KeyboardViewController+Timeout`,
`KeyboardView` (proxy fields, action bar, error branch), `KeyboardChrome`
(`KeyboardActions` tap/long-press LLM), Standard + Extended layouts
(AI button and LLM undo/redo rows).

## Enum decision (STTEngine / ModelVariant / LLM types)

**All enum cases were kept** (`STTEngine.parakeet/.moonshine`, all Parakeet and
Moonshine `ModelVariant` cases, and the LLM data types in
`Shared/LLMConstants.swift` / `Shared/LLMBridge.swift`). Reasons:

- `ModelVariant` and `STTEngine` are `Codable` raw-value enums persisted in
  shared settings and used to resolve models already downloaded on the phone;
  deleting cases would make saved selections fail to decode instead of falling
  back (the `offered`-based fallback to Whisper Base handles them cleanly).
- Every switch over them stays exhaustive with zero churn — important because
  nothing here can be compiled locally. In the speech services, the kept
  `.parakeet` / `.moonshine` branches now return `.unloaded` / `false` /
  `.failed("… was removed in this build")` instead of calling deleted services.
- Same logic for the persistence layer: `SharedSettings`/`Constants` LLM keys,
  `KeyboardState`'s dormant LLM state (incl. `LLMError` from the kept
  `LLMErrorPrompt.swift`), `ModelManifest`'s LLM entry decoding,
  `BackgroundDownloadManager.DownloadType.llm/.llmUpgrade` raw cases, and the
  `AIButtonOffer` helper are inert data, kept so old installs' stored values
  still decode. The packages, the inference/service code and every user-facing
  LLM surface are gone.

## Step 4 — Apple Speech locale

`AppleSpeechTranscriptionService.loadModel` now walks
`["ar-EG", "ar-SA"]` in preference order; a locale is used only if it is in
`SFSpeechRecognizer.supportedLocales()` **and** its recogniser reports
`supportsOnDeviceRecognition`. The resolved locale is stored
(`resolvedLocaleIdentifier`) and traced. If neither qualifies: load state
`.error`, `SharedSettings().lastDictationError` is set, and the failure is
traced via `DictationTrace` — no silent failure. (Old static
`localeIdentifier = "ar-SA"` had no other callers.)

## Step 5 — Version

`Sayboard/Info.plist` and `SayboardKeyboard/Info.plist`: 1.20.0 → **1.21.0**,
build 31 → **32**. App and appex match. Version lives only in those two plists
(no MARKETING_VERSION in project.yml).

## Verification done

- Dangling-reference sweep over all Swift + project.yml for every removed
  symbol (services, packages, LLM types/views, proxy callbacks): **zero hits**,
  except a Darwin-notification name string in `Shared/Constants.swift`
  (kept constants) and folder-name strings in `LegacyModelMigration.swift`.
  This sweep is what caught the HistoryListView / AIButtonOfferCard miss (3b).
- All 7 switches over `STTEngine` inspected: each still covers all 4 cases.
  `ModelVariant`'s own switches are untouched (enum unchanged).
- Every edited Swift file has balanced braces/parens; `project.yml` parses as
  YAML, packages are now only WhisperKit, DSWaveformImage, ZIPFoundation, and
  the Sayboard target depends only on WhisperKit, DSWaveformImageViews,
  ZIPFoundation and the keyboard target.

## CI risks / things a first CI build might still trip on

1. **`.github/workflows/build-ipa.yml` was NOT edited** (per instructions).
   Its "Bootstrap llama" step still runs `scripts/bootstrap-llama.sh`, which
   reads the build number from `Shared/LlamaRuntime.swift` and downloads the
   llama XCFramework into `Packages/LlamaCpp/`. Both the script and
   `LlamaRuntime.swift` were therefore **kept** so the step still succeeds;
   the downloaded framework is simply unused now (no package references it).
   Removing that workflow step + script + LlamaRuntime is a safe follow-up
   once someone edits the workflow deliberately.
2. No local compile was possible. The riskiest edits are the SwiftUI view
   restructures in `KeyboardView`, `StandardKeyboardLayout` and
   `ExtendedKeyboardLayout` (member removal via brace matching, balance
   checked) and `SayboardApp` service wiring. If CI fails, its log will point
   at one of these first.
3. `SWIFT_TREAT_WARNINGS_AS_ERRORS` is on: now-unused symbols kept for
   persistence (e.g. `AIButtonOffer`, `LLMErrorPrompt` view, dormant
   `KeyboardState` LLM state) compile as unused-but-valid; Swift does not
   error on unused internal types, but a lint step might warn.
4. README.md still lists Parakeet/Moonshine as features (docs only, untouched).
5. The in-app Test screen (handover §18.7) was deliberately **not** done —
   it is the next step, together with pushing this branch and dispatching
   `build-ipa.yml` once a GitHub token is available.
