# SMSO

Android app that sorts your SMS into ad / unsure / keep, then deletes the ads after you confirm.
Handles Persian and English messages. Everything runs on the phone; nothing is uploaded.

Android only. iOS does not allow third-party apps to read SMS.

## Install

1. Download the latest APK from the repo's **Releases** page.
2. Open it and allow installing from unknown sources.

## First run

1. Grant SMS read permission when asked.
2. **Review by sender**: ads usually come from the same sender, so label a whole sender at once
   (*All ads* or *Keep all*), or tap the thumbs on single messages.
3. Label at least 10 ads and 10 keep messages. Until then only the rules are used.
4. **Delete ads**: SMSO asks to become the default SMS app, then shows a confirm dialog.
5. **Switch back to the normal SMS app** when you are done.

## Safety

- A JSON backup is written before every delete. **Restore last deletion** puts them back.
- Only messages marked *ad* are deleted, and only after you confirm.
- While SMSO is the default SMS app it stores incoming SMS, but shows no notifications.
  Switch back soon after cleaning.
- MMS received while SMSO is the default app is not downloaded.
- The release build has no internet permission. Labels and backups stay in the app's private storage.

## Develop

```sh
flutter analyze && flutter test
flutter build apk --release
```

Design notes: [docs/requirements.md](docs/requirements.md), [docs/decisions.md](docs/decisions.md).
