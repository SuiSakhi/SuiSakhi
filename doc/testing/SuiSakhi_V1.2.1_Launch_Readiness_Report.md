# SuiSakhi V1.2.1 Launch Readiness and Regression Report

**Execution date:** 2026-12-06 (Asia/Kolkata)  
**Scope:** Approved December 2026 launch scope, four core transactional categories plus supporting design and Helpdesk-assisted Rental/Event requests  
**Readiness decision:** **NOT READY for commercial release.** Local regressions pass, but critical lifecycle, payment, notification, and operational scenarios remain unverified. The current Storage Rules draft also exceeds Cloud Storage's Firestore document access limit in participant paths and must not be deployed.

## Build and environment record

| Item | Recorded value |
|---|---|
| Git HEAD | `c371f0264d09cae0de6d72b9bd781e3e63c2e638` (`feat: update partner workflows and admin operations`, 2026-11-27) |
| Validated commit | None. HEAD is not confirmed as the business-validated release commit. |
| Worktree | Dirty; preserve snapshot at `/private/tmp/suisakhi-v1_2_1-preservation/manifest.json`. No reset, clean, commit, or checkout was performed. |
| Worktree fingerprint | Current tracked diff SHA-256 (excluding `doc/testing/`): `142720becad8c7372acd0280da48360a9a5b62ddeabdeeb82b5efa06d8f436d6`; untracked manifest SHA-256: `19b3eb4a2c7b91744f07b438c83e1f3d6cd8c507ba0843242e50e4cdee8f48cd` (17 files; sorted relative paths and file bytes, excluding `doc/testing/`, generated dependency/build caches, and generated Flutter environment copies). |
| App version | `1.0.0+1` from `pubspec.yaml`; no new APK/IPA was built. |
| Functions runtime | Node 22; `firebase-functions` dependency range `^5.0.0`. |
| Firebase environment | Firestore and Storage emulators only, project ID `demo-suisakhi-rules`. No shared Firebase project was contacted. |
| Data | Synthetic accounts and orders only. No live payment, refund, payout, or customer data. |
| Deployment | None. No push, merge, release tag, or production action. |

## Changes prepared in the dirty worktree

- Preserved the approved V1.1 architecture under `doc/architecture/`.
- Added local rules-emulator coverage for order reads, event history, query compatibility, private order media, offered-Tailor design references, and pickup-evidence upload.
- Tightened customer-fabric ownership and partner access checks, removed an unrelated-user Storage read path, and ensured cancelled tailoring orders are filtered from active Measurement Partner assignments.
- Added unit and Firestore-emulator coverage for cancellation/refund state, Admin/Helpdesk fee review, duplicate cancellation, shared inbound pickup visibility/action, Helpdesk-assisted Rental/Event requests, synthetic Garment Care checkout/order creation and sandbox payment controls for Garment Care and Quick Care. The Garment Care payment test exposed and fixed an out-of-scope `deliveryGroupId` reference after the transaction.
- Added an Admin/Helpdesk cancellation-fee review callable and UI. The review requires a reason, records actor and fee changes, and sets any refund to `pending_helpdesk_review`; it does not issue a refund.
- Added categorized regression commands, including local Quick Care sandbox-payment coverage. The `launch` command intentionally exits `2` while required scenario coverage remains unverified.

These source changes have not been deployed. The order-photo, customer-fabric, and order-instruction Storage conditions are marked in source as release blockers because their current cross-service lookup paths can exceed the Storage Rules limit.

## Regression execution

| Command / suite | Result | Coverage limit |
|---|---|---|
| `npm --prefix firebase/functions test` | **PASS — 18/18** | Eight tailoring cancellation/active-assignment policy cases and ten existing Smart Assist unit cases. Does not exercise Functions transactions, payment providers, assignment concurrency, or notifications. |
| `flutter test --no-pub` | **PASS — 196/196** | Existing catalogue/design reconstruction and Smart Assist tests plus three shared-pickup visibility unit cases. Other category lifecycles, payment, invoice, notification, and order-journey UI integration remain untested. |
| `flutter analyze --no-pub` | **PASS — no issues** | Static analysis only; does not validate runtime flows. |
| Firestore + Storage and callable emulator suites | **PASS — 19/19** | Seven synthetic rules cases, five callable lifecycle cases for cancellation, fee review, shared pickup and Helpdesk requests, five Garment Care checkout/payment cases, and two Quick Care sandbox payment cases. Emulator success does not override the production Storage Rules lookup limit described below. |
| `npm --prefix tools/regression run launch` | **INCOMPLETE — exit 2 by design** | All available suites passed; command lists missing mandatory launch evidence as `NOT VERIFIED`. Exit 2 is not a failed test assertion. |

The emulator command was `FIREBASE_CLI_DISABLE_UPDATE_CHECK=1 firebase emulators:exec --project demo-suisakhi-rules --only firestore,storage "npm --prefix tools/regression run test:security && npm --prefix tools/regression run test:tailoring-emulator && npm --prefix tools/regression run test:garment-care-emulator && npm --prefix tools/regression run test:quick-care-emulator"`. The launch runner invokes these emulator suites alongside Functions and Flutter tests.

### Executed scenario traceability

| ID | Category / requirement reference | Expected result | Actual result | Status | Automated evidence |
|---|---|---|---|---|---|
| SEC-01 | Common security — customer, assigned Partner, current offered Tailor, Admin, Helpdesk | Authorized participants read the order; unrelated identities are denied | All configured role fixtures read as expected; outsider denied | PASS — emulator | Firestore rules; `security.rules.test.mjs` |
| SEC-02 | Common security — order history | Event history uses the parent order access boundary | Authorized parent readers can read history; unrelated reader denied | PASS — emulator | Firestore event rule; rules test |
| SEC-03 | Common security — scoped queries | Customer, Tailor, Delivery and Admin queries return only allowed rows | Representative scoped queries succeed under the rules | PASS — emulator | Firestore rules; rules test |
| SEC-04 | Common privacy — order photos | Owner, assigned participants and operations can access; others cannot | Synthetic access cases pass | PASS — emulator; production Storage-rule limit remains a blocker | Storage rules; rules test |
| SEC-05 | Common privacy — unrelated category photos | Unrelated identities cannot read another category's photo | Synthetic denial passes | PASS — emulator | Storage rules; rules test |
| SEC-06 | Stitching — selected design privacy | Current offered Tailor can read the customer's selected design reference | Synthetic offered-Tailor case passes | PASS — emulator; production Storage-rule limit remains a blocker | Storage rules; rules test |
| SEC-07 | Stitching — pickup evidence | Only the assigned Partner can upload order pickup evidence | Assigned upload succeeds and unauthorized upload is denied | PASS — emulator; production Storage-rule limit remains a blocker | Storage rules; rules test |
| SEC-08 | Stitching / Partner — shared inbound pickup | Same authenticated account can query its canonical pickup when assigned to its Delivery profile | Scoped query returns the shared pickup | PASS — emulator | `security.rules.test.mjs` |
| ST-PU-01 | Stitching / Partner — Measurement workspace pickup visibility | Measurement workspace shows one active same-account pickup and omits canceled history | Same-account Delivery-profile assignment appears; canceled order is suppressed | PASS — synthetic account/order | `measurement_partner_assignments_screen.dart`; visibility unit and callable emulator tests |
| ST-PU-02 | Stitching / Partner — pickup custody | Assigned same-account profile collects the canonical task once | First collection succeeds; duplicate completion is rejected with no second event | PASS — emulator | `advanceProductionDeliveryOrder`; `tailoring.emulator.test.mjs` |
| HD-01 | Helpdesk — Rental/Event launch requests | Shared ticket preserves customer/category, supports Helpdesk update and customer closure, and creates no transactional order | One synthetic request of each type followed the shared ticket path; no service order was created | PASS — emulator | `createCustomerSupportTicket`, `updateHelpdeskTicket`, `updateCustomerServiceRequest`; `tailoring.emulator.test.mjs` |
| CAN-01 | Stitching — pre-pickup cancellation | Zero fee and full paid refund entitlement before physical pickup | Policy calculation returned zero fee and full paid amount | PASS — unit calculation only | `core_tailoring_policy.js` tests |
| CAN-02 | Stitching — post-pickup cancellation | Configured default 10% of full approved value, capped at paid amount | Policy calculations returned the approved fee/refund values | PASS — unit calculation only | `core_tailoring_policy.js` tests |
| CAN-03 | Stitching — historical custody states | Legacy picked-up and at-Tailor states count as physical custody | Both legacy states classify as post-pickup | PASS — unit calculation only | `core_tailoring_policy.js` tests |
| CAN-04 | Stitching — Admin/Helpdesk fee review | Authorized adjustment requires a reason, is bounded by amount paid, and leaves refund pending review | Unauthenticated role denied; reason/amount guards and audit event pass; no refund issued | PASS — emulator | `adjustOrderCancellationFee`; `tailoring.emulator.test.mjs` |
| CAN-05 | Stitching / Partner — canceled task visibility | Canceled or unfinalized orders are not active Measurement Partner assignments | Predicate and assignment listing exclude these orders | PASS — unit and emulator | `isActiveCoreTailoringOrder`; assignment callable test |
| GC-PAY-01 | Garment Care — sandbox invoice payment | Valid invoice payment updates invoice, payment, order, group and audit event once; retry is idempotent | State transitioned to paid; repeat returned already-paid and wrote no second event | PASS — emulator; no money moved | `completeSandboxGarmentCarePayment`; `garmentcare.emulator.test.mjs` |
| GC-PAY-02 | Garment Care — payment authorization | Only invoice owner can pay; live mode refuses sandbox payment without mutation | Other customer denied; live-mode guard left invoice/payment unchanged | PASS — emulator | `garmentcare.emulator.test.mjs` |
| GC-CHECKOUT-01 | Garment Care — checkout duplicate protection | Same active profile retry returns existing checkout/order IDs without creating another order | Existing IDs returned and no duplicate order was created | PASS — emulator | `createGarmentCareOrder`; `garmentcare.emulator.test.mjs` |
| GC-CHECKOUT-02 | Garment Care — profile privacy | A different active profile cannot retrieve another profile's checkout | Cross-profile retry denied | PASS — emulator | `createGarmentCareOrder`; `garmentcare.emulator.test.mjs` |
| GC-CHECKOUT-03 | Garment Care — launch order creation | Valid synthetic cart creates a customer-owned order, item, identity, queued service job and scheduled pickup shipment; retry does not create another order | PASS — Firestore emulator | `createGarmentCareOrder`; `garmentcare.emulator.test.mjs` |
| QC-PAY-01 | Quick Care — sandbox payment | Valid customer payment records the due amount once; repeat is idempotent | Paid state and points ledger recorded; second call added no event | PASS — emulator; no gateway call | `completeSandboxQuickCarePayment`; `quickcare.emulator.test.mjs` |
| QC-PAY-02 | Quick Care — payment authorization | Another customer and live mode cannot write a sandbox payment | Wrong owner and live-mode attempts denied without order mutation | PASS — emulator | `quickcare.emulator.test.mjs` |

**Resolved defect GC-PAY-DEF-01:** The first sandbox invoice-payment integration test caught a `ReferenceError` after the transaction committed because `deliveryGroupId` was only scoped inside the transaction callback. The ID is now carried to the post-transaction synchronization call. The payment and duplicate-call tests pass after the fix.

## Required scenario coverage still unverified

Reported V1.0 **31/31** and V1.1 **18/18** business validations remain management-reported manual results. They were not replayed against this worktree. The V1.1 architecture records only group totals for the V1.0 scenarios (partner identity 4; assignment/payment 4; measurement/pickup 6; stitching/cancellation 6; delivery 5; Admin/security 6); it does not include the individual case names needed for exact one-to-one conversion.

| Category / ID range | Required scenarios | Result |
|---|---|---|
| Stitching ST-01… | Order creation/profile, selected design and fabric, drafts, sequential tailor routing, offer acceptance/rejection, quotation and extra charges, customer approval, verified advance, measurement assignment/appointment alerts, combined measurement and pickup, measurement-only and separate-pickup fallback, evidence and custody, customer instructions and acknowledgement, revised price/date approvals, stitching gates/lock, cancellation/refund/material return, QC, balance payment, delivery assignment, tailor handover PIN, customer delivery PIN, closure, invoice, QR/DNA, earnings, Admin/Helpdesk interventions, complete audit history, concurrent requests and duplicate protection | PARTIAL: cancellation transitions/refund state, fee review, and shared inbound pickup are covered by the listed narrow cases. The remaining order-creation, payment, measurement notification, production, QC, invoice, QR/DNA, earnings, and history lifecycle is NOT VERIFIED end-to-end. |
| Garment Care GC-01… | Selection, garment/quantity/pricing, instructions, order creation, assignment/acceptance, approved payment model, pickup schedule/photos/condition/risk acknowledgement, custody, service, extra-charge approval, QC, return, delivery, completion, cancellation/refund, damage/loss, operations intervention, invoice/earnings, notifications and history | PARTIAL: synthetic order/item/identity/job/pickup creation, checkout retry/idempotency, sandbox invoice payment, profile ownership and live-mode guards pass. Full order, pickup/evidence, service, QC, return, cancellation, notification and earnings lifecycle remains NOT VERIFIED. |
| Quick Care QC-01… | Category/address/appointment/pricing, partner eligibility and verification, assignment/acceptance, confirmation/notifications/rescheduling, arrival/safety/start, extra charges, Razorpay sandbox, completion/feedback, cancellation/refund, complaint escalation, Admin/Helpdesk, settlement/invoice/audit | PARTIAL: sandbox callable payment/idempotency and customer/live-mode guards pass in emulator. Razorpay gateway, full booking and service lifecycle, physical safety and partner verification require additional automated and manual operational UAT. |
| Fashion Store FS-01… | Brand approval, catalogue/images/search/variants/inventory, wishlist/cart/checkout, brand acceptance, direct customer payment/platform fee, payment verification, delivery/tracking, completion, cancellation/return/refund, invoice, settlement/reconciliation, operations and notifications | NOT VERIFIED; no inventory-concurrency or duplicate-payment test ran. |
| Design Your Dress DD-01… | Occasion/catalogue/customization/fabric estimate/AI recommendation/reference upload/wishlist/draft/conversion/profile association/design preservation/failure handling/privacy | PARTIAL: existing catalogue reconstruction unit tests pass; customer-to-stitching conversion and privacy lifecycle are NOT VERIFIED. |
| Rental Helpdesk RH-01… | Customer inquiry, category/owner/reference, attachment, acknowledgement, Helpdesk visibility/status/history/closure/deduplication | PARTIAL: one request creation, ownership, Helpdesk update, customer comment and closure pass in emulator. Deduplication, attachments, persistent notification, and every dashboard query are NOT VERIFIED. Full Rental transaction is **DEFERRED — FUTURE RELEASE**. |
| Event Helpdesk EH-01… | Event request, category/owner/reference, attachment, acknowledgement, Helpdesk visibility/status/history/closure/deduplication | PARTIAL: one `bulk_order` request creation, ownership, customer closure and no-order creation pass in emulator. Deduplication, attachments, persistent notification, and every dashboard query are NOT VERIFIED. Full event transaction is **DEFERRED — FUTURE RELEASE**. |
| Common CP-01… | Auth/account/profile, partner onboarding/legal acceptance/availability, role authorization, private data, masked communication, payment/refund reconciliation, earnings, CA-approved GST invoice, notifications/retry/deduplication, Admin/Helpdesk dashboards, QR/DNA, audit, legal document visibility, patent functionality, network failure/retry, restart, historical-order compatibility | PARTIAL: order-read and scoped partner access cases, cancellation/admin fee-review and Helpdesk service-request callables pass synthetically. Payment/refund provider reconciliation, earnings, invoice, persistent notifications, QR/DNA compatibility, audit coverage, operational retry/restart and historical compatibility remain NOT VERIFIED. |

Do not mark these unexecuted scenario groups as passed. The launch runner includes Payment and Invoice modes for the applicable sandbox emulator cases, plus dedicated Garment Care, Quick Care and Partner regression modes. Fashion and notification lifecycle modes remain NOT VERIFIED.

## State transitions and authorized actors (source/architecture map)

| Domain | Current observed states / transitions | Authorized actor summary |
|---|---|---|
| Tailor routing | `searching → offered → awaiting_customer_decision → finalized`; decline/expiry returns to sequential routing; exhausted/expired routing enters `needs_admin_follow_up`; cancellation sets `cancelled`. Offer records separately use `offered → accepted / declined / expired`. | System routes one active offer; eligible Tailor accepts/declines; customer approves/rejects quote; Admin/Helpdesk routing agents can intervene through configured callables. |
| Order production | `pending → atTailor → inStitching → qcPending → qcPassed → readyForPickup → outForDelivery → delivered`. `inStitching` requires verified measurement, fabric receipt/quantity and no blocking hold. | Assigned Tailor advances in sequence; Delivery-profile assignee accepts and completes with customer PIN; system writes verified payment and assignment events. |
| Measurement | Assignment sets `awaiting_appointment`; acceptance/scheduling records `accepted` / `appointment_scheduled`; submission records partner completion and a separate submission-completed marker. | Assigned Measurement Partner accepts, schedules and submits; Tailor/Admin may assign or reassign under authorized callable checks; customer is intended to receive persisted alerts, but end-to-end notification is not tested. |
| Inbound pickup | `awaiting_assignment → assigned → collectedFromCustomer → receivedAtTailor`; direct-to-tailor handoff can set `receivedAtTailor`; decline resets assignment; cancellation closes the task. | Assigned pickup profile collects and records evidence; Tailor confirms receipt; authorized Admin/Helpdesk assignment intervention is present. |
| Final delivery task | `awaiting_full_payment` or `awaiting_assignment → assigned → in_transit → delivered`; decline returns to `awaiting_assignment`. It is distinct from inbound pickup. | Assigned Delivery profile accepts and delivers; Tailor confirms custody handover; customer PIN is required for close. |
| Payment/refund | Observed order payment states include `unpaid → pending_payment → advancePaid → fullyPaid`; cancellation refund is tracked separately as `pending_helpdesk_review` or `not_required`; fee review leaves refunds pending human/payment follow-up. | Customer initiates payment; trusted backend verifies sandbox/provider result; Admin/Helpdesk can review fee and refund; this run performs no payment/refund side effect. |

This is a source-level map, not proof every transition is correct in production. Independent task documents, partner earnings, duplicate completion protection and payment webhook/idempotency transitions still need integration tests.

## Release readiness checks

| Area | Finding | Readiness |
|---|---|---|
| Security / Firebase Storage Rules | Synthetic access cases pass, but the draft Storage functions may access the parent order, `config/admin`, `config/support`, assignment state, user and account documents. Cloud Storage Rules allow no more than two distinct Firestore documents in one evaluation. The current draft therefore is not safe to deploy for partner/customer media access. Add a bounded authorization projection or server-issued short-lived media URLs, then rerun emulator tests. [Firebase Storage Rules conditions](https://firebase.google.com/docs/storage/security/rules-conditions) | BLOCKER |
| Firestore Rules | Synthetic scoped reads/events and representative customer/Tailor/Delivery/Admin queries pass. Helpdesk list queries, every app query, rule IAM/service-agent setup and existing production documents are not covered. | NOT READY |
| Payment integrity and reconciliation | Local Garment Care invoice and Quick Care sandbox callables passed idempotency, ownership and live-mode guard tests. No Razorpay gateway/webhook, signature, tailoring duplicate-payment, refund-provider confirmation, partner payout, or settlement test ran. A prior user-provided `suisakhitest` deploy output reported missing versions for `RAZORPAY_KEY_SECRET` and `RAZORPAY_WEBHOOK_SECRET`; this was not rechecked here. | BLOCKER for online-payment launch |
| Cancellation review | Fee calculation tests pass. The callable writes reason/actor/fee review and pending refund status; callable authorization, transaction concurrency, audit persistence and refund reconciliation have no integration test. No actual refund is issued. | PARTIAL |
| Auditability | Existing order event subcollection is retained; the new fee-review action records actor, reason, fee values and server timestamps. Event idempotency/correlation, before/after completeness across all state transitions, and sensitive-access logging are not validated. | PARTIAL |
| Performance | No load, latency, Storage rule lookup-cost, query/index, or concurrency benchmark ran. | NOT VERIFIED |
| Backward compatibility | No historical production fixture was used. Legacy pickup-state compatibility has a unit test, but old order documents, QR payloads, Order DNA, and all role dashboards were not replayed. | NOT VERIFIED |
| Invoice / tax | No invoice generation/reconciliation test ran. Existing CA-approved invoice and tax configuration were not changed by this run. | NOT VERIFIED |
| Mobile operational UAT | Static analysis and existing Flutter tests pass. No complete partner/customer device journey, network retry, app restart, physical doorstep safety, visitor verification, or partner meeting UAT was performed. | REQUIRED BEFORE RELEASE |

## Rollback and recovery

No Firebase rule or Function deployment and no database migration occurred. The source work remains in the dirty worktree; the pre-task preservation manifest is `/private/tmp/suisakhi-v1_2_1-preservation/manifest.json`. For a future approved rollout, first save the exact deployed Firestore/Storage rule text and Function versions, then deploy to staging in isolated slices. Recovery is to restore the saved rule text and prior Function versions; because no schema migration is introduced by this report, no database rollback is required. Preserve fee-review events and reconcile any pending refunds manually; never delete or rewrite an order history to simulate rollback. No production recovery drill has been run.

## Technical debt and remaining work

1. Replace multi-document Storage authorization with a bounded, revocable authorization design; include customer, assigned profiles and operations access without exposing raw partner data.
2. Add callable/emulator integration tests for fee review, Admin/Helpdesk authorization, cancellation concurrency, material return, and pending-refund reconciliation.
3. Convert the exact reported V1.0/V1.1 case inventory into named automated test IDs; source document currently gives group counts and a partial additional-test list only.
4. Add category lifecycle suites for all four transactional services and the two Helpdesk-assisted request flows; build the `launch` mode from those suites, not status-only placeholders.
5. Verify payment secrets and provider configuration in a non-production environment; add verified refund and duplicate-event tests. Do not use live credentials for this work.
6. Add historical-order fixtures for QR/DNA, invoices, old statuses, and all partner dashboards; add performance and operational UAT evidence.

**Launch recommendation:** Continue local implementation and regression work. Do not deploy the current Storage Rules draft or recommend commercial release until the blockers and required UAT above are closed.
