# UAT Android internal testing

The UAT debug APK uses Firebase App Check's debug provider. Each fresh
installation normally generates its own debug secret. Registering it permits
that secret to obtain App Check tokens without device attestation. Never embed
a shared debug secret in a distributed APK or publish it.

For a group of testers, use Google Play internal testing with Play Integrity.
The app uses Play Integrity in release builds. Each tester installs from the
internal testing link with an eligible Google account. No per-device debug
token is needed.

## One-time setup

1. Create or select the Google Play Console app for `com.suisakhi.app.uat`.
   Enable Play App Signing and configure the Play Integrity API with the
   same Google Cloud project as Firebase UAT.
2. In Firebase UAT, register the Play App Signing certificate's SHA-256
   fingerprint for the Android app and configure its App Check Play Integrity
   provider. The Play app signing certificate can differ from the upload key.
   Check the App Check settings for the intended Play distribution.
3. Create or obtain the authorized upload keystore. Keep it and its passwords
   outside Git and store a secure backup. Set up the internal tester email list.

## Build and distribute

Set these environment variables in a secure local shell or CI secret store.
Do not put passwords in source files, command history or chat.

- `SUI_SAKHI_PLAY_UPLOAD=true`
- `SUI_SAKHI_UPLOAD_KEYSTORE` — absolute path to the upload keystore
- `SUI_SAKHI_UPLOAD_STORE_PASSWORD`
- `SUI_SAKHI_UPLOAD_KEY_ALIAS`
- `SUI_SAKHI_UPLOAD_KEY_PASSWORD`

Run `flutter build appbundle --release` from the UAT worktree. Upload the
resulting AAB to the Play Console internal testing track, publish that track,
and share its opt-in link with the approved testers. Increase the build number
if Play Console already has that version code. Test OTP and partner flows on a
Play-installed build. Release mode always selects Play Integrity.

Without `SUI_SAKHI_PLAY_UPLOAD`, local release builds retain debug signing
for local use and are unsuitable for Play upload. UAT Play distribution and
real-device attestation must be verified in Play Console. This setup does not
change production or disable App Check.

Official references

- https://firebase.google.com/docs/app-check/android/play-integrity-provider
- https://support.google.com/googleplay/android-developer/answer/9845334
