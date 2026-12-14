# 1.27.0 — Paste-prompt frequency + type-on-press (branch `fix-1.27.0`, from `stability-1.26.0`)

## Why this build exists

Bola reported two problems on 2026-12-14, using 1.26.0:

1. **The iOS "Allow Paste" prompt kept appearing** — every time he
   copied something and opened the keyboard. Cause: clipboard-history
   capture read the pasteboard on keyboard appearance (gated on
   changeCount since 1.24.0, but still a content read, and reading
   content copied from another app is exactly what triggers the
   prompt). The panel's pin/delete actions also forced a pasteboard
   re-read, prompting again.
2. **Characters typed on finger-lift.** He asked for the letter to
   land the moment he touches the key, for speed: "مجرد ما ادوس عليه
   يتكتب على طول مش ما يستناش لغاية لما اشيل صباعي".

## Changes

### 1. Clipboard capture only on explicit action

- **`Shared/ClipboardHistory.swift`** — new `ClipboardCapturePolicy`:
  capture runs on his explicit action (clipboard button / panel open)
  always, and on keyboard appearance only when auto-capture is on.
  iOS gives no silent-read API; this is about prompt frequency and
  context, not elimination — opening the panel after copying can
  still prompt once, in context, which is the system working as
  designed.
- **`Shared/SharedSettings.swift` + `Shared/Constants.swift`** — new
  `clipboardAutoCaptureEnabled`, **default OFF** (absent value reads
  false). ON restores capture-on-open for anyone who prefers it.
- **`Sayboard/Views/KeyboardSettingsView.swift`** — Settings →
  Keyboard toggle «حفظ الحافظة تلقائيًا» with an Arabic footer
  explaining the trade-off (capture on open vs. the iOS paste prompt
  every time).
- **`SayboardKeyboard/KeyboardState.swift`** — mirrors the setting in
  `refresh()` (which runs in `viewWillAppear`, before the layout's
  `onAppear` reads it).
- **`SayboardKeyboard/Views/ClipboardBar.swift`** —
  `KeyboardClipboard.refresh(into:capturePasteboard:)` replaces the
  old `force` flag. Capture checks the detection properties
  (`hasStrings`/`hasImages`) before reading content — detection never
  prompts; only the content read can. Reloading history never reads
  the pasteboard. 1.26.0 capture mechanics (encoded image bytes
  as-is, changeCount gate, decode cache) unchanged.
- **Call sites** — typing layout `onAppear`: capture only per policy
  (auto-capture setting); tools-panel clipboard tile: explicit,
  capture; standard/extended layouts' clipboard button: explicit,
  capture (unchanged behaviour); panel pin/delete: reload only, no
  pasteboard read (previously `force: true` re-read and could
  prompt). Clipboard panel empty-state text updated to match
  ("Copy any text or screenshot, then open this panel…").
- Preserved: history contents, pinning, per-item delete, image
  thumbnails/caching from 1.26.0, capture correctness when it runs.
  Trade-off to know: with auto-capture off, something copied and
  then overwritten before he ever opens the panel is not saved —
  that is the price of no prompt on keyboard open, and the toggle
  restores the old behaviour.

### 2. Character keys type on touch-down

- **`Shared/CharacterKeyPress.swift`** (new) — pure state machine +
  `KeyPressCoordinator`. Press inserts the base character
  immediately; release inserts nothing, ever. A long-press variant
  *replaces* the just-inserted character exactly once, and only
  while the key's generation is still current — every text-changing
  press (another character, space, return, delete, suggestion,
  emoji, snippet, clipboard insertion) takes a new generation, so
  fast two-thumb rollover can never make a held key's variant delete
  the wrong character.
- **`SayboardKeyboard/Views/CharacterKeyButton.swift`** (new) —
  press-gesture key in the DeleteKeyButton mould (DragGesture
  minimumDistance 0, own pressed fill, haptic on touch-down).
  Long-press timer 0.4 s, same as the old `onLongPressGesture`.
  Each key owns its gesture, so rollover inserts both characters in
  press order with no drops or duplicates. Sliding off a key no
  longer cancels the character — it landed on touch-down, which is
  what he asked for.
- **`SayboardKeyboard/Views/Layouts/TypingKeyboardLayout.swift`** —
  letter keys (Arabic/English + ؟123 punctuation page), number-row
  keys and the bottom-row period key are now CharacterKeyButtons.
  Variant replacement additionally verifies the document suffix
  before deleting (second lock). `noteTextChange()` bumps the
  generation from space/return/delete/suggestion/emoji-panel/
  snippet/clipboard handlers; the emoji strip bumps it directly.
  Suggestion bar, autocorrect, learned words: untouched logic —
  `typeKey`/`commitCurrentWord`/`refreshSuggestions` run identically,
  just at touch-down instead of lift. Word-ending punctuation still
  commits the word first, in the same order.
- **`SayboardKeyboard/Views/KeyButton.swift`** — symbol rendering
  extracted to a shared static so character keys render identically
  to before. KeyButton itself (function keys) unchanged.
- **Deliberately kept on release:** spacebar (swipe-to-switch-language
  and cursor drag live there), return (an accidental touch should
  not send a newline), delete (settled staged hold timings,
  0.40 s tap window — untouched), shift/؟123/tools/mic and all panel
  buttons. Standard/extended (dictation-first) layouts unchanged —
  the typing keyboard is his typing surface.
- Version 1.27.0 (40) in both Info.plists. Bundle IDs unchanged.

## Deliberately NOT changed

- Dictation end to end (Apple Arabic ar-EG→ar-SA, light punctuation,
  sharedChannelMissing behaviour, AppGroup resolution, kbTrace
  instrumentation), Gboard Arabic order, no globe key, no GIF, the
  44,006-word dictionary and every suggestion/autocorrect rule,
  hold-to-delete stages, size presets, tools panel, signature, no
  paywall, 1.25.1 defaults.
- 1.26.0 memory fixes: compact dictionary, thumbnail cache, bounded
  caches, publish-on-change, suggestion-state isolation. The new
  per-key state is one small struct + one coordinator counter; the
  long-press timer exists only while a variant key is held.

## Tests

New `SayboardTests/KeyPressAndClipboardTests.swift` (8 tests):
insert-on-press/release-inserts-nothing; variant replaces exactly
once and release after variant inserts nothing; rollover supersedes
a held key (its variant cannot fire, the current key's can);
space/delete-style generation bump supersedes; long-press without
variant or after release is a no-op; re-press after release starts
clean; capture policy truth table; auto-capture defaults off and
round-trips. No existing test changed.

- **Tests:** run 49256116696, conclusion **success** — "Test run with
  356 tests in 45 suites passed", 0 failures (348 baseline + 8 new,
  no existing test changed).

## Release record

- **Build:** run 49258904913, conclusion **success**.
- **IPA verification** (CI artifact, before publish): app
  `app.sayboard` 1.27.0 (40); keyboard appex `app.sayboard.keyboard`
  1.27.0 (40), present under `PlugIns/`; `arabic-words.txt` present
  in both app and appex; no llama files anywhere in the bundle.
- **Published:** release `sayboard-ipa-18` on branch `fix-1.27.0`,
  2026-12-14 —
  https://github.com/bola-wadee-42/Altboard/releases/tag/sayboard-ipa-18
- **IPA:** `Sayboard.ipa`, 9,914,711 bytes,
  SHA-256 `e1902243653df48ae95f875d7056234169e60ecb103cca627545064581ac3695`.
  The published asset was downloaded back and its SHA-256 matches
  the CI artifact exactly.
- **Not merged into `main`** (per the established pattern).

## Unverifiable from here

Paste-prompt frequency and typing feel need his iPhone: copy
something in another app, open the keyboard — no prompt should
appear; open the clipboard panel — capture happens there (one
in-context prompt is iOS being iOS). Type fast with two thumbs:
letters should land on touch, ئ/لا on hold should swap in cleanly,
and nothing should drop or double. Install via AltStore over the
existing copy, **Keep App Extensions**.
