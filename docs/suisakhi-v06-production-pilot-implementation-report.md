# SuiSakhi v0.6 production pilot implementation report

**Review date:** 2 January 2027
**Production project:** `suisakhi-prod`
**Policy pack:** v0.6, effective 2 January 2027
**Scope:** Targeted source reconciliation and evidence update; no broad UAT rerun and no Firebase deployment in this sync.

## Results

| Area | Result | Evidence / boundary |
|---|---|---|
| Public policy pages | PASS | The landing page and seven policy pages under `https://www.mummasnest.com/suisakhi/` loaded. Each showed v0.6 and the effective date; the legacy `/policies/` route redirected to customer policies. |
| App policy-link implementation | PASS — SOURCE PUSHED | The shared v0.6 link component is committed in Production `f0546b9` and the corresponding UAT source is committed in `4093476` / `78cb0bc` (UAT branch head `d9dfe54`). It covers profile registration, Privacy & Security, Helpdesk, partner agreement review, tailoring checkout and Garment Care checkout. The Helpdesk website action points to the live MummasNest landing page. No app build was deployed in this sync. |
| Dart analysis | PASS | `dart analyze` on the seven touched application files and the new link test reported no issues (`No issues found!`). The Dart process then printed a telemetry write error because the user-level `.dart-tool` directory is outside the writable sandbox; the analyzer itself completed successfully. |
| Policy-link widget test | PASS IN UAT | UAT focused Flutter suites, including the policy-link widget test, passed 5 tests. The Production copy is byte-identical to the tested UAT source. No new Production APK was built or installed in this sync. |
| UAT/Production shared app parity | PASS — RECONCILED | The reviewed shared app flows (canonical policy links, Measurement Partner KYC lifecycle, account-deletion Helpdesk request, and shared login routing) are synced in Production `f0546b9` and UAT `d9dfe54`. Current pushed Production HEAD is `5f3f7d6`, whose ancestry includes `f0546b9` and OTP fix `d513f89`. Full Git trees intentionally differ for Production OTP exports, separate gateways, Firebase settings, secrets and service identities. Remaining Production dependency/WhatsApp-secret changes are uncommitted and excluded. |
| Firestore partner-onboarding rules | PASS — LOCAL CANDIDATE / NOT DEPLOYED | Updated UAT and Production source candidates pass focused emulator tests 5/5 each, including missing `identityDocuments`. Some expected-denial cases log the 1,000-expression ceiling while evaluating overlapping update matches; simplify and retest before deployment. |
| Storage access rules | BLOCKED / NOT DEPLOYED | Local candidate denies direct reads for pickup and measurement-note photos, preserving upload rules, and routes previews through an App Check + Auth callable. Storage emulator startup failed before tests ran; the callable is absent from the live inventory. Do not deploy the rules until the callable is live and positive/negative Storage tests pass. |
| Deployed Function inventory | PARTIALLY VERIFIED | Firebase Console shows three active Gen 1 availability functions on Node.js 22 and one unavailable `processCatalogueViewOriginal`; Cloud Run shows active `otpplanbcleanup`, `otpplanbstart`, `otpplanbverify`, and `partneravailabilityv2`. `getTailoringOrderPhotoPreview` is not deployed. The live source inventory was read-only. |
| Account deletion fulfillment | FAIL — INTAKE ONLY | The app creates and tracks a Helpdesk ticket. The checked-in workflow states this does not erase Auth, Firestore, Storage, order data or processor copies. No deletion executor or verified manual completion record was found. |
| Backup and restore | FAIL / NOT VERIFIED | Firebase Console shows point-in-time recovery disabled and no daily or weekly scheduled backup retention. No restore drill was run. |
| Production Play signed APK | BLOCKED | Required production signing environment variables and `app-release.apk` are absent. No release APK/AAB was generated. |
| App Check for Play pilot | PARTIAL | Android `com.suisakhi.app` is registered with Play Integrity. Firebase API enforcement is Unenforced for Cloud Firestore, Storage and Authentication. Callable-level enforcement remains function-specific; distribution build behavior was not tested. |
| Node.js 22 locked-dependency validation | NOT VERIFIED | Node.js 22 is unavailable locally. Firestore emulator tests used Node.js 20; photo helper tests used Node.js 26. No dependency upgrades were included. |
| Firebase deployment in this sync | NOT PERFORMED | This Git source sync changed no Firebase resources, IAM, rules or Hosting configuration. The earlier scoped Production partner gateway deployment is recorded in the operations runbook; no APK/AAB was installed or released in this sync. |

## Changes committed in the source sync

- Added `lib/widgets/common/suisakhi_policy_links.dart` as the single source for all eight permanent URLs and linked it from registration/profile setup, Privacy & Security, Helpdesk, partner agreement review, tailoring checkout and Garment Care checkout.
- Updated the Helpdesk website action to open the public MummasNest SuiSakhi landing page.
- Synced the Measurement Partner common identity-document and legal-consent lifecycle and the account-deletion Helpdesk request flow.
- Added focused policy-link and Firestore account-deletion regression tests; UAT policy-link suites and account-deletion rules test passed.
- Pushed Production commit `f0546b9` and confirmed UAT branch head `d9dfe54`. This is a source sync, not an app or Firebase deployment.

## Targeted next actions

1. Shared app source reconciliation is complete. Keep the remaining Production Functions dependency/WhatsApp-secret/model changes isolated until Node 22 compatibility, secret bindings and UAT evidence are verified.
2. Resolve partner-agreement expression-limit and `identityDocuments` cases against the emulator before changing Production rules.
3. Replace or eliminate direct Storage reads for pickup photos while preserving the authenticated, App Check-protected preview callable; then run private-photo positive and negative emulator cases.
4. Obtain a fresh deployed Functions/rules/invoker/App Check inventory after Firebase CLI authentication is restored.
5. Define and test an actual deletion executor or an auditable restricted manual fulfillment process, and complete a synthetic-account deletion drill.
6. Complete a scoped backup and restore drill and verify monitoring/alerts.
7. Provide the authorized production Play upload key through the approved secure channel; verify the signed artifact’s certificate and App Check behavior before the tailor pilot.

## Release boundary

This report is implementation evidence only. The v0.6 execution instruction requires verified restricted-entry controls and separate production change authorization before deployment. Keep the pilot on UAT until those technical gates are satisfied.

## Post-auth production pilot gate update — 2 January 2027

### Live read-only findings

- Production source lineage is exact: pushed head `5f3f7d6`, parent/shared sync
  `f0546b9`, with OTP fix `d513f89` retained as an ancestor. UAT head is
  `d9dfe54`.
- Three Gen 1 availability functions are Active and show Node.js 22. The
  catalogue upload trigger `processCatalogueViewOriginal` is Unavailable.
- Four Cloud Run functions show active status: `otpplanbcleanup` requires
  authentication; `otpplanbstart`, `otpplanbverify`, and
  `partneravailabilityv2` show Public access. The source photo preview callable
  `getTailoringOrderPhotoPreview` is absent from the live inventory.
- Secret Manager shows enabled version 1 for `MSG91_AUTH_KEY` and
  `OTP_PLAN_B_HMAC_KEY`. The default Compute service account has Secret Manager
  Secret Accessor on both. Secret values were not viewed.
- Firestore shows 19 manual composite indexes. The Rules editor failed to
  finish loading, so deployed Firestore and Storage rule contents were not
  verified in Console.
- Firestore point-in-time recovery is off and scheduled daily/weekly backup
  retention is unconfigured. No backup restore was performed.
- The Android app is registered with Play Integrity, while Firebase API
  enforcement is Unenforced for Firestore, Storage and Authentication.

### Local source candidates and test evidence

- Scoped local changes touch only `firebase/firestore.rules`,
  `firebase/storage.rules`, `firebase/photo_functions/index.js`,
  `firebase/photo_functions/order_photo_preview.js`, its unit test, and the
  partner agreement emulator test. The rule files are byte-identical between
  UAT and Production worktrees; function entrypoints remain project-specific.
- Focused Firestore emulator suites passed 5/5 in both source worktrees. Photo
  helper suites passed 4/4 in both worktrees. Some intentionally denied
  Firestore writes still log the 1,000-expression evaluation ceiling.
- Storage emulator tests remain unverified because the full rules emulator
  failed during rule initialization and never ran the tests.
- No production Firebase resource, IAM, secret, rules, function, index or
  Hosting configuration changed. No app build was created.
- The working trees contain unrelated Functions/dependency lockfile,
  WhatsApp-secret and catalogue model changes. They are excluded from any
  production batch.

### Controlled deployment proposal

Do not deploy the Storage read-deny rules before the preview callable is
deployed and tested; that would break current photo viewing. First validate an
isolated photo-function source package from commit `5f3f7d6` plus only the
reviewed callable files, using Node.js 22 and the committed compatible lock.
Then propose a callable-only additive batch for approval. Use authorized
synthetic accounts to test assigned partner, owner/Admin and stranger access;
only after that passes, propose the Storage rule batch. Keep the Firestore
rules batch separate. Do not deploy until Storage positive/negative testing,
Node.js 22 validation, and exact resource scope have passed review.

### 2027-01-02 execution update

This section supersedes earlier status above where deployment or test state
has changed. No production change was deployed in this execution; remaining
deployment gates are technical blockers listed below.

- Release lineage reconciled: Production `5f3f7d6` is directly after report
  commit `f0546b9`; OTP fix `d513f89` is an ancestor of the Production head.
- From a clean archive of committed `5f3f7d6`, Node.js `v22.24.0` completed
  `npm ci`; the existing Functions suite passed **124/124**. The committed
  lockfile still reports 17 production-tree advisories: 1 critical, 3 high,
  12 moderate and 1 low. No automatic or major dependency upgrade was applied.
- In a disposable Node 22 copy, non-forced `npm audit fix` plus the targeted
  `sharp` `0.35.4` → `0.35.6` patch passed Functions **124/124** and photo
  function tests **3/3**. The copy reported 9 moderate advisories and no high
  or critical findings. This dependency candidate was **not** copied to the
  dirty worktree or deployed.
- Production Firestore index inventory revalidated against
  `firestore.indexes.json`: **19/19** composite indexes and **3/3** field
  overrides semantically match, normalizing server-added defaults.
- The current uncommitted Firestore/Storage rule candidates passed the
  Firestore/Storage emulator suites: security rules **19/19** and partner
  agreement **8/8**. Photo helper tests passed **4/4** on Node 22. These are
  local test results, not proof of deployed production behavior.
- The deployed Node 22 `getTailoringOrderPhotoPreview` function is now
  `ACTIVE`, but a single unauthenticated probe returned platform HTML HTTP
  `403` before callable Auth/App Check checks. The Storage direct-read-deny
  candidate remains **not deployed** because the compatible preview path is
  not yet verified reachable.
- `processCatalogueViewOriginal` remains **FAILED**. The inspected Cloud Build
  record fails while pulling the Artifact Registry cache image with missing
  `artifactregistry.repositories.downloadArtifacts` on `gcf-artifacts` in
  `us-east1`. The build service account was not verified because local gcloud
  credentials require interactive reauthentication. No IAM change was made.
- OTP functions remain active and the existing `MSG91_AUTH_KEY` and
  `OTP_PLAN_B_HMAC_KEY` version-1 bindings were left unchanged. No production
  rules, indexes, IAM, secrets, backup settings or app builds changed.
- Backup/PITR remains unconfigured; account-deletion code remains intake-only,
  with no executor or restore evidence. No production account was deleted.
- The Android Gradle release task requires the production upload-key
  environment variables. Only the Android debug keystore was found in the
  checked app and `~/.android` paths. No release APK was built or signed.

### Next scoped actions

1. Reauthenticate gcloud locally with `gcloud auth login
   connect@suisakhi.com`, then `gcloud config set project suisakhi-prod`.
   Inspect the failed build's `serviceAccount` before proposing
   `roles/artifactregistry.reader` on the single `gcf-artifacts` repository.
2. Review the photo function's Cloud Run invoker policy and the applicable
   organization policy. Keep Storage direct reads unchanged until the
   Firebase callable transport reaches the handler and authorized positive /
   negative access tests pass. Do not weaken Auth or App Check.
3. Save exact active Firestore and Storage rule sources before any rule
   deployment; deploy and verify Firestore separately from Storage.
4. Establish backup retention and a restore drill before using production
   account deletion; deletion remains blocked for the pilot until a verified
   executor and recoverable test data exist.
5. Use the existing production upload key only from its secure local
   environment. For Play Integrity verification, distribute through the
   intended Play testing track; a debug-signed or sideloaded build is not
   accepted as production evidence.

## Controlled production remediation update — 2 January 2027

This update supersedes the earlier entries above for the catalogue function and Firestore partner-application rules. The Storage photo-read gate and pilot data-flow checks remain open.

### Completed batches

| Area | Result | Evidence |
|---|---|---|
| `processCatalogueViewOriginal` | PASS — DEPLOYED | Isolated package used the committed Node 22 manifest/lockfile from `5f3f7d6`; only the `processCatalogueViewOriginal` export was included. On Node `v22.24.0`, `npm ci`, 69 catalogue tests, and an entrypoint load with the confirmed production bucket passed. Cloud Build `0b560e5a-7c70-4a7b-b913-7fc1aa897a8b` succeeded. Live function is `ACTIVE`, runtime `nodejs22`, Storage finalize trigger on `suisakhi-prod.firebasestorage.app`, updated 2027-01-02 09:25:13Z. |
| Build and trigger IAM | PASS — NARROW GRANTS | The default Compute build service account has `roles/artifactregistry.reader` and `roles/artifactregistry.writer` on repository `gcf-artifacts` in `us-east1`. The Cloud Storage service agent `service-563529524313@gs-project-accounts.iam.gserviceaccount.com` has `roles/pubsub.publisher` on `suisakhi-prod`, required to configure the Gen 1 Storage trigger. No project-wide Artifact Registry grant was made. |
| Firestore partner applications | PASS — DEPLOYED | Firestore-only candidate passed serial demo-emulator suites: **27/27** across partner-agreement and security rules. Coverage includes partner submission with all three KYC document references, resubmission, draft edits, Admin review/rejection, Storage identity-document positive access, and cross-account/unauthenticated denials. Active release is `projects/suisakhi-prod/rulesets/fa056b0d-3cef-4205-938d-8b04f42b7370`; deployed rule SHA-256 `d5b9b613948c2771b9e30d9c63ce3560aa109a33e5be1dae338f3fb00208b554`, matching the tested source. Production source commit `a6e6f95` and UAT source commit `99cf7a7` contain identical rule and test blobs; both branches are pushed. |
| Photo preview callable invocation | PASS — NARROW CONFIG CHANGE | `getTailoringOrderPhotoPreview` runs in `us-central1` on Cloud Run service `gettailoringorderphotopreview`. Before the change, Cloud Run logs and a no-auth probe showed platform HTTP 403 before Firebase Auth/App Check. Applied `gcloud run services update gettailoringorderphotopreview --no-invoker-iam-check --region=us-central1 --project=suisakhi-prod --quiet`, matching working `partneravailabilityv2`. The same probe now returns callable JSON `UNAUTHENTICATED` / HTTP 401. Cloud Run IAM bindings remain empty; no `allUsers` binding was added. |
| Photo access and Storage direct-read policy | PARTIAL / NOT READY FOR RULE CHANGE | The deployed Node 22 source archive matches the reviewed callable source. On Node `v22.24.0`, `npm ci` succeeded and the focused photo helper suite passed **4/4**, covering linked-path authorization and image size/preview bounds. Existing Storage rules remain unchanged. Positive authenticated/App Check upload and retrieval, assigned-partner/customer access and cross-account denial have not yet been verified from the signed production client. |

Firebase CLI printed a missing Artifact Registry cleanup-policy warning after the catalogue update. The update operation itself succeeded and the live function is Active. No automatic artifact-retention policy was created; set one only after choosing a documented retention period.

### Remaining pilot blockers

- Run authenticated/App Check positive photo upload/preview tests and cross-account negative tests from the signed production pilot client before considering Storage read-deny rules. Include any Helpdesk path that directly reads Storage URLs.
- No real or synthetic tailoring order lifecycle was run in production. Use a designated test customer and the newly onboarded tailor, synthetic order details, and stop before any live payment.
- No production account deletion executor or synthetic deletion/restore drill is verified. Firestore PITR and scheduled backup retention remain unconfigured.
- No signed production-connected APK was built: the authorized upload-keystore environment is not present in the checked local paths. Sideloaded builds are not App Check/Play Integrity evidence.
- Admin/Helpdesk end-to-end actions and assigned-partner order/photo access remain not verified in the production app.

### Rollback references

- Firestore rules rollback copy is at `/private/tmp/suisakhi-prod-firestore-batch/rollback/firestore.rules`, SHA-256 `bfac946c708a5c5ca44dcb709956f9fba0d2026614f35f7f9bdb47bfd693d692`. From the adjacent rollback directory, run `firebase deploy --only firestore:rules --project=suisakhi-prod` to restore the exact pre-batch rules.
- Remove only the Artifact Registry grants with `gcloud artifacts repositories remove-iam-policy-binding gcf-artifacts --location=us-east1 --project=suisakhi-prod --member=serviceAccount:563529524313-compute@developer.gserviceaccount.com --role=roles/artifactregistry.reader` and the same command with `--role=roles/artifactregistry.writer`.
- Remove only the Storage trigger publisher grant with `gcloud projects remove-iam-policy-binding suisakhi-prod --member=serviceAccount:service-563529524313@gs-project-accounts.iam.gserviceaccount.com --role=roles/pubsub.publisher --condition=None`.
