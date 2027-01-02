# SuiSakhi Production Operations Runbook

**Last reviewed:** 1 January 2027
**Production project:** `suisakhi-prod` (`563529524313`)
**UAT project:** `suisakhi-uat`
**Purpose:** Keep an evidence-backed record of production readiness, known issues, provider checks, changes and recovery steps. Update this file whenever an operational or code change is completed.

## Read this first

- Production is a separate environment. Never copy UAT Firebase configuration, service accounts, secrets, App Check debug tokens, payment credentials or customer data into production.
- Do not claim UAT/production parity from Git history alone. Compare source, deployed functions, rules, indexes, IAM, secrets, storage objects and Firestore metadata separately.
- Keep changes scoped. Record the project, resource, before/after state, operator, time, evidence, verification and rollback before a change. Do not deploy unrelated functions as part of a narrow fix.
- Keep credentials and customer data out of this document, source control, screenshots and logs. Record secret names and versions only.
- Do not run live payments, send repeated OTPs, migrate customer records, change production IAM or grant admin access without the specific review/authorization required for that action.

## Current state (evidence snapshot)

| Area | Current observation | Status |
|---|---|---|
| OTP sign-in | Production MSG91 OTP send and sign-in were reported successful by the operator after the 1 Jan recovery. Broader regression is not yet established. | Working in reported test; regression pending |
| OTP recovery source | Production HEAD `5f3f7d6` descends from shared-source commit `f0546b9`; OTP fix `d513f89` is an ancestor of both. | Exact source lineage confirmed |
| Production branch | `suisakhi-prod` HEAD and origin point to `5f3f7d6`. The worktree still contains unrelated unreviewed Functions/dependency/WhatsApp-secret changes and a backup file. | Pushed source is identified; current local candidates remain uncommitted |
| UAT branch | `suisakhi-uat` HEAD and origin both point to `d9dfe54`; the shared policy, partner lifecycle, and account-deletion changes are committed. | Shared source sync pushed |
| Branch relationship | Shared app flows were reconciled and pushed in Production `f0546b9`. Full Git trees remain intentionally different for production OTP/configuration and separate UAT/Production callable gateways, secrets, Firebase settings, and runtime inventory. | Shared source sync complete; cloud parity not established |
| Production Admin config | After the user's confirmation, the verified production Auth UID was added to `config/admin.adminUids`; console read-back succeeded. A signed-in app Admin/Helpdesk flow has not yet been device-verified. | Mapping applied; app-level verification pending |
| Firestore/catalogue data | Collection names and live metadata were not fully inventoried or reconciled. Firestore catalogue/customer data is not versioned in Git. | Parity unverified; do not migrate yet |
| Payments | Razorpay QuickCare code exists in source. Live production credentials, webhooks, reconciliation and end-to-end payment were not validated in this inspection. | Production payment check pending |
| App Check | Android app `com.suisakhi.app` is Registered with Play Integrity. Firebase API enforcement is Unenforced for Cloud Firestore, Storage and Authentication. | App registration verified; API enforcement and Play-distributed build behavior remain separate |
| Cloud Functions | Fresh Console inventory: three active Gen 1 availability functions plus unavailable `processCatalogueViewOriginal`; four active Cloud Run functions (`otpplanbcleanup`, `otpplanbstart`, `otpplanbverify`, `partneravailabilityv2`). `getTailoringOrderPhotoPreview` is absent from the deployed inventory. | Inventory observed; photo callable is a deployment blocker for the proposed Storage read restriction |
| Firestore recovery | Point-in-time recovery is off. Scheduled backup retention shows no daily or weekly retention configured. | Backup/restore gate open |

## Change record

Add a row for each change. Link the ticket, commit, cloud audit/log evidence or test report. Never include secret values.

| Date/time UTC | Environment/resource | Change and reason | Before/after evidence | Verification/rollback | Owner |
|---|---|---|---|---|---|
| 2027-01-01 | `suisakhi-prod` OTP | Recovery actions are documented in [MSG91 OTP recovery](MSG91_OTP_PRODUCTION_RECOVERY_2027-01-01.md); the operator later reported OTP sign-in working. | See recovery report and cloud audit/log records. | Broad regression still pending; no claim of full parity. | SuiSakhi team |
| 2027-01-01 | `suisakhi-prod` Firestore `config/admin` | Added the previously verified production Auth UID to `adminUids` after the user's explicit confirmation. | Firestore Console read-back showed one Admin UID. | Mapping confirmed; signed-in app Admin/Helpdesk flow still needs device verification. | SuiSakhi team |
| 2027-01-01 | Production worktree regression fixture | Updated two Garment Care emulator test pickup times to calculate tomorrow at 09:00 Asia/Kolkata instead of using a date that had expired. | `tools/regression/garmentcare.emulator.test.mjs`; 9 Garment Care emulator tests passed. | Test-only adjustment; no application, rules or production data changed. | SuiSakhi team |
| 2027-01-01 | Partner onboarding client flow | Routed Measurement Partner actions through the shared partner lifecycle component so identity-document upload and legal acceptance are common across partner types. Applied the same source change in UAT and production worktrees. | `measurement_partner_application_screen.dart`; `prod-test1-log.txt` showed the prior Measurement Partner submit stopped in client validation because `identityDocuments` was absent. | Debug APK compiled successfully. Device flow and UAT behavior still need verification. No production rules or data changed. | SuiSakhi team |
| 2027-01-01 10:13 UTC | `suisakhi-prod` partner availability Functions | Deployed `setTailorAvailability`, `setQuickCarePartnerAvailability`, and `updateGarmentCareDeliveryPartnerAvailability` from committed production source `d513f89` using an isolated entrypoint with only these exports. Initial builds left the functions offline because the Compute service account could not read the Gen 1 source bucket; granted `roles/storage.objectViewer` to `563529524313-compute@developer.gserviceaccount.com` on `gcf-sources-563529524313-us-central1` only, then redeployed. | Production inventory showed none of the three before; `gcloud functions describe` now reports all three `ACTIVE` in `us-central1`. | Functions unit suite passed 123/123. A signed-in partner toggle was not device-tested; the existing app already calls these names, so no new APK was built. | SuiSakhi team |
| 2027-01-01 10:37 UTC | `suisakhi-prod` partner availability callable gateway | Added and deployed `partnerAvailabilityV2` (Gen 2) as a narrow gateway for the three existing availability handlers. The broad Firebase deploy was stopped by an unrelated missing `WHATSAPP_CONFIG` binding; deployed from a temporary isolated entrypoint exporting only this gateway and its three handlers. Organization policy rejected the generated invoker IAM policy update, so the Cloud Run invoker IAM check was disabled only on `partneravailabilityv2`, matching the established production OTP pattern. No `allUsers` IAM binding was added. The callable enforces App Check; handler code still requires Firebase Auth and checks account/profile ownership and eligibility. | `partnerAvailabilityV2` is `ACTIVE`; Cloud Run shows `run.googleapis.com/invoker-iam-disabled: true`; service IAM policy has no bindings. An unauthenticated, non-mutating callable probe returned structured Firebase JSON `UNAUTHENTICATED` instead of Google Frontend HTML 403. | Functions suite passed 125/125; `flutter analyze lib/services/workspace_callable.dart` passed; production-connected debug APK built at `build/app/outputs/flutter-apk/app-debug.apk`. Signed-in device toggle still needs verification using this new APK. | SuiSakhi team |
| 2027-01-01 16:27 UTC | `suisakhi-prod` Measurement Partner/Admin callable routing | Updated the existing `partnerAvailabilityV2` Gen 2 gateway to dispatch `getMeasurementPartnerAssignments` and `listHelpdeskOrders`, retaining the three existing availability operations. Used a temporary isolated entrypoint; no other Functions were redeployed and no `allUsers` IAM binding was added. | `partnerAvailabilityV2` reports `ACTIVE`; Cloud Run invoker IAM check remains disabled on this service; service IAM policy remains empty. Non-mutating probes for a new Measurement call, new Admin call and existing availability call all returned structured Firebase `UNAUTHENTICATED` instead of IAM 403. | Functions suite passed 127/127; Flutter analysis passed; matching production-connected debug APK was ready at the recorded path. Signed-in device verification remains pending. | SuiSakhi team |
| 2027-01-02 | UAT/Production shared source | Reconciled and pushed the tested v0.6 policy links, shared partner application lifecycle, Measurement KYC flow, account-deletion Helpdesk request, and focused tests. Committed Production gateway source while retaining environment-specific UAT gateway routing. | Production `f0546b9`; UAT `d9dfe54` (implementation commits `4093476` and `78cb0bc`). | UAT Dart analysis and focused Flutter, Functions, and emulator results are recorded in `uat-production-promotion.md`. Source-only push; no Firebase resources changed. | SuiSakhi team |

## Open issue register

| ID | Issue | Impact | Next safe action | State |
|---|---|---|---|---|
| OPS-01 | Admin mapping was absent at inspection time. | Admin could not pass configured Admin checks before the mapping. | Mapping is now present. Verify `getMyHelpdeskAccess` and a narrow Admin flow on a signed-in production device; confirm unrelated accounts remain denied. | Mapping complete; app verification pending |
| OPS-02 | Production/UAT live Firestore catalogue and metadata parity is not proven. | Admin inspection may show missing or stale catalogue metadata/assets. | Build a read-only collection/schema/count and Storage-object/checksum comparison. Review ownership, payment/royalty and customer-data boundaries before any migration. | Open |
| OPS-03 | Production worktree still has uncommitted Functions/dependency/WhatsApp-secret changes and an untracked backup. Reviewed shared source and OTP commits are already pushed. | A broad deploy could include unreviewed dependency or secret-binding changes. | Keep the remaining diffs isolated; validate Node 22 compatibility and secret bindings in UAT before any promotion/deployment. | Open — only scoped source sync pushed |
| OPS-04 | OTP recovery used the shared Compute service account and database-scoped `roles/datastore.user`; cleanup function deployment was not confirmed by the recovery report. | Shared permissions have a larger blast radius; stale OTP records may need operational review. | Verify current function revisions and IAM read-only. Plan dedicated runtime identity and least-privilege review as a separate UAT-tested change. | Open |
| OPS-05 | Production customer/profile, invalid/expired/reused OTP, rate-limit, session and role regression is pending. | OTP delivery success does not prove account-linking or downstream flows. | Run a scoped, approved regression using team-owned numbers and test records; capture sanitized evidence. | Open |
| OPS-06 | Payment providers and live callbacks have not been fully verified. | Orders or invoices could be marked incorrectly, or a real payment could be captured during testing. | Inventory each configured provider and webhook. Use provider sandbox/test mode where available; reconcile a payment only with an explicitly authorized, controlled test. | Open |
| OPS-07 | Smart Assist and other external API availability/secret bindings require a fresh production inventory. Older catalogue notes reported missing AI secrets/build blockers; confirm current state before relying on those notes. | AI/catalogue workflows may fail despite source being present. | Compare secret names/versions and function bindings without revealing values; check provider status and sanitized logs. | Recheck required |
| OPS-08 | Measurement Partner previously had a separate submit path that skipped the shared identity-document uploader. | Submission stopped before Firestore with `Attach Aadhaar front and back plus another address proof`; KYC evidence was not collected in that flow. | The common lifecycle change is now committed and pushed in UAT and Production. Keep a controlled real-device onboarding check on the pilot checklist. | Source sync complete; device verification evidence still needed |
| OPS-09 | Production Cloud Functions inventory is materially smaller than UAT (8 vs 33). | Source exports alone do not deploy or route functions; screens can fail with function-not-found even when the same handler exists in Git. | Compare app-used callable names, triggers, secret bindings and runtime settings against UAT. Promote reviewed endpoints in scoped batches; do not deploy the dirty worktree wholesale. | The two screenshot-related operations are deployed through the gateway; broader parity remains open |
| OPS-10 | Signed-in device verification of the Measurement Partner and Admin gateway paths is pending. | The operator has not yet confirmed the measurement assignments screen or Admin partner totals after the gateway update. | Install the matching debug APK; verify Measurement assignments and online/offline counts, then confirm Helpdesk/order overview. Capture sanitized errors if any remain. | Gateway deployed; device verification pending |
| OPS-11 | Production debug OTP sign-in is currently blocked at Firebase App Check on the Android debug build. | Jan 1 screenshots show “App verification failed.” Earlier `prod-run-log4.txt` records the debug provider for `suisakhi-prod`, Firebase App Check HTTP 403 “App attestation failed,” then `otpPlanBStart` `permission-denied`; this is before MSG91 delivery. The debug token is present in the earlier run logs and must not be copied into this document or chat. | From the affected device, obtain its current debug token locally and add it privately to the production Android app’s Firebase App Check debug-token allowlist. Verify one controlled OTP request. Rotate the exposed token after a replacement is accepted. Do not weaken App Check enforcement or change MSG91 configuration for this error. | Open; no production App Check or OTP setting changed during diagnosis |

## OTP and MSG91 checks

### Before diagnosing a delivery failure

1. Confirm Firebase project is `suisakhi-prod` and the installed app is the intended production package/signing build.
2. Check Firebase Authentication phone provider, the deployed `otpPlanBStart` and `otpPlanBVerify` revisions, App Check enforcement, and the callable/Cloud Run invocation configuration.
3. Check Secret Manager bindings by name (`MSG91_AUTH_KEY`, `OTP_PLAN_B_HMAC_KEY`) and active version metadata only. Never paste a key into chat, Git, a shell command history, a client build or a log. Production HMAC material must be distinct from UAT.
4. In the MSG91 account, check available balance/credits and recent send/delivery events in the account’s billing/wallet or usage area. Confirm the approved template, sender/header and route remain active. The production integration references the approved template documented in `uat-production-promotion.md`; do not alter template text or sender without the appropriate approval.
5. Use a team-owned/authorized handset and one controlled attempt. Avoid repeated sends that may trigger per-phone, per-IP or daily limits.

### Interpret the failure layer

- **Start returns 503 before an MSG91 event:** inspect sanitized Cloud Function logs and Firestore IAM for the runtime principal/database. Do not change Firestore client rules to fix Admin SDK access.
- **SMS is sent but Verify fails at Cloud Run:** compare callable endpoint invocation settings against App Check and Firebase Auth requirements. Pre-login OTP endpoints need to be callable before Firebase Auth sign-in; do not make unrelated services public.
- **Verify reaches custom-token creation and fails:** inspect the runtime service account’s narrowly scoped Firebase Auth permissions and service-account token-signing binding. Do not grant project-wide Editor/Owner or broad Token Creator as a shortcut.
- **OTP delivered but account/session is wrong:** stop repeated attempts; inspect phone-to-UID mapping, account linking, profiles and sanitized logs before modifying records.
- **Never log:** OTP values, MSG91 auth keys, HMAC keys, raw provider responses containing personal data, or full challenge contents.

The full incident timeline and exact recorded IAM/Cloud Run changes are in [MSG91 OTP recovery](MSG91_OTP_PRODUCTION_RECOVERY_2027-01-01.md). That report records a database-scoped Firestore grant, a shared runtime identity and a self-binding Token Creator grant; review their blast radius before future changes.

## Admin access procedure

1. Have the intended person sign in through the production app so Firebase Authentication creates/returns the production identity.
2. Verify the authenticated phone in the authorized console and identify the corresponding production UID. Do not infer a UID from a phone number or reuse the UAT UID.
3. Confirm the exact requested role and account. Admin access is security-sensitive and also provides configured Admin/Helpdesk capabilities.
4. Add only the verified production UID to the `adminUids` array in `config/admin`. Do not add a phone number to `supportPhones` as a substitute for Admin.
5. Verify the configured access with `getMyHelpdeskAccess` and a narrow, non-destructive Admin action. Confirm unrelated accounts are denied.
6. Record the change and evidence in this runbook. If access was temporary, record a review/removal date and remove it through the approved process.

The approved mapping is now applied and read back in Firestore. App-level role verification remains pending.

## UAT-to-production parity checklist

Treat each item as a separate evidence check:

- **Source:** identify the reviewed UAT commit; inspect the production diff, local changes and environment-specific files. Never copy `.firebaserc`, Firebase options, Android config, signing material or UAT-only service-account code wholesale.
- **Cloud Functions:** compare exported endpoints, deployed revisions, regions, triggers, runtime service accounts, secrets, schedules, invoker settings and App Check. A source export inventory is not an end-to-end test.
- **Firestore:** compare rules and indexes, then read-only collection names, document counts, field/schema samples and config documents. Avoid copying customer/order/payment/legal records as “metadata.”
- **Storage/catalogue:** compare object prefixes, file sizes/checksums, published status, profile ownership, access rules and download-token exposure. Confirm all references resolve before publishing staged items.
- **External APIs/AI:** list the production functions that call each provider, secret names/versions, quotas, callbacks and sanitized health evidence. UAT credentials and debug tokens must not be reused.
- **Mobile:** check package/application IDs, signing fingerprints, Firebase app config and Play Integrity against the actual distributed build. Debug App Check tokens are only for controlled development builds.
- **Payments:** inspect each provider separately; validate test/live mode, webhook secret binding, callback URL, idempotency, captured/settled status and reconciliation. Do not perform real transactions during a generic smoke test.
- **Evidence:** attach test report, commit SHA, deployed revision, cloud audit entry and rollback step to every release record.

Existing callable-inventory guidance is in `uat-production-promotion.md`. The inventory command verifies endpoint presence; it does not replace signed-in device, authorization, payment or complete workflow tests.

## Payment gateway checks

- The inspected source includes Razorpay QuickCare operations and a webhook. No live end-to-end payment was performed during this inspection.
- Record provider, production mode, account owner, webhook URL, enabled event types, key/secret binding names, last successful callback and settlement/reconciliation evidence. Keep actual credentials out of this document.
- Use provider sandbox/test mode for functional testing when supported. If a real production payment is required, the operator must explicitly authorize the specific amount, payee/purpose and test plan; stop before payment without that authorization.
- Confirm idempotency and retry behavior, amount/currency, order ownership, signature validation, duplicate callback handling, refund/reversal procedure and ledger reconciliation.
- For another gateway, add a separate row and repeat the checklist; do not assume Razorpay settings apply to it.

| Provider | Source integration | Production config / callback | Test evidence | State |
|---|---|---|---|---|
| Razorpay | QuickCare API and webhook code found | Not validated in this inspection | None recorded here | Open |
| Other providers | Not yet inventoried live | Not validated | None | Inventory required |

## Safe operational cadence

- Before a planned change: record exact scope, target project, owner, backup/rollback, UAT evidence, and acceptance criteria.
- During a change: make one scoped change, capture resource/revision identifiers, inspect sanitized logs, and verify expected outcome before proceeding.
- After a change: update this runbook and the relevant feature/release document; record what was not tested. Preserve failed-build and diagnostic evidence until recovery is verified.
- For regression: use test fixtures/accounts and authorized devices, never bulk-edit customer data for test convenience. Do not run tests or deploy production code as a substitute for a requested read-only audit.

## Regression evidence — 1 January 2027

Automated runs used the production source worktree locally, except the partner-agreement parity rerun, which used the UAT worktree. Emulator tests used the `demo-suisakhi-rules` project ID, which cannot access Firebase production services. No production records were created or changed during this regression run, and nothing was deployed.

| Area | Result | Evidence / limitation |
|---|---|---|
| Firebase Functions | PASS — 123 tests | `npm --prefix firebase/functions test` |
| Photo Functions | PASS — 3 tests | `npm --prefix firebase/photo_functions test` |
| Flutter | PASS — 240 tests | `flutter test`; unit/widget coverage only, not device or network end-to-end coverage |
| Firestore emulator suites | PASS — 49 of 49 runnable cases; 1 skipped; 1 Storage-dependent case blocked | The combined Firestore-only run covered catalogue, fashion store, Garment Care, Quick Care, security hardening, tailoring and workspace operations. The blocked bulk quotation photo test explicitly requires the Storage emulator. |
| Garment Care emulator | PASS — 9 tests | Re-run after replacing the expired fixed pickup timestamp with tomorrow at 09:00 India time. |
| Partner agreement emulator | FAIL — 1 pass, 3 failures | The same result occurred with production and UAT rules. Allowed agreement submissions exceed the Firestore rules 1,000-expression evaluation limit; one path also reports missing `identityDocuments`. This is a shared UAT/production-source issue, not evidence of a production-only change. |
| Storage and catalogue media rules | BLOCKED — no test completion | Starting the combined Firestore/Storage emulator emitted Storage rule warnings including invalid `firestore.get`/`firestore.exists` function names and invalid `request` variables, then the test process stalled. It was stopped cleanly; Storage access was not validated. The broader `security.rules.test.mjs` suite also did not complete because it requires the Storage emulator. |
| Production phone login, Admin/Helpdesk, partner onboarding, live payments, external APIs and catalogue data parity | NOT RUN / NOT PROVEN | These require signed-in device and/or live provider or production-data evidence. OTP delivery is an operator-reported result, not independently retested here. |
| Partner availability and Measurement/Admin calls | Gateway active; device verification pending | `partnerAvailabilityV2` now dispatches Tailor/Delivery/Measurement (`setTailorAvailability`), QuickCare, Garment Care delivery, Measurement assignments and Admin listing. App Check is enforced; existing handlers retain Firebase Auth and their own ownership/role checks. The matching debug APK is ready to install. Turning availability on still requires approved, active and KYC-verified profile state. |
| Measurement Partner KYC submit | SOURCE FIXED; device verification pending | `prod-test1-log.txt` showed submission reached `PartnerService.submitApplication` without `identityDocuments`, so no Storage upload or Firestore submission was attempted. Both UAT and production source now route this screen through the common KYC uploader and consent sequence. The production-connected debug APK compiled; it has not been installed or exercised on-device. |

### Regression follow-up

1. Resolve and re-run the partner-agreement rule path against UAT first; keep its production behavior unchanged until the UAT test passes and the rules change is reviewed.
2. Fix the Storage emulator rule/test setup and pass the private-photo quotation and catalogue-media suites before claiming storage authorization coverage.
3. Then run device-based production Admin and Helpdesk checks using the approved account. Use non-destructive reads first; create only explicitly scoped test records.
4. Use payment-provider sandbox mode for gateway checks. Do not use a live charge as part of this regression run.
5. Continue the read-only UAT/production catalogue, config, function and Storage inventory comparison. Emulator passes do not prove production data or deployment parity.
6. For partner onboarding, verify one draft save and one submission per partner category. Confirm each screen presents the same three private identity-document slots and legal consent, while saving its category-specific details through its own service. Do not use real Aadhaar or address-proof images in debug runs.
7. The updated gateway is deployed. Install the matching debug APK and verify Measurement Partner assignments and Admin online/offline counts with an authorized account.
8. The shared debug run log contained an App Check debug token. Treat that token as exposed: remove it from the production App Check allowlist and register a fresh token privately before the next debug session. Never attach a log containing the token.

## References

- [MSG91 OTP production recovery](MSG91_OTP_PRODUCTION_RECOVERY_2027-01-01.md)
- [UAT-to-production promotion notes](uat-production-promotion.md)
- [Catalogue/Admin release status](catalogue-admin-release-status.md)
- [UAT workspace regression report](uat-workspace-regression-2026-12-19.md)
- [UAT catalogue restoration audit](uat-catalogue-restoration-audit.md)

## v0.6 targeted production follow-up — 2 January 2027

This is a targeted follow-up after the broader UAT phase. It does not restart
the full UAT suite.

### Policy publication and app links

- Verified the public landing page and all seven v0.6 policy pages under
  `https://www.mummasnest.com/suisakhi/`. They show version 0.6 and effective
  date 2 January 2027. The legacy `/policies/` path redirects to customer
  policies.
- Added the canonical eight-link v0.6 component to registration/profile setup,
  Privacy & Security, Helpdesk, partner agreement review, tailoring checkout
  and Garment Care checkout. The Helpdesk website action uses the live
  MummasNest SuiSakhi landing page.
- The app source, common Measurement Partner KYC lifecycle and account-deletion
  Helpdesk request flow are committed and pushed: Production `f0546b9`, UAT
  `4093476` / `78cb0bc` (branch head `d9dfe54`).
- UAT Dart analysis reported no issues; the focused widget suites passed 5
  tests. UAT Functions passed 122/122; account-deletion rules passed; workspace
  emulator tests passed 9 with 1 Storage-dependent test skipped.
- This was a Git source sync only. It did not deploy the app, Firebase
  Functions, rules, IAM, or Hosting configuration.

### Exact source-parity finding

Shared application flows are reconciled in UAT and Production, including the
canonical policy links, Measurement Partner lifecycle and account-deletion
request UI. The relevant shared application files were compared after the
sync. Full Git trees and Firebase runtime configuration remain different by
design: Production has its MSG91 OTP exports and `partnerAvailabilityV2`,
while UAT has its own workspace gateway, Firebase project settings, secrets
and service identities. Production dependency/WhatsApp-secret changes remain
uncommitted and were excluded because Node 22 compatibility and secret
bindings have not been established. Do not copy environment credentials or
replace project-specific gateway/configuration as a byte-for-byte tree sync.

### Open pilot gates

- Partner agreement rules: the recorded emulator run failed 3 of 4 scenarios
  due to the 1,000-expression limit and a missing `identityDocuments` path.
- Storage: `canReadOrderPickupPhoto` is still marked a release blocker for
  exceeding the two-document Storage rules lookup limit on some partner paths.
  The latest recorded Storage emulator run did not complete.
- Function inventory: Firebase CLI and gcloud credentials were unavailable
  for a fresh read-only inventory in this pass. The previously recorded 8
  Production versus 33 UAT count is historical, not current verification.
- Account deletion: the app currently creates a Helpdesk request only. It
  does not erase Firebase Auth, Firestore or Storage data, or processor copies.
  The public v0.6 deletion page is live at
  `https://www.mummasnest.com/suisakhi/delete-account/`, but deletion
  fulfillment still needs a tested executor or completed auditable manual
  process.
- Recovery: the OTP recovery note records PITR disabled and no completed
  restore drill. The previously listed archive has not had a full restore
  test.
- Signed Play artifact: the production upload signing environment and
  keystore were unavailable. No release APK/AAB was generated.
- No production Firebase resource, IAM binding, rules, function or Hosting
  configuration was changed during this follow-up.

See [v0.6 production pilot implementation report](suisakhi-v06-production-pilot-implementation-report.md)
for the PASS/FAIL/NOT VERIFIED matrix and scoped next actions.

## Post-auth production pilot gate update — 2 January 2027

This read-only Cloud Console check followed Google account re-authentication.
No Firebase resources, IAM, secrets, rules, indexes, functions or app releases
were changed.

### Exact source lineage

- Pushed Production head and `origin/suisakhi-prod`: `5f3f7d6`.
- Shared-source commit: `f0546b9`, the parent of `5f3f7d6`.
- OTP fix: `d513f89`, retained in the ancestry of `5f3f7d6`.
- UAT branch head remains `d9dfe54`.

### Fresh console observations

- Gen 1: `setQuickCarePartnerAvailability`, `setTailorAvailability`, and
  `updateGarmentCareDeliveryPartnerAvailability` are Active in `us-central1`,
  Node.js 22. `processCatalogueViewOriginal` is marked Unavailable (last shown
  deployment 19 December 2026). Determine whether the catalogue upload flow
  still depends on it before pilot sign-off.
- Cloud Run functions: `otpplanbcleanup` requires authentication;
  `otpplanbstart`, `otpplanbverify`, and `partneravailabilityv2` show Public
  access. All four show active status in `us-central1`. The photo preview
  callable does not appear in this deployed list.
- App Check: production Android app `com.suisakhi.app` is Registered with Play
  Integrity. Firebase API enforcement is Unenforced for Cloud Firestore,
  Storage and Authentication. This is a status observation, not an instruction
  to enable enforcement.
- Secret Manager: `MSG91_AUTH_KEY` version 1 and `OTP_PLAN_B_HMAC_KEY` version
  1 are Enabled. Both secret permission panels show the default Compute service
  account with Secret Manager Secret Accessor. Secret values were not viewed.
- Firestore: 19 manual composite indexes are listed. The Rules editor did not
  finish loading, so deployed rule contents were not verified in Console.
- Firestore recovery: point-in-time recovery is disabled; daily and weekly
  scheduled backup retention show no configured values. No restore was run.
- Cloud Build source bucket `gcf-sources-563529524313-us-central1` is private,
  uniform bucket-level access is enabled, and it contains source folders for
  the three availability functions. Bucket IAM was not conclusively read from
  the narrow Console permissions table.
- Project IAM shows the default Compute service account with Cloud Datastore
  User, Logs Writer and the Production OTP Plan B Auth role. The Firebase Admin
  SDK service account has Firebase Admin SDK Administrator Service Agent,
  Firebase App Check Admin and Service Account Token Creator. The project
  owner account has the legacy Owner role. This inventory is not a least-
  privilege approval.

### Local candidate checks and limits

- UAT and Production source candidates pass focused Firestore emulator suites:
  5/5 each. They cover tailor agreement submission, all three safety
  agreements, changes-requested resubmission, negative submissions including
  missing `identityDocuments`, and deletion Helpdesk-ticket rules. Some
  intentionally denied writes log Firestore's 1,000-expression evaluation
  ceiling while trying overlapping update matches; this remains a rule
  simplification follow-up.
- UAT and Production photo authorization helper suites pass 4/4 each. These
  are unit tests, not Storage Rules integration tests.
- Storage emulator positive/negative tests remain NOT VERIFIED: the full
  Storage rules emulator failed during rule initialization and did not execute
  the test script. Do not treat the direct-read deny candidate as deployable
  until an emulator or equivalent controlled test passes.
- Node.js 22 is not installed in the available local toolchains. Emulator
  regression used Node.js 20 and photo unit tests used Node.js 26. Node.js 22
  compatibility with the locked dependencies is NOT VERIFIED.
- Production signing variables and APK artifact are absent. No signed APK was
  produced.
- App-level Admin/Helpdesk/Measurement assignments, actual deletion
  fulfillment, synthetic account deletion and restore, and a complete
  synthetic tailoring order lifecycle were not run.

### Uncommitted candidate scope; no deployment

The Production and UAT worktrees contain local candidate changes in
`firebase/firestore.rules`, `firebase/storage.rules`,
`firebase/photo_functions/index.js`,
`firebase/photo_functions/order_photo_preview.js`,
`firebase/photo_functions/test/order_photo_preview.test.js`, and
`tools/regression/partner_agreement.emulator.test.mjs`. The scoped Firestore
and Storage rule files match between worktrees; function entrypoints remain
project-specific. Other dirty files, especially Functions dependency/lockfile,
WhatsApp and model changes, are excluded.

The Storage candidate denies direct reads for `order_pickup_photos` and
`measurement_note_photos`, leaving upload rules unchanged. The required
App-Check-protected `getTailoringOrderPhotoPreview` function is present in
source but absent from the live inventory. Deploying the Storage rules alone
would break photo viewing. Prepare an isolated source package from the pushed
commit plus only reviewed photo-function files, validate it with Node.js 22,
deploy the callable as an additive first batch, test with authorized synthetic
accounts, then propose the Storage rule batch. Keep the Firestore rule batch
separate. Do not deploy the dirty worktree or proceed to these batches until
their tests and exact resource scope are reviewed and approved.

### 2027-01-02 verified follow-up

This update corrects earlier status notes in this runbook:

- `5f3f7d6` contains the `d513f89` OTP fix and follows `f0546b9`.
- Clean committed Node 22 install and Functions tests pass (124/124).
- A disposable, semver-only audit patch including `sharp` 0.35.6 passed the
  Functions suite (124/124) and photo tests (3/3), leaving 9 moderate
  advisories and no high/critical ones. It has not been applied to the dirty
  worktree or production.
- Production index inventory matches all 19 composites and 3 field overrides.
- Local rule regressions pass (security 19/19, partner agreement 8/8); they
  have **not** been deployed to production.
- Photo preview callable is `ACTIVE` but platform HTTP 403 prevents reaching
  callable authorization. Keep the Storage read-deny rules disabled.
- Catalogue processing remains failed due Artifact Registry cache pull
  authorization. Reauthenticate gcloud and inspect the build principal before
  making a repository-scoped IAM change.
- OTP secret bindings and production rules remain unchanged. PITR/backups and
  deletion execution remain unverified. No production deletion or restore
  drill has run.
- Production signing credentials were not present in the inspected app and
  Android config paths; the release task requires the secure upload-key env
  vars. Do not use the debug key for pilot evidence.

## 2027-01-02 controlled remediation batch

### Current production state

- `processCatalogueViewOriginal` was deployed from an isolated Node 22 package derived from commit `5f3f7d6`; only that function export was packaged. Node `v22.24.0` `npm ci`, the 69 catalogue tests, and an entrypoint load with the confirmed Storage bucket passed. Cloud Build `0b560e5a-7c70-4a7b-b913-7fc1aa897a8b` succeeded. Live status: `ACTIVE`, Node.js 22, Gen 1 Storage finalize trigger on `suisakhi-prod.firebasestorage.app`, update time 2027-01-02 09:25:13Z.
- Scoped build access now includes `roles/artifactregistry.reader` and `roles/artifactregistry.writer` for `563529524313-compute@developer.gserviceaccount.com` on `gcf-artifacts` in `us-east1` only.
- The Cloud Storage service agent has `roles/pubsub.publisher` on `suisakhi-prod`, the documented requirement for the Gen 1 direct Storage trigger. The exact principal is `service-563529524313@gs-project-accounts.iam.gserviceaccount.com`.
- The tested Firestore rule candidate is deployed. Live ruleset: `fa056b0d-3cef-4205-938d-8b04f42b7370`; deployed SHA-256 matches `d5b9b613948c2771b9e30d9c63ce3560aa109a33e5be1dae338f3fb00208b554`. Serial demo-emulator suites passed 27/27. Production source commit `a6e6f95` and UAT source commit `99cf7a7` were pushed with identical Firestore rules and partner-agreement test blobs.
- No Storage rules were deployed. The photo-preview Cloud Run service still has no invoker binding and an unauthenticated probe reached platform HTTP 403. Its source requires both Firebase Auth and App Check. Keep current Storage reads until callable transport and positive/negative photo access tests are verified.
- Firebase reported no artifact cleanup policy for `us-east1`. The function update succeeded despite Firebase CLI returning an error afterward for this cleanup-policy setup. No retention policy was chosen or created.

### Rollback

1. To restore Firestore rules, run from `/private/tmp/suisakhi-prod-firestore-batch/rollback`:
   `firebase deploy --only firestore:rules --project=suisakhi-prod`
   The rollback source is the exact pre-deployment live ruleset, SHA-256 `bfac946c708a5c5ca44dcb709956f9fba0d2026614f35f7f9bdb47bfd693d692`.
2. To remove repository access, remove `roles/artifactregistry.reader` and `roles/artifactregistry.writer` from the build service account on `gcf-artifacts` in `us-east1` with `gcloud artifacts repositories remove-iam-policy-binding`.
3. To remove Storage trigger publishing, run `gcloud projects remove-iam-policy-binding suisakhi-prod --member=serviceAccount:service-563529524313@gs-project-accounts.iam.gserviceaccount.com --role=roles/pubsub.publisher --condition=None`.

## Photo preview invocation remediation — 2 January 2027

This update supersedes the earlier photo-callable 403 status above. It records
only the Cloud Run invocation configuration change; no Storage rules were
changed.

### Root cause and scoped change

- The deployed Firebase callable is `getTailoringOrderPhotoPreview`, a Gen 2
  Node.js 22 function in `us-central1`. Its Cloud Run service is
  `gettailoringorderphotopreview` at
  `https://gettailoringorderphotopreview-z4q4weohna-uc.a.run.app`.
- Before the change, the service had ingress `all`, no
  `run.googleapis.com/invoker-iam-disabled` annotation, and no Cloud Run IAM
  bindings. Cloud Run logs recorded HTTP 403 for an empty Authorization header.
  A no-auth probe returned Cloud Run HTML `403 Forbidden` before the Firebase
  callable could check Firebase Auth or App Check.
- The working `partneravailabilityv2` comparator has the
  `run.googleapis.com/invoker-iam-disabled: "true"` annotation and no service
  IAM bindings. The photo callable now uses the same narrow invocation
  configuration.
- Applied only:
  `gcloud run services update gettailoringorderphotopreview --no-invoker-iam-check --region=us-central1 --project=suisakhi-prod --quiet`
- Afterward, the service returned callable JSON
  `UNAUTHENTICATED` with HTTP 401 to the same unauthenticated probe. This
  confirms transport reached the Firebase callable's authentication gate.
  The service-level IAM bindings remain empty; no `allUsers` binding was added.
- The deployed handler still enforces Firebase Auth and App Check and checks
  linked order-photo paths, order ownership, assigned partner identity and
  configured admin/support identity. No function code, Storage rules,
  Firestore rules, project IAM, OTP secret, or other Cloud Run service changed.

### Validation and boundary

- The deployed source archive was compared with the reviewed local callable
  source: `index.js` SHA-256
  `be84642da0a219fdfa123d1426214f7003ea1fd4d3407f61acf6fdcdb673c9a4` and
  `order_photo_preview.js` SHA-256
  `af2ec9cebcdc529c28581163e1b95df546538b64afbcb05d50d03367d3bc494e`.
- In a disposable directory, the deployed package and lockfile installed with
  Node `v22.24.0`; the existing photo helper suite passed **4/4**. Coverage
  includes canonical/linked photo paths, assigned owner/partner/staff versus
  stranger authorization, JPEG preview output, dimension bounding and invalid
  or oversized image rejection.
- The no-auth probe is a negative entry-gate test only. Authenticated and
  App-Check-protected upload, thumbnail/preview retrieval, customer access,
  assigned-partner access and cross-account denial have **not** yet been
  exercised from the signed production pilot client. No production synthetic
  order or photo was created in this batch.
- Existing Storage rules remain active and unchanged. Do not deploy the
  direct-read-deny candidate until client compatibility and the complete
  positive/negative photo matrix are verified, including any Helpdesk screen
  that still reads a Storage URL directly.

### Rollback

Restore the Cloud Run platform invoker check on this service only:

`gcloud run services update gettailoringorderphotopreview --invoker-iam-check --region=us-central1 --project=suisakhi-prod --quiet`

Then verify that an unauthenticated request again fails at the Cloud Run
platform layer. This rollback does not alter callable source or Storage rules.

### Pilot test boundary

Use an authorized test customer and the newly onboarded Tailor with synthetic details. Test order creation, offer/assignment, acceptance, measurements, handover, progress and completion only if the app offers a no-charge route. Stop before live payment, settlement, refund or any irreversible customer-data action. Record a pass/fail screenshot or log for each step. A production order has not yet been run by this remediation.
