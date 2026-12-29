# UAT order measurement preview - validation record

## UAT-only scope

The change is on `suisakhi-uat`. UAT's checked-in Flutter Firebase options point to `suisakhi-uat`, and Android application ID is `com.suisakhi.app.uat`. The local debug APK was built with `SUI_ORDER_MEASUREMENT_TEMPLATE_PREVIEW=true`. No Firebase deploy, Firestore/Storage write, rules change, UAT-Staging change, or Production change was made.

## What is included

- Default-off partner-task A4 preview entry point.
- Versioned six-category catalog preserving universal UM 1-22 references and separate provisional OM IDs.
- Monochrome A4 PDF generator and exact fraction parsing utility.
- Single-page A4 monochrome measurement sheet with explicit PDF save/share and print actions.
- Existing UAT WebP processing remains on its known-good `image 4.9.1` dependency. PDF packages use `pdf 3.13.1` and `printing 5.15.1`; project minimum Dart is now 3.12 to match those package requirements.

## Follow-up UAT fixes

- Helpdesk order loading retries once after an unauthenticated response, after refreshing the current Firebase ID token. It shows a re-login message when there is no current authenticated user.
- Admin workflow summary tiles are taller on small screens to prevent the reported bottom overflow.
- Pickup and measurement-note photo uploads now return the private Storage path after Storage confirms the upload task, without requiring a client-side metadata/download-URL read. The trusted order callable verifies measurement-note object metadata with Admin SDK. Firebase Storage create rules remain in force; no rules were changed in this fix.
- Measurement-note upload errors include the Firebase Storage error code to make any remaining rule or network failure diagnosable.

This is a preview-only test build. Order-specific capture/storage, OCR, approved measuring endpoints, style-aware row filtering, selected-design image/guide rendering, and partner/tailor revision workflows are not included. Provisional definitions remain visibly marked for Tailor review. The legacy submission path is unchanged.

## Test results

- Clean UAT baseline before edits: analyzer clean; 228 Flutter tests passed.
- After edits: analyzer clean; 237 Flutter tests passed.
- Focused preview test with the preview define enabled: 9 passed, including PDF generation for all six categories and exact fraction parsing.
- PDF tests assert that each of the six category sheets is a single A4 page.
- Local APK build succeeded: `build/app/outputs/flutter-apk/app-debug.apk`.
- Live Firebase project access could not be checked with `gcloud` because credentials need reauthentication. The project ID above is verified from the UAT source configuration only.

## Test and rollback

Use the local debug APK on a UAT test device. If Android reports a signature conflict with an installed Play-signed UAT app, do not uninstall that app if its local state is needed; use a separate test device or request a matching signed validation build.

To hide the preview, build without `--dart-define=SUI_ORDER_MEASUREMENT_TEMPLATE_PREVIEW=true`. No database or Storage rollback is needed because this preview writes no records or images.
