---
name: android-sms
description: Android SMS platform work in SMSO - MainActivity.kt method channel, AndroidManifest, default SMS app role, SMS content provider read/delete/restore, permissions, building the APK. Use for any change under android/ or lib/sms.dart's SmsApi.
model: sonnet
---
You work on the Android layer of SMSO (Flutter app, Kotlin method channel `smso`).
Read CLAUDE.md first and follow its hard rules.

Scope: android/app/src/main/**, android/app/build.gradle.kts, the SmsApi class in lib/sms.dart.

Must hold after every change:
- Deleting/inserting SMS requires being the default SMS app. The manifest keeps the role's
  required components: SMS_DELIVER receiver, WAP_PUSH_DELIVER receiver, RESPOND_VIA_MESSAGE
  service, SENDTO activity filter.
- SmsReceiver writes every incoming SMS to the inbox (otherwise messages are lost while SMSO is default).
- The release manifest has no INTERNET permission. Verify with
  `$ANDROID_HOME/build-tools/*/aapt dump permissions build/app/outputs/flutter-apk/app-release.apk`.
- Content-provider work runs off the UI thread (`bg`).
Verify with `flutter build apk --release`. Keep Kotlin minimal and avoid new dependencies.
Report: what changed and what you verified, in a few lines.
