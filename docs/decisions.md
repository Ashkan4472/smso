# Decisions

## 1. Android only, Flutter UI with a thin Kotlin layer

**Context:** iOS does not allow third-party apps to read or delete SMS. Existing Flutter SMS plugins
cannot delete without the default-SMS role anyway.

**Decision:** Flutter for UI and logic. `MainActivity.kt` exposes a method channel (`smso`) for SMS
access, default-role handling, and file paths. No SMS plugin packages.

**Consequences:** Android only. Platform code is small and in one file. We own the SMS provider calls.

## 2. Deleting requires being the default SMS app

**Context:** On Android, only the default SMS app may delete messages from the provider.

**Decision:** When the user confirms a delete, SMSO requests the SMS role. While it is default, it
receives incoming SMS and stores them itself, without notifications. The user switches back with a
button (*Switch back*) that opens default-app settings.

**Consequences:**
- Incoming SMS are stored while SMSO is default, so none are lost.
- No notifications while SMSO is default. Keep the default period short.
- **Limitation:** MMS arriving while SMSO is default are not downloaded (`MmsReceiver` is a stub).
- Quick-reply from the dialer is not supported (`RespondService` only satisfies the role).

## 3. Classification: rules plus an on-device model

**Context:** Ads are mostly Persian and English. A rule list alone misses variants. A model alone
needs labels the user has not given yet.

**Decision:**
- Rules (`lib/classifier.dart`): Iranian panel senders (1000, 2000, 3000, 5000, 9821 prefixes),
  opt-out text (`لغو 11`, `unsubscribe`), links, ad words. Negative weights for OTP codes, bank
  transactions, and personal numbers.
- Model: multinomial naive Bayes trained on the user's labels, with a minimum of 10 per class.
  Features are words, digit runs collapsed, sender address, sender kind, and a link flag.
- Modes: Rules, Model, Both. Both averages the two, which is deliberately conservative: both must
  lean ad to reach the ad threshold.
- Thresholds: ad at or above 0.8, keep at or below 0.3, otherwise unsure.
- User labels always override the computed verdict.

**Consequences:** Works before any labels, using rules only. The model improves with use. Rule
weights are hand-tuned and need updating when new ad patterns appear. The model is not saved; it
is retrained from labels on each start.

## 4. Review by sender, delete only ads after confirmation

**Context:** Ads cluster by sender. Reviewing 4,000 messages one by one is too slow.

**Decision:** The main review lists senders. A sender page shows its messages with per-message
thumbs and sender-level *All ads* and *Keep all*. Delete takes only messages with verdict ad, after
a confirm dialog that shows the count and sender count.

**Consequences:** One decision often covers many messages. A sender that mixes ads and real messages
needs per-message thumbs.

## 5. Backup before every delete, keyed labels

**Context:** Deleting is irreversible in the provider. Provider `_id` values can be reused after
deletion and restore.

**Decision:**
- `AppState.delete` writes a JSON backup of the messages first, then deletes.
- *Restore last deletion* re-inserts the most recent backup.
- Labels are keyed by `address|date`, not by `_id`. Labels are kept after deletion so the model keeps
  learning from deleted ads.

**Consequences:** Restore re-creates messages with new `_id` values. Two messages from one sender
with the same timestamp share a label. This is accepted.

## 6. Privacy: no internet, private storage, no data in the repo

**Context:** The app handles personal messages. The repo is public.

**Decision:**
- Release build has no `INTERNET` permission.
- Labels and backups live in the app's private files directory.
- `.gitignore` excludes data, keystores, and SMS-named exports. Tests and examples use synthetic
  messages only.
- Training happens on the device from the user's own messages.

**Consequences:** No cloud sync and no shared model. Exporting labels for offline training is a
future item, and would need its own handling.

## 7. Storage: JSON files, no database

**Context:** About 4,000 messages. Labels are a small map.

**Decision:** Labels in `labels.json` (written via a temp file and rename). Backups in
`backup-<millis>.json`. Messages are read from the provider on each start and held in memory.

**Consequences:** Simple and easy to inspect. Would need a real database if message counts grow
by an order of magnitude.

## 8. Release via GitHub Actions on tags

**Context:** The user installs the APK directly on the phone.

**Decision:** Push a tag `vX.Y.Z`. A GitHub Actions workflow builds a release APK, signs it with a
keystore held in repo secrets, and attaches it to a GitHub Release.

**Consequences:** Keystore never enters the repo. Workflow: `.github/workflows/release.yml`.
Local release builds without the keystore env vars fall back to debug signing.

## Open questions and future work

- Notifications while SMSO is the default app.
- MMS download while SMSO is the default app.
- Export labeled data for offline training.
- Automatic cleanup of newly arriving ads.
