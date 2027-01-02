# UAT to production promotion

## Production MSG91 OTP mapping

The Production source configuration references the existing MSG91 OTP template
that is already mapped to the approved DLT template. The MSG91 template ID is
`6b25f62baee3b97e550652a2`; the DLT template ID is `1777179759692504957`,
with sender/header `MUMNES`. Keep the approved text and sender unchanged unless
the corresponding DLT record is changed and approved.

The source defines Production callables with Firebase App Check and short-lived
encrypted OTP challenge records. They require Production Secret Manager values named
`MSG91_AUTH_KEY` and `OTP_PLAN_B_HMAC_KEY`; generate a distinct HMAC secret for
Production and never store either secret in Git or client configuration. The
initial server quota is 100 OTP sends per project per UTC day, in addition to
per-phone and per-IP limits. Review delivery, abuse, budget and account-linking
behavior before increasing that quota or releasing the route. Production
deployment remains gated on an explicit release instruction, the Production
secrets, service-account token-signing access, and real-device App Check/SMS
verification.

Use the reviewed UAT commit as the source of the release. Record its commit SHA
and the test results in the release record. UAT changes are committed and pushed
to `origin/suisakhi-uat` after each completed task by default.

## Before producing a production build

1. Confirm the actual production Firebase project, app IDs, package name, signing
   identity and service accounts. The current `suisakhi-prod` worktree points at
   `suisakhitest` in its Firebase configuration. Treat it as unverified until the
   production values are confirmed.
2. Compare the production branch with the reviewed UAT commit. Promote shared
   application code, backend handlers, security rules and regression tests while
   preserving verified production configuration. Review differences in OTP,
   payment, App Check, signing and service-account settings.
3. Run Flutter and backend tests, the Firestore and Storage emulator suites, and
   the callable deployment inventory for the intended project. Use
   `node tools/regression/check_callable_deployment.mjs PROJECT_ID direct` when
   the target uses direct callable endpoints. UAT uses the `gateway` mode described
   in `docs/uat-workspace-regression-2026-12-19.md`.
4. Complete signed-in device tests for the affected roles. For measurement,
   accept both home and video requests, schedule the appointment and verify the
   corresponding customer and Admin views. Verify access is denied to unrelated
   accounts and retries do not duplicate events.
5. Record the deployed backend revision and build number. Obtain the release
   instruction before deploying production or publishing a store build.

The inventory check verifies endpoint presence. Device tests are still needed
for authentication, App Check, permissions and the complete workflow.

## Measurement pickup and handwritten notes

Verify pickup both with and without a photo. Confirm the assigned Tailor can
open an optional handwritten measurement note and an unrelated account cannot.
Check that a repeated pickup action records one handoff.

The UAT `workspace-ops-uat` service account has a conditional
`roles/storage.objectViewer` project binding named `uat_order_photo_read`.
It permits object reads under the UAT bucket's `order_pickup_photos/` and
`measurement_note_photos/` prefixes for server-side validation. Verify equivalent
least-privilege access against the confirmed production bucket and identity
before promotion. Publish the matching Storage rules with the application.


## Admin order tracking

Verify an order waiting for routing and an order in stitching appear in their
respective current stages. Check that earlier pickup milestones remain in the
order history without increasing current-stage counts. Confirm the admin list
and open history refresh after a partner updates the order. The current list
loads up to 500 recent orders.


## Customer tailoring delivery PIN

Verify the customer’s notification shows the order number, garment description
and PIN after a delivery Partner is assigned and payment is complete. Check the
same details in the order’s PIN dialog. Verify another customer cannot retrieve
the PIN, and that it becomes unavailable after delivery or reassignment.
The in-app alert uses the existing customer-authorized callable. SMS and
WhatsApp delivery are outside this change and require provider configuration.

## Tailoring invoice preview

Verify the customer order preview shows the SuiSakhi heading, supplier details
and the CA-provided in-state tailoring rate of 5% (2.5% CGST and 2.5% SGST).
The preview displays order totals and explicitly identifies itself as unissued.
Before issuing statutory invoices, confirm the seller, taxable price basis,
place of supply, invoice numbering, and issuance workflow with the CA. Verify
tax treatment for other services and interstate orders independently.

## UAT order photo previews

The UAT-only `uat-order-photos` codebase serves handwritten measurement
and pickup material previews. It validates Firebase Auth, App Check, the exact
linked order photo, and the assigned account or configured staff identity.
The Android viewer requires build 11 or later.

The user approved making the UAT photo service reachable at the transport
layer. Cloud Run invoker IAM checking is disabled only for
`getTailoringOrderPhotoPreview`. Firebase Auth, App Check and order assignment
checks remain enforced in the function. An unauthenticated HTTP request returned
401 after the change. Verify both photo buttons on an assigned Tailor account
and denial for an unrelated account on a device. No production deployment is
configured.

## Tailoring review and release checkpoint

The customer, Tailor and Admin tailoring flows were reported passed in UAT.
The customer order tabs now show complete labels in a responsive layout.

The demo Firestore regression covers a shared Measurement/Delivery account,
pickup prerequisites and duplicate prevention, outbound delivery acceptance,
customer-only PIN access, incorrect PIN rejection and delivery completion.
Helpdesk coverage includes access controls and customer request lifecycle.
The Flutter, Functions and photo unit suites passed. One photo-upload
integration test was skipped. The Storage emulator stalled during startup,
so the complete Storage rules suite remains unverified in this run.

Delivery Partner and Helpdesk signed-in device flows still require operational
verification. A source checkpoint does not establish a production deployment.

## Bulk requests and Garment Care cart

The December 22 UAT report covered bulk consultation submission and opening
Garment Care. Local emulator checks passed for a bulk ticket through the UAT
gateway and for owner-only first-time cart reads and draft saves. The client now
checks the default active Customer profile if the last selected profile is a
Partner profile. Bulk errors provide a safer message for uncertain submission.

Live UAT verification remains pending. Refresh Google Cloud/Firebase CLI
sign-in, inspect the UAT gateway logs and confirm the deployed Firestore rules
match this source before retesting on a device. Keep production unchanged.

UAT build 13 was built locally with the registered UAT Android signing
certificate. The deployed UAT Firestore rules match this source. No gateway
requests were found at the reported screenshot time. Retest bulk submission and
Garment Care on a device and capture the support code if either fails. The
live cause remains unconfirmed until that retest.

## Bulk quotations and optional Garment Care prices

Verify a customer can submit a bulk request, see its reference in My Orders,
and reopen the same request after an uncertain submission. In Admin Support
Tickets, prepare and share a quotation with dress, event, billing address,
quantity, unit price, platform fee, GST type and rate, place of supply and SAC.
Check the customer sees and accepts the latest revision. Admin then sets the
estimated delivery date, marks delivery and issues the final invoice. Verify
unrelated accounts cannot accept or edit the request. Confirm supplier details,
invoice numbering, SAC, tax treatment and the taxable platform fee with the CA
before production issuance.

Publish a Garment Care rate card with Antiseptic / Antibacterial Wash blank.
Verify other configured services remain available and the hygiene option is
hidden. Configure its price and verify the optional wash is included in the
estimate and partner quote. Check partial prices are rejected.

## Special Orders and Garment Care routing

In UAT, open My Orders and select Special Orders. Verify bulk and rental
requests show their reference, status, quotation and any links shared by
Admin in Support Tickets. Check payment and invoice links with a test customer.
The links are supplied manually by Admin and must use HTTPS.

For Garment Care, verify an approved online partner with the required
capabilities receives the pickup in descending Admin priority order. The
selected pickup window must fit the partner's working hours. A partner's
online toggle can remain on outside opening hours for future pickups. Verify
an offline partner is skipped and a new checkout with no eligible partner
shows the support message. The scheduled UAT routing sweep runs every five
minutes. Existing queued requests are retried when an eligible partner is
available. Verify the partner receives and can accept the assignment before
promoting any changes to production.

After deploying the UAT care scheduler, run
`tools/deploy/configure_uat_care_scheduler.sh` and verify its Cloud Run logs.
The UAT scheduler uses the authenticated Cloud Run URL and matching OIDC
audience. The Firebase deployment can reset the target. Keep the service
private and retain the UAT service account's invoker permission.

## Special Order Management

Open Admin → Orders & Routing → Special Order Management. Search by reference,
customer or event and filter by type or stage. Share a quotation, have the
customer accept it, set the estimated delivery date, mark delivery and issue
the final invoice. Use Request payment to send an HTTPS payment link or a
message asking the customer to contact support. Payment collection remains
external and the request does not mark an invoice paid.

Verify the customer can see the quotation, invoice and payment request in My
Orders → Special Orders. Check rental and bulk requests with separate customer
and Admin accounts. Garment Care custody sections appear only while matching
tasks exist; verify actionable cards and load errors remain visible.

## Payment alerts and quotation photos

Verify a pending Garment Care invoice appears on the customer homepage and in
notifications, ahead of completed orders. It should disappear after payment.
For a bulk request, share a quotation with only a note or a captured/uploaded
photo, then open it as the customer. Check an unrelated account cannot read the
photo. Configured Helpdesk staff can share quotations. Complete the billing
fields when issuing the final invoice. Photos are private, limited to 4 MB,
and support JPEG, PNG and WebP.

The UAT gateway service account has `roles/storage.objectCreator` on the
UAT bucket for photo uploads and existing object-viewer access for reads.
The callable validates staff access and stores photos under the request ID.
Before promotion, verify the production gateway identity and bucket permissions,
review the production branch's separate tailoring checkpoint, and reconcile
the shared changes without overwriting environment settings. Production release
and branch updates require an explicit release instruction.


## Production branch source promotion — 2026-12-29

Source UAT commit: c6ed5c0fc1e68bfddc0f410702754d7febf9ed9e. The existing
production branch was 15 UAT commits behind this source. The promotion merges
shared application, Functions and security-rule changes while preserving the
production package ID and keeping UAT-only endpoints and service accounts out
of the production Functions entrypoint.

Firebase CLI verification on 2026-12-29 confirmed project `suisakhi-prod`,
project number `563529524313`, and the registered Android app
`1:563529524313:android:d91c751b46d3ba3c373d48` for package
`com.suisakhi.app`. Android Firebase config now uses that project and app.
The production Firebase project currently lists only the Android app; iOS and
web production Firebase apps/configuration remain unverified.

This is a source-branch update only. No Firebase Functions, Firestore or Storage
resources were deployed, and no Play bundle was built or uploaded. The latest
UAT Admin and Tailor-to-Measurement-Partner voice flows still need device
verification, as do brand product creation and the production backend endpoint
inventory. The `ANTHROPIC_API_KEY` was configured for UAT; verify/configure the
production secret before deploying functions that use it.

Production Play release builds now require `SUI_SAKHI_PROD_PLAY_UPLOAD=true`
and the production upload-key environment values. No production upload key was
provided or found in this worktree, so an Android App Bundle cannot yet be
built for Play upload. Verify Play Integrity/App Check against the Play signing
certificate after the first internal upload.

## Shared app source sync — 2027-01-02

The shared application changes from UAT were reconciled into the Production
branch. Both branches now carry the same policy-link widget and integration,
common Partner application lifecycle for Measurement Partners, login routing
for both Firebase project IDs, and account-deletion Helpdesk request flow.

- The eight v0.6 MummasNest policy URLs are linked from profile setup,
  Privacy & Legal, Helpdesk, partner agreement review, tailoring payment
  review, and Garment Care checkout.
- Measurement Partner applications use the common identity-document and
  legal-consent lifecycle. Category-specific measurement details remain owned
  by the Measurement Partner screen and service.
- The production client routes the relevant availability and Helpdesk
  operations through `partnerAvailabilityV2`; UAT routes the same operations
  through its UAT workspace gateway. These are separate environment entry
  points with authenticated, App Check-protected handlers.
- Account deletion creates an unlinked Helpdesk request. This workflow does
  not itself erase Firebase Auth, Firestore, Storage, or processor data;
  fulfillment remains an approved executor or auditable manual process.

Focused UAT verification passed: Dart analysis reported no issues; three
Flutter widget suites passed 5 tests; Functions passed 122/122 unit tests; the
account-deletion Firestore rules test passed; the workspace Functions emulator
suite passed 9 tests with 1 Storage-dependent test skipped. Focused Production
verification already run on its current source passed 127 Functions unit tests
and 3 photo-function tests under local Node 26.5; this does not verify the
configured Node 22 deployment runtime. No Firebase resource or production data
was changed during this source sync.

The Production-only dependency/WhatsApp-secret migration, catalogue image
model change, and their lockfiles are not part of this shared-source sync.
They still need a Node 22 compatibility check and production secret review
before promotion or deployment.
