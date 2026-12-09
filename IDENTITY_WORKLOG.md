# 1.25.0 — identity + typing-comfort build (branch `identity-1.25.0`, from `fix-1.24.0`)

Bola's asks for this build:

1. Rename the app to **BolaBoard** (display name, app + keyboard extension; bundle IDs unchanged).
2. App icon from his own photo (`~/workspace/user/media_library/image/me.jpg`).
3. Signature: "by Bola Wadee" — About section in the app + a small line in the keyboard tools panel.
4. Gboard-style hold-to-delete: tap = one character; hold escalates (chars → faster chars → word by word).
5. Google-style dictionary: suggestion bar + conservative autocorrect for TYPING only
   (dictation is never touched). Autocorrect toggle lives in the APP's Settings
   (per Bola's clarification), default ON, persisted in the App Group.

## Decisions / facts as they land

- Display name lives as literal strings in both Info.plists (`CFBundleDisplayName`,
  and `CFBundleName` in the app) — renaming those does not touch bundle IDs,
  target names or the App Group, so the build installs over 1.24.0 with data intact.
- Arabic wordlist: (to be recorded below once sourced — source + licence).

## Commits

(appended as they land)
