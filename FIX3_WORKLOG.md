# 1.25.1 — SideStore shared-channel fix + cleanup (branch `fix-1.25.1`, from `identity-1.25.0`)

## Why this build exists

Verified on Bola's iPhone: 1.25.0 installed via **SideStore** has a dead shared
channel — Copy Diagnostics shows `appGroup group=group.app.sayboard.shared
container=nil altGroups=none`. SideStore did not inject ALTAppGroups into
Info.plist, so `AppGroup.identifier` fell back to the base name, which has no
container under SideStore's signing. The keyboard then read
`isMicrophoneAuthorized=false` forever and showed a misleading "Microphone is
disabled" panel even though the iOS mic permission was ON. Under AltStore the
same build works (ALTAppGroups present, container resolves). Bola is away from
home and will install this build ONLY via SideStore, so the fix must make the
SideStore install work — and fail honestly when it can't.

## Scope

Original brief (items 1–4):
1. Rename leftover user-facing "Altboard" → "BolaBoard" in Swift sources; fix
   the SupportLinks issue URL and the PaywallView source-code URL to
   github.com/bola-wadee-42/Altboard.
2. AppGroup resolution: add the embedded provisioning profile
   (`embedded.mobileprovision` → Entitlements → `application-groups`) as a
   resolution source between ALTAppGroups and the base-name fallback, with a
   pure testable parser + unit tests; diagnostics report `profileGroups=`.
3. Honest blocker when the shared channel is missing: keyboard SetupBlocker
   case (before micDenied) + matching app banner in MainTabView. Never blame
   the microphone for a missing container.
4. Version 1.25.1 (37).

Expanded scope (user, same build — audit-and-cleanup around the settled
feature set; no rewrite):
5. Remove the dictation paywall/allowance lock so dictation can NEVER lock;
   remove PaywallView / PurchaseSection entry points.
6. Remove dead model-era machinery: noModel / modelRemovedByUpdate keyboard
   blockers, parakeetV3NeedsRedownload, provably unreferenced files.
7. Audit cleanup defaults: light end-punctuation ON; filler removal / repeat
   collapse / word-changing cleanup OFF by default; autocorrect + suggestion
   bar stay ON.
8. Rewrite README.md for BolaBoard as it now is.

## Audit findings (before changes)

- The lock's single source is `SharedSettings.isDictationLocked`
  (`StoreBuild.isEnabled && allowance.isExhausted`); StoreBuild is only
  enabled in the AppStore config, so the shipped sideload IPA could not lock
  in practice — but MainTabView computed its own copy of the check, and the
  keyboard carried a full locked UI (label, mic-button branch, Darwin
  observer). Removal plan: hard-disable the source property to constant
  `false`, delete the keyboard locked UI + observer, delete the app banner
  case and the paywall entry points (PaywallView, PurchaseSection,
  purchaseScreen modifier). `DictationAllowance` / entitlement types stay
  (inert, still covered by their tests) — documented under item 5 below.
- Model machinery: `ModelDownloadService` is already a stub (Apple Arabic
  always `.downloaded`, downloads are no-ops), so `hasUsableModel` is
  effectively always true — yet the keyboard could still strand a fresh
  install on the noModel blocker before the app ever synced the flag, and
  `parakeetV3NeedsRedownload` was a permanently-false flag feeding the
  modelRemovedByUpdate blocker. Both keyboard blockers go; the app banners
  for them go too.
- Deletion candidates checked by reference search:
  - `Shared/LLMBridge.swift` — LLMRequest/LLMBridge referenced nowhere else.
    DELETE.
  - `Sayboard/Services/ModelManifest.swift` + `ModelDiskReserve.swift` —
    ModelManifest/ManifestFetcher/ModelEntry/LLMModelEntry referenced only by
    ModelEntryDiskReserveTests; ModelDiskReserve only by ModelManifest.swift
    and that test. `ManifestError` is still type-checked in
    DownloadErrors.swift, so the enum moves there. DELETE both files + the
    test file; remove the now-orphaned `ModelServer` enum from
    ModelVariant.swift (only ManifestFetcher used it).
  - `Sayboard/Services/R2ModelDownloader.swift` — NOT dead: the file now
    contains only the `R2DownloadError` enum, still used by
    BackgroundDownloadManager(+Processing), DownloadErrors and tests. KEPT.
  - `BackgroundDownloadManager`, `ModelStorageManager` — still referenced by
    the app; KEPT.
- Defaults audit (SharedSettings.dictationCleanupOptions + DictationCleanup
  .Options + CleanupSettingsView @AppStorage defaults all agreed): spoken
  commands ON, filler removal ON, repeat collapse ON, Arabic tidy ON,
  western digits OFF, end punctuation ON. Settled behaviour is end
  punctuation ONLY — see "Defaults changed" below.
- Version storage: this project keeps the version as literals in the two
  Info.plists (CFBundleShortVersionString / CFBundleVersion) — project.yml
  has no MARKETING_VERSION/CURRENT_PROJECT_VERSION (the 1.25.0 bump commit
  00c7178 edited the plists). The bump follows the established pattern.

## Defaults changed (item 7)

Applied where no value was ever stored (fresh state / never toggled):
- Spoken commands (spokenCommands): ON → **OFF** (it rewrites spoken words
  like "نقطة"/"امسح" into punctuation/actions — word-changing).
- Filler removal (removeFillers): ON → **OFF**.
- Repeat collapse (collapseRepeats): ON → **OFF**.
- Arabic tidy (tidyArabic): ON → **OFF** (drops tatweel / respaces text).
- End punctuation (endPunctuation): ON — unchanged (the one settled cleanup).
- Western digits (westernDigits): OFF — unchanged.
- Autocorrect / suggestion bar: ON — unchanged (per 1.25.0).

## Changes

### Item 1 — Rename
- `sed 's/Altboard/BolaBoard/g'` over all Swift sources in `Sayboard/`, `SayboardKeyboard/`, `Shared/` (42 occurrences: UI strings, banners, tutorials, settings text, keyboard labels, comments).
- `SupportLinks.swift`: issue URL hand-fixed to `https://github.com/bola-wadee-42/Altboard/issues/new` (the sed had produced a wrong path). `support@altboard.app` left as-is (live mailbox name, not branding).
- MainTabView new-name banner now reads "We're Now BolaBoard" / "…look for BolaBoard".
- PaywallView.swift (which held the other wrong GitHub URL) was deleted under item 5 instead of being fixed.

### Item 2 — AppGroup profile source (`Shared/Constants.swift`)
- `AppGroup.profileGroups`: groups parsed from the current bundle's `embedded.mobileprovision`.
- `AppGroup.parseProfileGroups(from: Data) -> [String]`: pure function — lossy UTF-8 decode, slice `<?xml`…`</plist>` (with an ordering guard), `PropertyListSerialization`, Entitlements → `application-groups`; any malformed input → `[]`.
- Resolution order: ALTAppGroups (exact → contains "sayboard" → first) → profile groups (exact → contains "sayboard" case-insensitive → first) → base name. Picking factored into a `pickGroup` helper.
- `diagnosticsSummary` now appends `profileGroups=<list|none>`.
- Tests: `SayboardTests/AppGroupProfileTests.swift` — CMS-garbage-wrapped plist extraction, multiple groups in order, malformed inputs (empty, plain text, binary, non-dict plist, truncated) → `[]`, profile without the entitlement → `[]`.

### Item 3 — Honest blockers
- Keyboard (`KeyboardView.swift`): `SetupBlocker.sharedChannelMissing` added (triangle icon; message: install is missing the shared channel, reinstall choosing Keep App Extensions; button "Open BolaBoard" → `DeepLink.settingsURL`). `activeBlocker` checks it after full access and **before** micDenied, driven by new `KeyboardState.hasSharedChannel` (`AppGroup.containerURL != nil`, refreshed in `refresh()`).
- App (`MainTabView.swift`): `SetupBanner.sharedChannelMissing` with equivalent wording, checked in `banner(for:)` after the new-name notice and before the microphone check; single "Got It" dismiss action.

### Item 4 — Version
- Both Info.plists → `1.25.1` / `37`. (project.yml carries no version settings — see audit note.)

### Item 5 — Paywall/lock removal
- `SharedSettings.isDictationLocked` → constant `false` (documented). The allowance types stay for saved-data decoding and their unit tests.
- Deleted `Sayboard/Views/PaywallView.swift` and `Sayboard/Views/PurchaseSection.swift`; removed `PurchaseSection()` from SettingsView (was `#if APPSTORE`-gated anyway).
- MainTabView: removed the `.purchaseScreen` modifier, `isPurchaseScreenPresented`, the `.purchaseScreenRequested` observer, the entitlementStatus onChange, MainTabView's own `isDictationLocked` + the `@AppStorage` entitlement/freeWords properties, and the `.freeDictationUsedUp` banner case.
- Keyboard: removed `KeyboardState.isDictationLocked` + `syncDictationLock()`; the DictationLockedLabel branch in KeyboardChrome; the locked branch in MicAnimatedButton.handleTap; the dictation-lock Darwin observer + `openUnlockLink()` in KeyboardViewController; deleted `SayboardKeyboard/Views/DictationLockedLabel.swift`.
- Removed the two now-dead `isDictationLocked` guards in SayboardApp.tryStartDictation and SpeechRecognitionService.setupDictationObservers.

### Item 6 — Dead model machinery
- Keyboard blockers `.noModel` / `.modelRemovedByUpdate` removed (enum + activeBlocker branch); app banner cases removed likewise, plus the `.dictationFailedNoModel` observer and the modelsHost deep-link banner set.
- `KeyboardState`: removed `hasUsableModel` and `parakeetV3NeedsRedownload`; removed the orphaned `SharedKey.parakeetV3NeedsRedownload` constant.
- Deleted files: `Shared/LLMBridge.swift`, `Shared/LlamaRuntime.swift` (its only reader was the deleted LLMModelEntry), `Sayboard/Services/ModelManifest.swift`, `Sayboard/Services/ModelDiskReserve.swift`, `SayboardTests/ModelEntryDiskReserveTests.swift`. `ManifestError` moved verbatim into `DownloadErrors.swift` first (still type-checked there). `ModelServer` removed from `Shared/ModelVariant.swift`.
- ModelsView: removed the dead `noModelBanner` + `hasAnyDownloadedModel` (could never display — Apple Arabic is always "downloaded"). The tab now only presents the Apple Speech state card.
- Kept (load-bearing): SetupChecklist/OnboardingProgress model plumbing, ModelDownloadService stub, BackgroundDownloadManager, ModelStorageManager, R2ModelDownloader.swift (holds the still-used R2DownloadError).

### Item 7 — Defaults
- See "Defaults changed" above: spokenCommands, removeFillers, collapseRepeats, tidyArabic changed ON → OFF in `SharedSettings.dictationCleanupOptions`, `DictationCleanup.Options`, and `CleanupSettingsView`. endPunctuation stays ON; westernDigits stays OFF; autocorrect + suggestion bar stay ON.

### Item 8 — README
- `README.md` rewritten: BolaBoard as it now is — settled features, how the app↔keyboard handoff works, SideStore/AltStore install with Keep App Extensions, the Copy Diagnostics path and how to read the `appGroup` line, XcodeGen + workflow build flow, version-bump location. All Sayboard/Altboard-era content (App Store badge, Whisper/Moonshine/Parakeet engines, LLM processing, 90+ languages) removed.

## Release record

- **Tests**: CI run 48350305295 (test.yml, branch `fix-1.25.1`) — **343 tests in 43 suites, all passed**. Baseline math: 347 (1.25.0) − 8 tests in the deleted ModelEntryDiskReserveTests suite + 4 new AppGroupProfileTests = 343. Two earlier runs failed and were fixed: run 48345940189 (two missed `syncDictationLock()` call sites in KeyboardViewController — compile error) and run 48346476503 (one stale test expectation, "Update Altboard…" → "Update BolaBoard…", a direct consequence of the item-1 rename).
- **Build**: CI run 48352829240 (build-ipa.yml) — success.
- **IPA verification** (CI artifact, unzipped and inspected): app `app.sayboard` **1.25.1 (37)**; keyboard appex `app.sayboard.keyboard` **1.25.1 (37)** and present under PlugIns; `arabic-words.txt` present in both the app and the appex; **no llama framework** anywhere in the bundle; app icon byte-identical to 1.25.0 (AppIcon60x60@2x.png MD5 `206612fe316af2f30044d688f00c3a6a` in both IPAs).
- **Release**: https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-15 — tag `sayboard-ipa-15` on branch `fix-1.25.1`, title "BolaBoard 1.25.1 (sayboard-ipa-15)", IPA attached.
- **IPA**: 9,892,041 bytes, SHA-256 `10f8ba4d19e102617713cc342732ba682e46388221501a16b5e5b78b71198fb1`. The published asset was downloaded back and its SHA-256 matches the CI artifact exactly.
- **Not merged into main** (per brief). Branch `fix-1.25.1` is the release branch.
- **Still to verify on the phone** (cannot be checked from CI): install via SideStore with Keep App Extensions, open the app once, Copy Diagnostics should show a non-nil `container=` and the new `profileGroups=` list; dictation end-to-end. If the container is still nil, the new "Shared Channel Missing" blocker/banner will say so plainly.
