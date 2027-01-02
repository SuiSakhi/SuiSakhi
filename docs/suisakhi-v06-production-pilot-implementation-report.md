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
| UAT/Production shared app parity | PASS — RECONCILED | The reviewed shared app flows (canonical policy links, Measurement Partner KYC lifecycle, account-deletion Helpdesk request, and shared login routing) are synced in Production `f0546b9` and UAT `d9dfe54`. Full Git trees intentionally differ for Production MSG91 exports, separate UAT/Production callable gateways, Firebase settings, secrets and service identities. Remaining Production dependency/WhatsApp-secret changes are uncommitted and were excluded pending Node 22 compatibility and secret-binding review. |
| Firestore partner-onboarding rules | FAIL / NOT VERIFIED | The existing regression log records partner-agreement rule failures, including the 1,000-expression ceiling and a missing `identityDocuments` path. No rules change was made in this pass. |
| Storage access rules | BLOCKED | The existing `canReadOrderPickupPhoto` path is marked a release blocker because a partner authorization route can exceed Storage’s two-Firestore-document lookup limit. The Storage emulator suite has not completed. |
| Deployed Function inventory | NOT VERIFIED | Firebase CLI and gcloud credentials were unavailable for a fresh read-only inventory. The runbook’s last inventory recorded 8 Production functions versus 33 in UAT; that is historical evidence, not a current count. |
| Account deletion fulfillment | FAIL — INTAKE ONLY | The app creates and tracks a Helpdesk ticket. The checked-in workflow states this does not erase Auth, Firestore, Storage, order data or processor copies. No deletion executor or verified manual completion record was found. |
| Backup and restore | NOT VERIFIED | The recovery note records PITR disabled and no restore drill. A prior archive was listed, but its full restore was not tested. |
| Production Play signed APK | BLOCKED | The Gradle release gate requires the authorized production upload keystore and credentials. They were not present in the worktree or Downloads, and the required signing environment was unavailable. No release APK/AAB was generated. |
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
