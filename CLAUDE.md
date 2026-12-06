# SMSO

Android app (Flutter + a thin Kotlin layer) that classifies SMS as ad / unsure / keep
and bulk-deletes ads after the user reviews them. Persian and English messages.

## Hard rules

- **Never mention Claude, Anthropic, or AI assistance** anywhere: code, comments, commit
  messages, PR titles/bodies, release notes, docs. No `Co-Authored-By` trailers, no
  "Generated with" lines. (`.claude/settings.json` disables attribution; this rule covers the rest.)
- **Public repo: never commit SMS data.** No real message text, phone numbers, exports, labels,
  backups, or models trained on them. Tests and examples use synthetic messages only.
  `.gitignore` covers `/data/`, keystores, and `*sms*.json`. Check `git diff --cached` before committing.
- **No INTERNET permission in release builds.** Messages never leave the phone.
- **Nothing is deleted without a user confirmation and a backup written first** (`AppState.delete`).
- **While SMSO is the default SMS app, it must store incoming SMS** (`SmsReceiver`), or they are lost.
- Few dependencies. Prefer the Flutter SDK and platform APIs over pub packages.

## Layout

- `lib/classifier.dart`: Persian normalization, rule score, naive Bayes, `combine`.
- `lib/sms.dart`: `Sms` model, `SmsApi` (method channel `smso`), `Store` (labels + backups as JSON in filesDir).
- `lib/main.dart`: `AppState` plus the screens Home, SendersPage, and SenderPage.
- `android/app/src/main/kotlin/dev/ashkan/smso/MainActivity.kt`: channel handlers and the default-SMS-app components.
- `docs/`: requirements and decisions.

## Commands

- `flutter analyze && flutter test`
- `flutter build apk --release` (debug-signed locally; CI signs with repo secrets)
- Release: push a tag `vX.Y.Z` and `.github/workflows/release.yml` builds and attaches the APK.

## Agents (`.claude/agents/`)

Delegate by area so each task only loads what it needs:
`android-sms` (Kotlin, manifest, SMS provider), `classifier` (rules and model),
`release` (CI, signing, versioning), `docs`.
