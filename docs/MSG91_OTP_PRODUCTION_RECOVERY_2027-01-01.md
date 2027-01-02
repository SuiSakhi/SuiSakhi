# SuiSakhi Production MSG91 OTP Recovery

**Recovery date:** 1 January 2027
**Firebase project:** `suisakhi-prod`
**Working comparison environment:** `suisakhi-uat`
**Outcome:** Real-number OTP delivery, verification, and sign-in reported working; broader regression testing remains pending.
**Git checkpoint:** `d513f89` (`fix(auth): enable production MSG91 OTP authentication`) is included in Production commit `f0546b9`, pushed to `origin/suisakhi-prod` on 2 January 2027.

## 1. Incident summary

MSG91 OTP authentication was working in UAT, but Production initially returned HTTP 503 during OTP initiation. After Firestore access was corrected, SMS delivery succeeded, but verification was blocked first at Cloud Run invocation and then at Firebase custom-token generation. The core OTP flow was not identified as the root cause; the observed failures aligned with differences in cloud runtime authorization and invocation configuration.

The investigation used read-only configuration comparisons, sanitized function logging, scoped diagnostic deployments, and controlled real-number tests. No Firestore rules change or customer-data migration was performed.

## 2. UAT versus Production differences

| Area | Working UAT | Production before correction | Production correction |
|---|---|---|---|
| Runtime identity | Dedicated `otp-plan-b-uat@suisakhi-uat.iam.gserviceaccount.com` | Shared `563529524313-compute@developer.gserviceaccount.com` | Retained existing Production identity temporarily; permissions aligned |
| Firestore access | `roles/datastore.user` | Only `roles/logging.logWriter` observed at project level | Added conditional `roles/datastore.user` for `(default)` database |
| Callable invocation | UAT verification worked | Cloud Run rejected unauthenticated pre-login Verify requests | Disabled Invoker IAM check for `otpplanbverify`; verified `true` |
| Firebase Auth user access | UAT custom role `otpPlanBUatRuntime` | No equivalent role observed | Created and assigned `otpPlanBProdRuntime` |
| Custom-token signing | UAT runtime service account had Token Creator self-binding | No explicit binding on Production runtime service account | Added service-account-level Token Creator self-binding |
| OTP implementation | Working | Core implementation matched intended flow | Diagnostic logging deployed; no OTP validation algorithm change |

## 3. Failure sequence and evidence

1. **OTP Start HTTP 503.** Callable verification reached the backend; a sanitized error logged `name: 'Error', code: '7'`. This was consistent with a Google Cloud permission failure. The default Firestore database existed in `asia-south1` and was Firestore Native.
2. **Firestore IAM correction.** Added database-scoped Firestore document access for the Production runtime identity. Subsequent tests received MSG91 SMS promptly, supporting the diagnosis.
3. **OTP Verify invocation failure.** `otpplanbverify` logged requests rejected as unauthenticated at the Cloud Run layer. Unlike working `otpplanbstart`, its Invoker IAM check was not disabled. After correcting that setting, callable request verification passed.
4. **OTP Verify HTTP 503.** The original Verify revision provided insufficient application error detail. A scoped diagnostic deployment added safe stage markers.
5. **Custom-token signing failure.** The diagnostic log reached `VERIFY_CUSTOM_TOKEN`, then logged `auth/insufficient-permission`. UAT had a service-account-level Token Creator self-binding absent in Production.
6. **Signing permission correction.** Added and verified the corresponding Production self-binding. A subsequent real-number end-to-end sign-in was reported successful.

**Evidence boundary:** A successful IAM update or function deployment alone did not prove recovery. The final functional confirmation came from the user's successful production login test. Multiple-number and broader regression coverage were still in progress.

## 4. Production changes applied

### 4.1 Firestore IAM

**Runtime principal:** `serviceAccount:563529524313-compute@developer.gserviceaccount.com`
**Role:** `roles/datastore.user`
**Condition title:** `OTPFirestoreDefault`
**Condition expression:**

```text
resource.name=="projects/suisakhi-prod/databases/(default)"
```

This allows the shared runtime identity to perform the Firestore transactions needed for OTP challenge and rate-limit records within the default database. The role is database-scoped, **not collection-scoped**.

### 4.2 Cloud Run pre-login invocation

The OTP Start and Verify callable services require access before a user has a Firebase Auth session. The relevant setting was verified on both services:

```text
run.googleapis.com/invoker-iam-disabled: 'true'
```

For Verify, the correction was applied with:

```bash
gcloud run services update otpplanbverify \
  --region=us-central1 \
  --project=suisakhi-prod \
  --no-invoker-iam-check
```

**Security distinction:** Disabling the Cloud Run Invoker IAM check does not disable Firebase App Check or bypass the server-side OTP validation. Callable source continued to declare `enforceAppCheck: true`.

### 4.3 Firebase Authentication user access

Created the Production custom role:

```text
projects/suisakhi-prod/roles/otpPlanBProdRuntime
```

With only:

```text
firebaseauth.users.get
firebaseauth.users.create
```

Assigned to the Production OTP runtime service account. This mirrored the working UAT custom role `projects/suisakhi-uat/roles/otpPlanBUatRuntime`.

### 4.4 Firebase custom-token signing

On the **Compute service-account resource itself**, granted:

```text
Member: serviceAccount:563529524313-compute@developer.gserviceaccount.com
Role:   roles/iam.serviceAccountTokenCreator
```

This was a **self-binding**, not a project-wide Token Creator grant. It addressed the observed `auth/insufficient-permission` failure at `auth.createCustomToken(user.uid)`.

**Security trade-off:** The Compute identity is shared by `otpPlanBStart`, `otpPlanBVerify`, and `otpPlanBCleanup`; the added permissions are available to workloads running as that identity. A dedicated Production OTP service account is the recommended hardening follow-up.

## 5. Application and deployment scope

| Component | What changed / what did not |
|---|---|
| `firebase/functions/msg91_otp.js` | OTP callable definitions and sanitized unexpected-error logging; scoped diagnostic source matched the main implementation at the time of comparison |
| `firebase/functions/msg91_otp_flow.js` | Core challenge, rate limiting, MSG91 verification, Firebase Auth and custom-token flow; temporary Verify diagnostic copy added six logging statements without changing decisions |
| `firebase/functions/index.js` | MSG91 OTP import and exports staged/committed selectively; unrelated WhatsApp edits excluded from the auth commit |
| `lib/screens/auth/login_screen.dart` | Enabled MSG91 callable path for both UAT and Production; other Firebase projects retained existing phone-auth path |
| `otpPlanBStart` | Scoped diagnostic deployment; latest observed ready revision `otpplanbstart-00003-moy` |
| `otpPlanBVerify` | Scoped stage-marker diagnostic deployment; latest observed ready revision `otpplanbverify-00003-kuh` |
| `otpPlanBCleanup` | No diagnostic deployment during this recovery |
| `processCatalogueViewOriginal` | Not targeted |
| Firestore security rules | Not changed |
| WhatsApp alerts | Not activated or deployed as part of OTP recovery |
| MSG91/OTP secrets | Existing `MSG91_AUTH_KEY` and `OTP_PLAN_B_HMAC_KEY` version `1` bindings retained; values not stored in Git |

Diagnostic stage markers used: `VERIFY_CHALLENGE_READ`, `VERIFY_MSG91`, `VERIFY_MSG91_FAILED`, `VERIFY_CHALLENGE_UPDATE`, `VERIFY_AUTH_USER`, and `VERIFY_CUSTOM_TOKEN`. These log stage labels, not phone numbers, OTPs, challenge IDs or secret values.

## 6. Git checkpoint and reproducibility

**Production commits pushed:** `d513f89` contains the OTP recovery source; `f0546b9` adds the reviewed UAT shared-app sync and includes `d513f89` in the pushed branch history. The branch push does not reproduce Firebase IAM or Cloud Run settings.

**OTP commit:**

```text
d513f89 fix(auth): enable production MSG91 OTP authentication
```

Files committed:

- `firebase/functions/msg91_otp.js`
- `firebase/functions/msg91_otp_flow.js`
- `firebase/functions/index.js` (OTP-only import and exports)
- `lib/screens/auth/login_screen.dart`
- `docs/uat-production-promotion.md`

The commit intentionally excluded unrelated WhatsApp, Catalogue, Garment Care, QuickCare and other service changes. Temporary diagnostic workspace files were also not included.

**Remaining repository / runtime follow-up:**

- The `d513f89` OTP commit is pushed as part of `f0546b9`.
- Production dependency manifest/lockfile changes remain separate and uncommitted. The tested local environment used `firebase-admin@13.10.0` and `firebase-functions@7.4.1`, while the UAT baseline remains `12.x` / `5.x`; the lock resolves some packages declaring Node `>=24.12.0` while Functions are configured for Node 22. Validate Node 22 compatibility and promote through UAT before including or deploying this migration.
- The runtime configuration/WhatsApp secret migration also remains uncommitted and needs a production secret-binding review.
- Record the cloud IAM and Cloud Run configuration in infrastructure/release documentation; Git source commits do **not** reproduce these settings automatically.

## 7. Testing and release criteria

**Observed successful:** Production real-number SMS delivery and a successful end-to-end OTP sign-in reported by the tester.

**Continue regression testing:**

1. Existing customer signs in and sees the correct account/profile and historical data.
2. New customer receives an auto-created default Customer profile.
3. Logout, repeat login, and session persistence work.
4. Invalid, expired and reused OTPs are rejected; rate limits remain effective.
5. Partner profile selection, family members, measurements and order history remain intact.
6. Check that production logs contain no sensitive phone numbers, OTP values, credentials or raw MSG91 responses.
7. Verify IAM/Invoker settings after any future Firebase Functions deployment.

Use only test numbers owned by or authorized for the team. Avoid repeated SMS attempts that trigger rate limits.

## 8. Security and operational follow-ups

- **High priority:** Create a dedicated `suisakhi-prod` OTP runtime service account, following the UAT model; migrate with a scoped deployment and regression test. Do not switch identities during unrelated releases.
- **High priority:** Preserve exact dependency versions in a reviewed lockfile and use `npm ci` for repeatable builds; promote upgrades through UAT.
- **Medium priority:** Remove temporary diagnostic markers after stabilization through a separate, tested release; retain safe error-category logging as appropriate.
- **Medium priority:** Review the database-wide Firestore role and service-account-level signing grant under least privilege; do not grant project-wide Editor/Owner or Token Creator to fix OTP.
- **Medium priority:** Preserve the external backup and isolated diagnostic workspace until the dependency baseline and IAM documentation are reviewed; the source push is confirmed.
- **Medium priority:** Consider Firestore backup/PITR policy separately; the database reported delete protection enabled and PITR disabled during investigation.

## 9. Lessons learned

1. Matching source code is not sufficient: compare UAT and Production **runtime identities, IAM bindings, secrets, Cloud Run settings and deployed revisions**.
2. Cloud Run Invoker IAM and Firebase App Check are distinct security layers.
3. HTTP 503 may be an application-mapped error; inspect sanitized backend logs and exact failing stages.
4. The Firebase Admin SDK uses IAM for server-side Firestore operations, not client-side Firestore security rules.
5. Firebase Auth user management and custom-token signing require different permissions.
6. Make scoped, reversible changes, validate each result, and avoid deploying unrelated functions from a broad worktree.
7. Preserve operational cloud configuration separately from source-control history.

## 10. Recovery checkpoint

- Production OTP sign-in: **working in reported test**, broader regression pending.
- Firebase Functions: Node.js 22, `us-central1`; Firestore `(default)` in `asia-south1`.
- Runtime service account: `563529524313-compute@developer.gserviceaccount.com` (temporary shared identity).
- Production Git commit `d513f89` is included in pushed branch commit `f0546b9` (`origin/suisakhi-prod`).
- Diagnostic workspace: `/Users/apple/.codex/worktrees/suisakhi-otp-diagnostic` (retain temporarily).
- External backup: `/Users/apple/.codex/worktrees/prod-backup/suisakhi-full-backup-31_dec_26.tar` (archive listing validated, full restore not tested).

**Change-control rule:** Do not redeploy all functions, modify IAM, rotate secrets, delete the diagnostic directory, or update dependencies without a reviewed scope, rollback checkpoint and UAT validation.
