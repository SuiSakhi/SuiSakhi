# SuiSakhi UAT and Production Setup and Release Runbook

This runbook establishes separate Firebase and Google Cloud projects for UAT and Production, then promotes one reviewed source revision through both environments. Keep each environment's users, data, app configuration, secrets, and payment credentials separate. Do not deploy from a dirty development working tree or copy development test data into Production.

## Current repository facts

The checked-out development branch is `suisakhi-dev`. Its committed history is 13 commits ahead of the local `suisakhi-uat` and `suisakhi-prod` branches, which currently point to `dd068a4`. The development working tree also contains a large set of uncommitted changes. Those changes are not part of the 13 commits and must be reviewed and committed before they can be promoted.

The local Git checkout does not show which GitHub branch rules are active. Before unlocking anything, inspect **Settings → Rules → Rulesets** and **Settings → Branches** to identify whether a branch is read-only because of the literal **Lock branch** setting or because of normal pull request protections.

The current Firebase configuration targets only `suisakhitest`. The project ID appears in `.firebaserc`, `firebase.json`, `lib/firebase_options.dart`, `android/app/google-services.json`, and `ios/Runner/GoogleService-Info.plist`. UAT and Production app configurations do not yet exist in this checkout.

The Functions package uses Node.js 22 and includes both first-generation and second-generation Functions. Several server integrations use Secret Manager bindings; WhatsApp code still reads legacy `functions.config().whatsapp`. Firebase plans to decommission `functions.config()` in March 2027, so move the WhatsApp configuration to Secret Manager before the deadline. The Android release build currently selects the debug signing configuration; replace that before distributing a UAT or Production release.

The earlier Functions deployment also failed when Google Cloud tried to grant `allUsers` an invoker role. The organization policy denied that member. Treat public invocation policy as a deployment gate; updating the CLI or repeating the IAM command will not override the organization policy.

## Environment layout

Use one Google Cloud/Firebase project per environment. Select final globally unique project IDs before creating resources. The names below are placeholders until the project owner reserves the IDs.

| Environment | Firebase project | Use |
| --- | --- | --- |
| Development | `suisakhitest` | Developer work and disposable test records |
| UAT | `<suisakhi-uat-project-id>` | Acceptance testing with synthetic or approved test accounts |
| Production | `<suisakhi-prod-project-id>` | Real customers, partners, orders, and live payment credentials |

Production starts with its own Authentication users and Firestore data. UAT users and orders do not appear there automatically. Seed only approved reference data and the required administrator accounts.

## 1. Prepare and promote the source code

1. Finish development testing, then review the working tree with `git status --short`, `git diff --stat`, and `git diff --check`. Review and stage intended files in small groups. Do not use `git add .` while generated files, backups, or unrelated work are present.
2. Commit the reviewed changes on `suisakhi-dev`. Confirm that Firebase rules, indexes, Function code, and Flutter code all belong to the same release candidate. Do not include secret values, local `.env` files, credentials, test exports, or downloaded service account keys.
3. Create a release candidate branch from that commit and open a pull request into `suisakhi-uat`. Preserve the branch protection rules. If GitHub has the literal **Lock branch** setting enabled, a repository administrator can temporarily clear that setting for the UAT merge while retaining pull request review and status checks, then re-lock the branch after the merge. Do not force-push or delete and recreate the environment branches.
4. Deploy and test the merged UAT commit. Record its full Git SHA and the build version used for acceptance testing.
5. After UAT sign-off, open a pull request from the accepted UAT revision into `suisakhi-prod`. Promote the same source commit; build the Production app with Production Firebase configuration and live credentials. Tag the deployed source revision, for example `prod-YYYYMMDD.N`.
6. Keep Production branch protections in place. Apply any temporary branch unlock only through a repository administrator and re-lock immediately after the approved merge.

Protected branches are designed to accept reviewed pull requests and required status checks. GitHub supports rulesets and branch protection rules; inspect both when a branch cannot be updated. See [GitHub protected branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches).

## 2. Create the UAT and Production Firebase projects

Create both projects under the approved Google Cloud organization and folder. Use the Cloud Console if project creation is organization-controlled; do not create projects under a personal Google account.

1. In Google Cloud Console, create the UAT project and Production project with their final project IDs. Attach the correct billing account and confirm the organization and folder on each project.
2. In Firebase Console, add Firebase to each Google Cloud project. Enable the Firebase products used by the app: Authentication, Cloud Firestore, Cloud Storage, and Cloud Functions.
3. Choose the Firestore database location before creating it. Check the current `suisakhitest` location and select an approved region with the cloud administrator. Database location is a foundational choice; do not assume it can be changed later. Keep Function regions and event-trigger regions deliberate. The current code has Functions in more than one generation and region.
4. Confirm required Google Cloud APIs and billing are enabled. Firebase CLI may ask to enable APIs during deployment. If organization policy blocks an API, have the cloud administrator enable the required API at the approved scope.
5. Create separate Firebase Android and iOS app registrations for UAT and Production. The current app identifiers are `com.suisakhi.app` on Android and `com.suisakhi.app` on iOS. Prefer a UAT application ID/bundle ID suffix such as `.uat` so UAT and Production can be installed side by side and cannot be confused. Register each exact identifier in its corresponding Firebase project.
6. Configure each app with its environment's own Firebase files and Dart options. The repository currently has only one `firebase_options.dart` and one native Firebase configuration per platform. Add an explicit build-flavor/config selection before producing UAT and Production binaries. Do not rely on `firebase use` or `--project` to change the Firebase project inside a mobile binary.
7. Configure the UAT and Production Android signing certificates separately. Replace the debug signing configuration in the release build. Register the UAT release SHA-1 and SHA-256 in the UAT Firebase app, and register the Production release and Play App Signing fingerprints in Production.
8. For iOS, configure the correct bundle ID, APNs authentication key, Push Notifications capability, and Background Modes for each app. Test Firebase Phone Auth on physical devices as well as the reCAPTCHA fallback.

The Firebase CLI can create a Google Cloud project and add Firebase services with `firebase projects:create`, or add Firebase to an existing project with `firebase projects:addfirebase <PROJECT_ID>`. Use the Console when the cloud organization requires a specific folder, billing account, or administrator approval. After project creation, add `uat` and `prod` aliases with `firebase use --add`; keep using an explicit `--project <PROJECT_ID>` flag on deployment commands.

Firebase documents separate projects as the standard approach for development and production environments. Its multi-project guide describes Android and Apple configuration files for each build variant: [Firebase project environments](https://firebase.google.com/docs/projects/dev-workflows/overview-environments) and [configure multiple Firebase projects](https://firebase.google.com/docs/projects/multiprojects).

## 3. Configure Authentication, app verification, and API keys

### Phone OTP

In each Firebase project, enable **Authentication → Sign-in method → Phone**. For UAT, add fixed Firebase test phone numbers and verification codes. They test the OTP flow without sending SMS. Keep them out of Production. To verify real SMS delivery, send a small number of UAT messages to controlled phones.

Firebase requires a Cloud Billing account for projects that send phone-authentication SMS. Set the SMS region policy to the countries SuiSakhi serves, starting with India if that is the only launch region. Add billing alerts and monitor SMS sends and verification success before launch. See [Firebase Phone Auth testing](https://firebase.google.com/docs/auth/flutter/phone-auth) and [Phone Auth billing and abuse controls](https://firebase.google.com/docs/auth/faq-and-troubleshooting).

### App Check

Register each environment's Android and iOS app in **Firebase Console → App Check**. Use Play Integrity for Android and App Attest with DeviceCheck fallback for Apple platforms. Register debug tokens only in Development or UAT. Monitor App Check metrics before enabling enforcement for a Firebase product; enforcement rejects unverified requests. See [App Check for Flutter](https://firebase.google.com/docs/app-check/flutter/default-providers).

Phone Auth app verification and App Check are separate controls. Phone Auth uses Android app fingerprints and iOS APNs/reCAPTCHA verification. App Check attests Firebase resource requests. Configure both as required by the code and service.

### API keys

Firebase client API keys in `google-services.json`, `GoogleService-Info.plist`, and `firebase_options.dart` identify the project and are expected in the client app. Firebase-provisioned keys are public by design and are restricted to Firebase-related APIs. They are not substitutes for Firebase Authentication, Firestore Rules, App Check, or backend authorization. Use the correct project's configuration for every build, and do not change Firebase key restrictions without testing the app. For any non-Firebase Google API used by a client, create a separate key restricted to that API and the relevant app identifier. See [Firebase API key guidance](https://firebase.google.com/docs/projects/api-keys).

Never embed Anthropic, Razorpay secret, WhatsApp access-token, Google OAuth refresh-token, or service-account credentials in Flutter code, build defines, Firestore documents, or Git. A mobile API key or Razorpay Key ID may be visible to the client; private credentials must stay server-side.

## 4. Resolve Function invocation policy before deployment

The organization policy that rejected `allUsers` is a hard gate for Functions deployment. Keep the policy in place while the cloud administrator chooses the approved public-endpoint design.

1. Inventory deployed Functions and classify each as Firebase-client callable, signed external webhook, or private internal operation.
2. For each client callable, verify Firebase Auth, App Check where enabled, and user/partner/admin authorization in the handler. For the Razorpay webhook, verify the request signature. Do not treat platform-level public reachability as authorization.
3. The current code includes first-generation HTTPS functions and second-generation Cloud Run-backed functions. The organization administrator must approve a supported invocation configuration for each generation. Google Cloud recommends disabling the Cloud Run Invoker IAM check for a public Cloud Run service when domain-restricted sharing blocks an `allUsers` binding, if the organization permits that configuration. If the organization enforces a policy requiring the IAM check, use an approved gateway or policy exception designed by the cloud administrator. Do not attempt to bypass organizational policy with repeated `allUsers` IAM commands.
4. Verify the UAT solution from the actual mobile app and from the external payment webhook before deploying the same pattern to Production.

See [Cloud Run public access options](https://docs.cloud.google.com/run/docs/authenticating/public) and [Cloud Run organization policy constraints](https://docs.cloud.google.com/organization-policy/reference/org-policy-constraints). The Cloud Run option does not automatically solve first-generation Functions invocation; classify and validate each deployed function.

## 5. Configure server secrets and third-party services

Create independent secrets in each project. Use Firebase CLI prompts or the approved Secret Manager workflow so secret values do not appear in shell history or source control. The code must bind a secret to every Function that reads it.

| Secret or setting | UAT | Production |
| --- | --- | --- |
| `ANTHROPIC_API_KEY` | UAT provider key or leave Smart Assist unavailable | Production provider key if the feature is enabled |
| `RAZORPAY_KEY_SECRET` | Razorpay test-mode secret only | Razorpay live secret only after payment sign-off |
| `RAZORPAY_WEBHOOK_SECRET` | UAT webhook secret | Production webhook secret |
| `SUISAKHI_GOOGLE_CALENDAR_OAUTH_JSON` | UAT OAuth credentials if scheduling is tested | Production OAuth credentials if scheduling is enabled |
| `WHATSAPP_TOKEN` | Separate UAT token if sending is tested | Production token |
| `WHATSAPP_PHONE_NUMBER_ID` | UAT sender configuration | Production sender configuration |

The current code binds Anthropic, Razorpay, and Google Calendar secrets to specific Functions. WhatsApp still reads `functions.config().whatsapp` as a fallback and does not yet have a complete Secret Manager binding path. Migrate the WhatsApp values to a bound Secret Manager secret before treating that integration as release-ready. Firebase documents that `functions.config()` deployments will fail after March 2027: [Functions environment configuration and secrets](https://firebase.google.com/docs/functions/config-env).

Set secrets using the target project explicitly:

```bash
firebase functions:secrets:set ANTHROPIC_API_KEY --project <UAT_PROJECT_ID>
firebase functions:secrets:set RAZORPAY_KEY_SECRET --project <UAT_PROJECT_ID>
firebase functions:secrets:set RAZORPAY_WEBHOOK_SECRET --project <UAT_PROJECT_ID>
firebase functions:secrets:set SUISAKHI_GOOGLE_CALENDAR_OAUTH_JSON --project <UAT_PROJECT_ID>
```

Repeat only for services enabled in that environment. Enter test-mode values in UAT and live values in Production. Setting or rotating a secret requires redeploying the Functions that bind it.

Add `WHATSAPP_TOKEN` after the WhatsApp code has been migrated to bind it as a Secret Manager secret. `WHATSAPP_PHONE_NUMBER_ID` is a sender identifier, not a credential; keep it in non-secret, environment-specific configuration. Do not copy legacy `functions.config()` values from Development into UAT or Production.

Razorpay's Key ID is stored in the environment's Firestore `config/payouts` document and is returned to the client; keep it environment-specific. Put the Key Secret and webhook secret in Secret Manager. Do not put a live Key ID or live secret in UAT. Test payment creation, verification, webhook signatures, duplicate webhook handling, refunds or cancellation handling, and reconciliation using Razorpay test mode before Production.

Catalogue image generation calls Vertex AI through the Function's Google identity; enable the Vertex AI API and grant the Cloud Functions runtime service account the narrow role required to invoke the selected model. Do not grant that role to the Flutter app or package a service account key in the app.

## 6. Seed environment configuration and protect data

1. Sign in to each environment with the designated administrator's OTP. Find that Firebase Auth UID in the project's Authentication users list.
2. Using a restricted administrator workflow, seed `config/admin` with the approved `adminUids` and `config/support` with only the approved support UIDs or phone numbers. Firestore and Storage rules rely on these documents for privileged access. Do not weaken the rules to bootstrap the first admin.
3. Configure only the required environment settings, such as service rates, legal templates, delivery settings, and payout settings, through the admin UI or a reviewed seed procedure.
4. Populate UAT with synthetic test customers, partners, and orders. Keep Production empty until real users enter through the launch app. Do not import UAT or Development orders, tickets, partner applications, payment records, or test OTP accounts into Production.
5. Before each production rules, schema, or Function release, take a Firestore export to a restricted backup bucket and confirm restore ownership and access. Protect Storage uploads separately; a Firestore export does not back up Storage objects.

## 7. Deploy Firebase resources in UAT

Run commands from a clean checkout at the release candidate commit. Confirm the active account and target project ID before each deploy. Always use `--project`; do not depend on the default alias, which currently points to `suisakhitest`.

```bash
firebase login
firebase projects:list
firebase use
firebase functions:list --project <UAT_PROJECT_ID>
```

Deploy security rules and indexes first, then Functions. The Firebase CLI uses the committed rules files as the source of truth and overwrites Console-edited Firestore or Storage rules. Put rule changes through review and Git before deployment.

```bash
firebase deploy --only firestore,storage --project <UAT_PROJECT_ID>
firebase deploy --only functions --project <UAT_PROJECT_ID>
```

Review the deployment plan and function list. Do not use `--force` during the initial rollout. If the CLI identifies remote Functions that are absent from the source, stop and compare names before removing anything. Existing endpoints may still be used by older app builds or integrations.

After deployment, build and install the UAT app with UAT Firebase configuration and UAT signing. Test OTP, customer order creation, partner onboarding and availability, routing, helpdesk, media upload and playback, scheduled jobs, and every enabled third-party integration. Verify Function logs and App Check metrics. Complete payment tests with Razorpay test credentials only.

Firebase CLI supports explicit project targeting and partial deploys; see [Firebase CLI reference](https://firebase.google.com/docs/cli/).

## 8. Promote to Production

After written UAT sign-off:

1. Merge the accepted UAT revision into the protected Production branch through a pull request. Record the source SHA and release tag.
2. Confirm the Production app build selects only Production Firebase configuration, production signing certificates, and Production App Check registration.
3. Confirm Phone Auth is enabled, billing is attached, SMS region policy is correct, and real-phone OTP works on supported Android and iOS devices.
4. Confirm Firestore and Storage rules, indexes, administrator UIDs, support access, legal templates, and operating configuration in the Production project.
5. Confirm production Functions invocation policy, secrets, service account permissions, logs, alerts, and backup destination.
6. Deploy rules/indexes/storage and Functions with explicit Production project targeting. Do not use a test-data import or live Razorpay credentials until the payment release is approved.
7. Complete a controlled smoke test with approved staff accounts. Enable the payment gateway only after OTP, order flow, webhook verification, and payment reconciliation pass.

## 9. Release checks and rollback

Before every release, confirm:

- The deploy checkout is clean and its commit SHA matches the approved PR.
- The CLI project ID, Firebase app ID, Android package/bundle IDs, and build flavor all name the same environment.
- Rules and indexes are reviewed and deployed; no test-mode credential or test data enters Production.
- Required secret names exist in the target project and are bound to the correct Functions.
- Function invocation design is approved under the organization policy; no unauthorized `allUsers` binding is present.
- Android release signing, iOS signing/APNs, and App Check providers are configured for the target environment.
- The previous release tag and backup/export are recorded.

If a release fails, stop further rollout, disable the affected feature or payment configuration through the approved admin process, and redeploy the last known-good Functions and rules from the prior release tag after checking data compatibility. Keep audit logs and preserve order/payment records. Do not delete remote Functions, reset a database, or restore a backup over Production without an explicit recovery decision.

## Official references

- [Firebase project environments](https://firebase.google.com/docs/projects/dev-workflows/overview-environments)
- [Configure multiple Firebase projects](https://firebase.google.com/docs/projects/multiprojects)
- [Firebase Phone Auth](https://firebase.google.com/docs/auth/flutter/phone-auth)
- [Firebase Functions secrets](https://firebase.google.com/docs/functions/config-env)
- [Cloud Run public access and invoker IAM](https://docs.cloud.google.com/run/docs/authenticating/public)
- [GitHub protected branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)
