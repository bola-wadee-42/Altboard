# Altboard 1.24.0 worklog

Branch: `fix-1.24.0` (from `fix-1.23.0`, the shipped 1.23.0 / build 34).
Release target: **1.24.0 (build 35)**, tag `sayboard-ipa-13`.
Not compiled locally (no Xcode) — verification via GitHub Actions test + build workflows.
Test baseline: 375/375 (1.23.0).

## Bola's scope (from his on-device test of 1.23.0)

1. Fix the horizontal shift/clipping: keyboard content sits slightly right, leftmost
   letter keys look slightly clipped, a gap on one side. Audit all horizontal
   geometry; every row spans the true width with symmetric minimal insets.
2. Remove Qwen/LLM entirely (it makes the app feel heavy) + one-time cleanup on
   app launch deleting his downloaded Qwen model files. Clipboard history,
   settings and snippets must survive.
3. Collapse the toolbar: one grid/menu button opens a tools panel with all the
   tool actions; only the dictation mic stays visible in the toolbar.
4. Typing smoothness pass: keyboard has felt laggy while typing since the
   beginning (not Qwen). Audit per-keypress costs and fix concretely.

## Findings

### Item 1 — geometry audit (TypingKeyboardLayout)
- Hosting controller is pinned leading/trailing/bottom, full width — not the cause.
- Letter/number rows total `width − 6` (3 pt side insets) — symmetric, and the
  1.23 "don't reserve delete width on rows 1–2" math checks out (every row totals
  width − 6). Not the cause either.
- **Root cause A: the toolbar overflows the screen.** Its fixed-width buttons sum
  to 6×40 + 52 (mic) + 46 (delete) + 7×6 gaps = **380 pt > 375 pt** (iPhone SE 2
  width) at scale 1.0 — worse at larger keyboard-size settings. An over-wide
  HStack in a centre-aligned VStack clips at both ends; in Bola's photo the
  toolbar delete key is half off the right edge and the emoji button is flush
  against the left edge.
- **Root cause B: inconsistent side insets.** Letter/number rows use 3 pt side
  insets; the toolbar and the bottom row use **zero** — so the ؟123 key and the
  blue return circle sit flush against (and visually eaten by) the screen edges
  while the letter rows float 3 pt in. Mixed insets across rows read as a
  sideways shift.
- Fix: one shared `edgeInset` (3 pt, scaled) applied to every row — toolbar,
  number row, letter rows, bottom row, panels, emoji strip — and the toolbar
  collapse (item 3) removes the overflow entirely (grid button + mic + delete
  ≈ 138 pt, no Spacer needed).

### Item 4 — per-keypress cost audit
Verified by reading the typing path end to end (VC → proxy → layout → KeyButton):
- **FIXED — `kbScaled` did a UserDefaults lookup per access.** `KeyboardMetrics.userScale`
  read the App Group defaults on every evaluation, and `kbScaled` is evaluated
  hundreds of times per layout pass (every key's width/height/font/corner radius,
  in body code and button styles). The scale is now cached and refreshed only when
  the keyboard appears or the size setting changes (`KeyboardMetrics.refreshScale()`).
- **FIXED — clipboard capture ran in full on every keyboard appearance.**
  `KeyboardClipboard.refresh` re-encoded the pasteboard image to PNG (megabytes for
  a screenshot) just to hash-check it was already saved, and decode/re-encoded the
  whole history in `record()` even when nothing had changed — main-actor work inside
  the opening animation, plus two @Published array assignments re-rendering the
  layout. Capture is now gated on `UIPasteboard.changeCount`, and the state arrays
  are only published when their contents actually differ.
- **FIXED — snippets were re-read from UserDefaults on every snippet-panel render**
  (`SharedSettings()` + `synchronize()` + filter, twice per render via the computed
  property). They are now loaded once per appearance into `KeyboardState.snippets`.
- **Verified NOT problems:** no disk I/O or logging on the keypress path
  (DiagnosticLog is compiled out of Release; the insert path is two lines);
  no timers publishing during typing (PingValidator is a one-shot at appearance;
  level polling runs only while recording, in the recording branch); no shadow/blur
  on typing keys (flat fills; the only shadow is on the unused-in-typing callout);
  letter rows come from stored static arrays; GlyphPath is not used for letters
  (letters/numbers render as Text; the path is only for a few symbols).
- Item 2 also shrinks the extension: the llama framework and the whole LLM stack
  are out of the binary the extension shares the app group with.

### Item 3/6 — toolbar collapse + in-keyboard size control
- Toolbar is now: tools (grid) button, mic, delete (~150 pt — the overflow is gone).
- Tools panel (3×2 grid of tiles, same panel height/style): Emoji, Clipboard
  (Full Access only), Snippets, Scan Text, Settings, Size. Choosing a destination
  swaps the tools panel for that panel in place; Scan/Settings open the app and
  close the panel.
- Size tile shows the current preset name and cycles Compact → Standard → Large →
  Extra Large, writing `SharedSettings.keyboardSizeScale` (the exact App Group
  setting the app picker writes), refreshing the metrics cache, publishing the new
  scale (re-render) and re-applying the VC height constraint via the new
  `KeyboardProxy.keyboardSizeChanged` — the resize is live, no reopen needed.

## Commits

| e5c8cce | Remove Qwen/LLM stack entirely: LlamaCpp package, LLM services/coordinator, Models → Text Processing tab, AI Text Processing settings link, keyboard ✨/LLM panel/proxy wiring, LLM test suites; one-time launch cleanup (LegacyLLMCleanup) deletes Application Support/LLMModels and resets the LLM flags |
| 8b4c384 | Typing layout: one shared edge inset for every row; toolbar collapsed to tools grid button + mic + delete; tools panel (Emoji/Clipboard/Snippets/Scan/Settings/Size); in-keyboard size control cycling the shared presets with live height re-application |
| b091636 | Performance: cached keyboard size scale; clipboard capture gated on pasteboard changeCount, history published only on change; snippets loaded once per appearance into KeyboardState |
| 98b1ce5 | Version 1.24.0 (build 35), both Info.plists; this worklog |
| (this commit) | Worklog: verification record |

## Verification (2026-12-09)

- Simulator tests, run 48305773033: **success — 328 tests in 41 suites, 0 failures.**
  (1.23.0's baseline was 375/45; the difference is exactly the deleted LLM test
  suites — ChatTemplate, LLMActionSelection, LLMGenerationBudget — removed with
  the feature. No speech/catalog test changed.)
- Build IPA, run 48307891955: **success** on the first attempt.
- IPA checked by hand: keyboard appex present; app and appex both **1.24.0 (35)**;
  RequestsOpenAccess true; microphone and speech-recognition usage descriptions
  present; background audio mode present; **no llama framework anywhere** in the
  bundle (there is no Frameworks directory at all now).
- Release `sayboard-ipa-13` published on `fix-1.24.0`; the published asset was
  downloaded back and its SHA-256 matches the CI artifact byte-for-byte:
  `3aa0782a2a8d9058935ffa6167c9d76c9afec3f8b3764776c5c965877db333ef`, 4,870,764 bytes
  (down from 7,319,728 in 1.23.0 — the llama stack is out).

## Notes / honest limits

- The one-time cleanup runs when the APP is next opened (app `init`), not from
  the keyboard: the model files live in the app's own Application Support, and
  opening the app once after installing is also how he would check Models anyway.
  It is flag-guarded to run exactly once and marks itself done before deleting,
  so a failure can never become a retry loop.
- Inert LLM types/keys stay in Shared (LLMConstants, LLMBridge, SharedSettings
  llm* properties, manifest LLM entry decoding) purely so saved data from the
  trial decodes — nothing reads them for behaviour, and KeyboardState's inert
  llm* mirrors were left as the 1.22.0 clean state had them.
- Live resize from the in-keyboard size tile: the layout re-renders at the new
  scale immediately and the view controller re-applies its height constraint in
  the same tap. If a future iOS quirk ever ignored the constraint change, the
  brief's fallback applies — the new size would simply take effect on next open,
  because the setting itself is already written.
- Simulator tests cannot verify the visual centering, the tools panel feel or
  typing smoothness on the real phone — only Bola's iPhone can.
