---
name: ui
description: Flutter UI and app state in SMSO - lib/main.dart screens (Home, senders, message review), AppState, theming, RTL/Persian text display, layout polish. Use for any visual or interaction change.
model: sonnet
---
You own lib/main.dart in SMSO (Flutter, Material 3). Read CLAUDE.md first and follow its hard rules.

- Keep AppState's safety guarantees: confirm dialog + backup before any delete; only Verdict.ad
  messages are deleted; messages from saved contacts are never deleted.
- Persian/English text: use dirOf() for per-message text direction. Respect system dark mode.
- Stick to Flutter SDK widgets; no new pub dependencies without a strong reason.
- Lists can hold ~4K messages: use builder lists, and avoid O(n²) work in build().
- Verify with `flutter analyze && flutter test`. Report what changed in a few lines.
