# SMSO

Android app that sorts your SMS into ad / unsure / keep, then deletes the ads after you confirm.
Handles Persian and English messages. Everything runs on the phone, including model training;
nothing is uploaded.

Android only. iOS does not allow third-party apps to read SMS.

## Install

1. Download the latest APK from the repo's **Releases** page (v0.2.0 or newer).
2. Open it and allow installing from unknown sources.

## First run

1. Grant **SMS** permission when asked.
2. Grant **Contacts** permission when asked. Messages from saved contacts are always kept and
   never deleted. If you deny it, SMSO still works but cannot protect contacts by name.
3. On **Home**, the stat cards show how many messages are Ads, Unsure, and Keep. Tap a card to open
   the review.
4. In review, use the **Ad / Unsure / Keep** tabs. Expand a sender card to see its messages, or use
   search. Use *All ads* or *Keep all* per sender, or tap the thumbs on single messages.
5. Label at least 10 ads and 10 keep messages. Until then only the rules are used.
6. **Delete ads**: SMSO asks to become the default SMS app, then shows a confirm dialog.
7. **Switch back to the normal SMS app** when you are done.

## Safety

- A JSON backup is written before every delete. **Restore last deletion** puts them back.
- Only messages with verdict *ad* are deleted, and only after you confirm. Saved contacts are never deleted.
- While SMSO is the default SMS app it stores incoming SMS, but shows no notifications.
  Switch back soon after cleaning.
- MMS received while SMSO is the default app is not downloaded.
- The release build has no internet permission. Labels, backups, and the model stay in the app's private storage.

## Develop

```sh
flutter analyze && flutter test
flutter build apk --release
```

Design notes: [docs/requirements.md](docs/requirements.md), [docs/decisions.md](docs/decisions.md).
