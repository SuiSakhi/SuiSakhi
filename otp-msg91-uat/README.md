# SuiSakhi UAT MSG91 OTP

The UAT Flutter login calls the App Check-protected `otpPlanBStart` and
`otpPlanBVerify` functions in `us-central1`. The server verifies the code
with MSG91 and returns a Firebase custom token for the existing or new
phone-number user. Other Firebase projects retain the existing login flow.

## Local checks

From this directory, run `cd functions && npm ci && npm test`.
The emulator integration can be run from this directory with

```bash
firebase emulators:exec --config firebase.emulator.json --project demo-otp-plan-b --only firestore,auth 'node functions/test/emulator.integration.js'
```

## UAT configuration

Provision `MSG91_AUTH_KEY` and `OTP_PLAN_B_HMAC_KEY` in Secret Manager.
Set `MSG91_OTP_TEMPLATE_ID` in a local `functions/.env.suisakhi-uat` file
using the example as a guide. Keep secrets and App Check debug tokens private.
Register a debug token for the specific UAT app during device testing and
remove it afterward. Configure production attestation separately for releases.

This directory has a separate Firebase configuration for the `otp-plan-b`
codebase. Review the deployed functions, service account permissions, Firestore
rules and costs before any deployment. If an authorized UAT deployment is
needed, run from this directory

```bash
firebase deploy --only functions:otp-plan-b --project suisakhi-uat
```

Use a dedicated MSG91 account or subaccount for this workflow. Verification
uses the phone number and OTP at the provider. Review provider isolation,
abuse controls and authorization before production use. Client access to
`otpPlanBChallenges` and `otpPlanBLimits` must be denied.


## Private Android APK testing

For multiple physical phones, use a release APK with Play Integrity. The debug
APK uses per-installation App Check debug tokens. Do not publish debug tokens
or disable App Check to distribute the app.

1. Link the UAT Firebase project to Play Integrity in Play Console under
   Release > App integrity. The operator needs project Owner access. See
   https://firebase.google.com/docs/app-check/android/play-integrity-provider
2. Build the private UAT APK with `flutter build apk --release --no-pub` from
   the repository root. The default local signing key is for private UAT only.
   Check its SHA-256 with `apksigner verify --print-certs` and register that
   fingerprint for the UAT Android app in Firebase Project settings.
3. From the repository root, run
   `node otp-msg91-uat/configure-sideload-appcheck.cjs` to inspect settings.
   After confirming this app is intended for private sideloading, run the same
   command with `--apply` to require device integrity while allowing unrecognized
   app versions. The helper uses the signed-in gcloud account and verifies the
   expected certificate is registered before changing the UAT app.
4. Install `build/app/outputs/flutter-apk/app-release.apk` on each supported
   Android phone. Test with different real Indian mobile numbers. Phones must
   meet Google's device integrity requirements. Verify SMS delivery and sign-in
   on each device.

The helper changes only the UAT app's App Check policy. It does not link the
Play Integrity project or grant permissions. If Google Play distribution is
also used for this app, review the policy with the project owner before applying
it. Keep the signing key private.
