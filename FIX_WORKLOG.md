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
| c111015 | Typing keyboard: Gboard Arabic order, full-width rows, globe + bottom emoji/comma key removed, scan button, clipboard panel |
| c111015 | Clipboard history: pinned items, image capture, 50-item unpinned cap |
| c111015 | Keyboard size control (Compact/Standard/Large/Extra Large) in app Keyboard settings |
| c111015 | Scan deep link: keyboard button opens the app on the Scan Text screen |
| f54d617 | Qwen trial restored from origin/main (LlamaCpp package, LLM services/coordinator, Models → Text Processing tab, AI button + action panel in the typing keyboard); offered = all four Qwen variants, successors nil |
| f54d617 | Version 1.23.0 (build 34), both Info.plists |
| f54d617 | Catalog tests updated for the Apple-only speech catalog (ranking/capability/neural-engine/recommendation/language-settings suites rewritten honestly, incl. a legacy-selection migration test) |

## Verification (2026-12-09)

- Simulator tests, run 48300819024: **success — 375 tests in 45 suites, 0 failures**
  (the previous run's only 3 issues were ModelEntryDiskReserveTests fixtures naming the
  removed "parakeet" engine; fixtures now use a valid engine — the tests cover disk-reserve
  math, not engines). The 8 stale failures from the 1.21/1.22 baseline are gone: the
  catalog suites were rewritten for the Apple-only catalog. Two compile fixes were needed
  along the way: ModelLoadState/TranscriptionResult moved out of the deleted WhisperKit
  service, and localizedDownloadError/unloadForLLMProcessing restored for the LLM stack.
- Build IPA, run 48302000465: **success** on the first attempt.
- IPA checked by hand: keyboard appex present; app and appex both **1.23.0 (34)**;
  RequestsOpenAccess true; microphone and speech-recognition usage descriptions present;
  background audio mode present; llama.framework embedded (the Qwen stack).
- Release `sayboard-ipa-12` published on `fix-1.23.0`; the published asset was downloaded
  back and its SHA-256 matches the CI artifact byte-for-byte:
  `6be7199a1ec1608e0a4c11d029ad393a86dd733dcaae63dc287411d8e0ec5160`, 7,319,728 bytes
  (larger than 1.22.0 because llama.cpp is back in, for the Qwen trial).

## Notes / honest limits

- Qwen: all four Qwen variants offered, each an explicit download only; every
  `successor` is nil so the old auto-upgrade download can never fire. Gemma/Llama/SmolLM
  cases remain in the enum only so old saved selections decode; they are not offered.
- Clipboard capture happens when the keyboard opens / while visible (toolbar tap also
  refreshes) — iOS gives keyboards no background pasteboard monitoring.
- Scan: the keyboard button deep-links the app and the app presents the Scan Text screen
  as a sheet on arrival; scanned text returns via "Send to Keyboard" (TranscriptionBridge),
  the same path dictation uses.
- Keyboard size: persisted scale (0.85/1.0/1.15/1.3) read by KeyboardMetrics, so it
  scales heights and every kbScaled key dimension; applies when the keyboard next opens.
