# Requirements

## User need

- About 4,000 SMS on one Android phone, most of them ads (Persian and English).
- Classify them automatically, but the user double-checks before anything is deleted.
- Manual cleanup is too slow.

## Functional

- F1. Read all SMS on the device (READ_SMS).
- F2. Classify each message as ad, unsure, or keep. Modes: Rules, Model, Both.
- F3. Rules: hand-written signals for Iranian panel senders, opt-out text, links, ad words,
  and negative signals for codes, bank transactions, and personal numbers.
- F4. Model: on-device naive Bayes trained on the user's own labels (at least 10 ad and 10 keep).
  The sender address is a feature.
- F5. Thresholds: ad at or above 0.8, keep at or below 0.3, otherwise unsure.
  User labels always override the computed verdict.
- F6. Review grouped by sender. Per-message thumbs. Sender-level *All ads* and *Keep all*.
- F7. Delete only messages with verdict ad, after a confirm dialog.
- F8. Write a JSON backup before every delete. *Restore last deletion* re-inserts the last backup.
- F9. Become the default SMS app for the delete, and store incoming SMS while it is default.
  The user switches back with a button.

## Non-functional

- N1. Privacy: no internet permission in the release build. Messages, labels, backups, and the
  model never leave the phone.
- N2. Safety: no deletion without a confirm and a prior backup.
- N3. Public repo holds no SMS data, labels, backups, or trained models. Tests use synthetic messages.
- N4. Simple storage: JSON files in app-private storage. No database; about 4,000 messages fit in memory.
- N5. Few dependencies. Flutter SDK and platform APIs first.
- N6. Labels are keyed by address and date, so they survive delete and restore.
- N7. Release: signed APK attached to a GitHub Release on tag `v*`. Signing keys live in repo secrets.

## Out of scope (for now)

- Notifications while SMSO is the default app.
- MMS download while SMSO is the default app.
- Exporting labeled data for offline training.
- Automatic cleanup of newly arriving ads.
- iOS (not possible: no third-party SMS access).
