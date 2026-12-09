# Altboard 1.23.0 worklog

Branch: `fix-1.23.0` (from `ui-1.22.0`, the shipped 1.22.0 / build 33).
Release target: **1.23.0 (build 34)**, tag `sayboard-ipa-12`.
Not compiled locally (no Xcode) — verification via GitHub Actions test + build workflows.

## Bola's scope (from his on-device test of 1.22.0)

1. Gboard Arabic letter order (his Android screenshot): row1 ض ص ث ق ف غ ع ه خ ح ج,
   row2 ش س ي ب ل ا ت ن م ك ط (visual LTR), row3 ذ ء ؤ ر ى ة و ز ظ د + delete.
   (Task brief lists rows in RTL reading order; the arrays in code are visual LTR,
   matching both his screenshot and the previous layout's convention.)
   ئ/لا leave row 3; ئ goes on long-press of ي, لا on long-press of ل.
2. Full-width letter rows (no reserved-but-empty delete-key space on rows 1–2).
3. Emoji from one place only: bottom emoji/comma key removed; toolbar emoji button
   (single tap) is the only panel entry; the frequent strip stays; ، stays on the
   symbols (؟123) page — it is already its first key.
4. Globe key removed from the typing bottom row; spacebar widens.
5. Apple-only speech: WhisperKit package + Whisper/Parakeet/Moonshine variants removed;
   saved selections migrate to Apple Arabic.
6. Qwen trial: restore the LLM stack from origin/main, offering ALL FOUR Qwen variants
   (3 0.6B 551 MB, 3.5 0.8B 562 MB, 3.5 2B 1540 MB, 3 1.7B 2165 MB) as individual
   explicit downloads (Bola's updated decision, 2026-12-09). Gemma/Llama/SmolLM stay
   out, and every `successor` is nil so the old auto-upgrade path can never download
   a model behind his back.
7. Keyboard size control (persisted scale, app Keyboard settings).
8. Real clipboard history: pinned items, images, capture while keyboard is in use.
9. Scan Text button in the keyboard toolbar → deep link into the app's scan flow.

## Commits

(appended as they land)
| c111015 | Apple-only speech: WhisperKit package + Whisper/Parakeet/Moonshine variants removed, ModelDownloadService reduced to an always-ready Apple shim, saved selections migrate to Apple Arabic |
| (pending) | Typing keyboard: Gboard Arabic order, full-width rows, globe + bottom emoji/comma key removed, scan button, clipboard panel |
| (pending) | Clipboard history: pinned items, image capture, 50-item unpinned cap |
| (pending) | Keyboard size control (Compact/Standard/Large/Extra Large) in app Keyboard settings |
| (pending) | Scan deep link: keyboard button opens the app on the Scan Text screen |
| (pending) | Qwen trial restored from origin/main (LlamaCpp package, LLM services/coordinator, Models → Text Processing tab, AI button + action panel in the typing keyboard); offered = all four Qwen variants, successors nil |
| (pending) | Version 1.23.0 (build 34), both Info.plists |
| (pending) | Catalog tests updated for the Apple-only speech catalog (ranking/capability/neural-engine/recommendation/language-settings suites rewritten honestly, incl. a legacy-selection migration test) |
