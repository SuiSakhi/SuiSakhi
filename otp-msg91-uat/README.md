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
