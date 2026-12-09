# 1.25.2 — Missing shared channel gates dictation only, never typing (branch `fix-1.25.2`, from `fix-1.25.1`)

## Why this build exists

Verified on Bola's iPhone with 1.25.1 installed via **SideStore**: Copy
Diagnostics shows `appGroup group=group.app.sayboard.shared container=nil
altGroups=none profileGroups=none`. SideStore's provisioning profile grants
**no application-groups entitlement at all**, so the App Group channel cannot
exist under a SideStore install — no resolution logic can conjure it (1.25.1's
profile-parsing source correctly reports `profileGroups=none`).

The 1.25.1 keyboard answered that with the full-screen "Shared Channel
Missing" blocker. Honest, but it also took **plain typing** away: Bola was
left without his keyboard at all until he can reinstall through AltStore
(laptop, at home). This build narrows the gate: the missing channel blocks
dictation only. Typing — the thing he needs every day — always works.

## Scope (narrow, per brief)

1. Keyboard: with the shared channel unavailable, the typing keyboard renders
   and works normally. Only the mic/dictation action is gated: tapping the mic
   shows the existing sharedChannelMissing notice, with a Got It button back
   to typing, instead of the blocker replacing the whole keyboard.
2. micDenied behaviour when the channel EXISTS is unchanged. The app-side
   sharedChannelMissing banner is unchanged. AppGroup resolution is unchanged
   (it is correct; the entitlement is genuinely absent).
3. Shared-storage features in the keyboard (clipboard history, snippets,
   learned words, settings) degrade gracefully with no container — audited,
   no code change needed (see below).
4. Version 1.25.2 (38) in both Info.plists. Bundle IDs unchanged.

## Changes

- `SayboardKeyboard/Views/KeyboardView.swift`
  - Blocker decision extracted to `SetupBlocker.fullScreenBlocker(hasFullAccess:hasSharedChannel:isMicrophoneAuthorized:)`
    (single decision point, documented). A missing channel now yields **no**
    full-screen blocker. Note the mic flag is unreadable without the
    container, so `micDenied` must not fire in that state either — it would
    blame the microphone for a missing channel. When the channel exists the
    decision is exactly 1.25.1's: fullAccessMissing → micDenied → none.
  - New notice branch in `body`, checked before the blocker: when
    `keyboardState.showSharedChannelNotice` is set, the keyboard shows the
    existing `BlockerPrompt(blocker: .sharedChannelMissing)` panel plus a
    **Got It** capsule button that dismisses back to typing, over the usual
    bottom row.
- `SayboardKeyboard/Views/Layouts/MicAnimatedButton.swift`
  - `handleTap()` is the single choke point every mic button in all three
    layouts (typing toolbar, standard, extended — all via MicButtonWithPulse)
    funnels through. With no shared channel it now: stops a live recording if
    one is somehow active (harmless; it cannot be running without the
    channel), otherwise sets `showSharedChannelNotice = true`, and returns —
    no dictation request is posted and the app is never deep-linked for a
    session it cannot answer.
- `SayboardKeyboard/KeyboardState.swift`
  - New `@Published var showSharedChannelNotice = false`.
  - `refresh()` clears the notice when the channel is present again (e.g.
    after a reinstall through a signer that entitles the group).
- `Sayboard/Info.plist`, `SayboardKeyboard/Info.plist`: 1.25.2 / 38.

## Graceful-degradation audit (item 3 — no changes needed)

Every shared-storage path the now-reachable layouts touch was checked for
nil-container safety:

- No force-unwrap of `AppGroup.containerURL` exists anywhere in Shared/,
  SayboardKeyboard/ or Sayboard/ (grep-verified).
- `SharedSettings` falls back to per-process `.standard` defaults when the
  suite is unavailable — settings, snippets and learned words keep working
  inside the keyboard process (they just don't sync with the app until the
  channel exists).
- `ClipboardHistory`: entries/record go through the same defaults fallback;
  image storage is file-based and every entry point guards on the images
  directory (`recordImage` returns nil, `imageData` returns nil, delete/clear
  use `if let`) — with no container, text history works and image capture
  quietly no-ops.
- `HistoryStore`, `TranscriptionBridge`, `DiagnosticLog` all optional-chain
  or guard the container URL.
- The suggestion engine's Arabic dictionary is a bundled file; learned words
  ride SharedSettings. Autocorrect/suggestions are unaffected.

## Tests

No test-target changes: the test bundle compiles Shared/ + the app target and
cannot see the keyboard target, and the previous `activeBlocker` logic was
likewise untested UI wiring. The decision now lives in one documented static
function (`SetupBlocker.fullScreenBlocker`) so the behaviour is auditable in
one place. Gate: the full suite must stay green at the 1.25.1 baseline
(343 tests, 0 failures).

## CI status (2026-12-09)

Code commit `99629f7` pushed on `fix-1.25.2`. CI was blocked for ~2 hours by
GitHub `macos-15-intel` runner capacity: eight consecutive dispatched jobs
(test runs 48358869502, 48362303781, 48367715805, 48370958622; build runs
48364574080, 48367724822, 48380455992; build run 48361796356 cancelled by
hand) each died queued at ~15m00s with zero steps executed — no runner ever
picked them up. The same label ran fine earlier the same day for 1.25.1, so
this was transient pool scarcity, not a code problem. An automatic
retry-dispatch loop kept re-dispatching until runners picked the jobs up.

## Release record

- **Tests:** run 48374170274, conclusion **success** — "Test run with 343
  tests in 43 suites passed", 0 failures (matches the 1.25.1 baseline
  exactly; no test-target changes in this release).
- **Build:** run 48383655823, conclusion **success** (15 steps).
- **IPA verification** (CI artifact, before publish): app
  `app.sayboard` 1.25.2 (38); keyboard appex `app.sayboard.keyboard`
  1.25.2 (38), present under `PlugIns/`; `arabic-words.txt` present in both
  app and appex; no llama framework/files anywhere in the bundle; app icon
  MD5 `206612fe316af2f30044d688f00c3a6a`, identical to 1.25.1.
- **Published:** release `sayboard-ipa-16` on branch `fix-1.25.2`
  (target commit `a92c0c8`), 2026-12-09 —
  https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-16
- **IPA:** `Sayboard.ipa`, 9,893,903 bytes,
  SHA-256 `25ca6c4abc2714598371a390e5d423bff28b74bdbc6ea19b1406fd239184b998`.
  The published asset was downloaded back and its SHA-256 matches the CI
  artifact exactly.
- **Not merged into `main`** (per the established pattern).
- **Unverifiable from here:** on-device behaviour is Bola's step — install
  1.25.2 via SideStore: typing must work immediately with no blocker; the
  mic button must show the shared-channel notice with Got It returning to
  typing. Dictation still requires an AltStore install (SideStore's profile
  grants no App Group; no code can change that).
