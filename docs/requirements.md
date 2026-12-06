# Requirements

## User need

- About 4,000 SMS on one Android phone, most of them ads (Persian and English).
- Classify them automatically, but the user double-checks before anything is deleted.
- Manual cleanup is too slow.

## Functional

- F1. Read all SMS on the device (READ_SMS). Read saved contacts (READ_CONTACTS) for protection.
- F2. Classify each message as ad, unsure, or keep. Modes: Rules, Model, Both.
- F3. Rules: hand-written signals for Iranian panel senders, opt-out text, links, ad words,
  and negative signals for codes, bank transactions, and personal numbers.
- F4. Model: on-device naive Bayes trained on the user's own labels (at least 10 ad and 10 keep).
  The sender address is a feature.
- F5. Thresholds: ad at or above 0.5, keep at or below 0.3, unsure in between (0.3 to 0.5).
  User labels override the computed verdict.
- F6. Review tabs Ad / Unsure / Keep. Sender cards expand to their messages, with search.
  Per-message thumbs. Sender-level *All ads* and *Keep all*. Home shows stat cards that open the review.
- F7. Delete only messages with verdict ad (never saved contacts), after a confirm dialog.
- F8. Write a JSON backup before every delete. *Restore last deletion* re-inserts the last backup.
- F9. Become the default SMS app for the delete, and store incoming SMS while it is default.
  The user switches back with a button.
- F10. Saved contacts are always keep and never deleted, whatever the label or score. Numbers are
  matched on their last 10 digits.

## Non-functional

- N1. Privacy: no internet permission in the release build. Messages, labels, backups, and the
  model never leave the phone. The model is trained on the phone only.
- N2. Safety: no deletion without a confirm and a prior backup.
- N3. Public repo holds no SMS data, labels, backups, or trained models. Tests use synthetic messages.
- N4. Simple storage: JSON files in app-private storage. No database; about 4,000 messages fit in memory.
- N5. Few dependencies. Flutter SDK and platform APIs first.
- N6. Labels are keyed by address and date, so they survive delete and restore.
- N7. Release: signed APK attached to a GitHub Release on tag `v*`. Signing keys live in repo secrets.
- N8. Launcher icon: adaptive icon (vector foreground, v0.2.0).

## Out of scope (for now)

- Notifications while SMSO is the default app.
- MMS download while SMSO is the default app.
- Exporting labeled data for offline training.
- Automatic cleanup of newly arriving ads.
- iOS (not possible: no third-party SMS access).
