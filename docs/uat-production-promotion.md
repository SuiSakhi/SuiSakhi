# UAT to production promotion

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

## Tailoring source promotion checkpoint

Source UAT commit: 481fccbf31b4b9b879387470829a9cf33ecb321e.

The customer, Tailor and Admin tailoring flows were reported passed in UAT.
The customer order tab labels were adjusted and tested on narrow and wide
layouts. Both branches passed Flutter tests, Functions unit tests, photo
unit tests and the demo Firestore tailoring/workspace regression suites.
The latter cover shared Measurement/Delivery accounts, pickup prerequisites,
duplicate handoffs, outbound acceptance, PIN access and completion, and
Helpdesk authorization and request lifecycle.

The merge retains shared application and backend dependencies from UAT,
including changes outside the manually tested tailoring flow. These other
modules have not received a production sign-off. UAT-only callable exports,
the UAT OTP project, migration scripts and UAT app configuration are excluded
from the production deployment configuration.

The Storage emulator stalled during startup and one photo-upload integration
test was skipped. Signed-in Delivery Partner and Helpdesk device testing,
Storage rules verification and production endpoint inventory remain open.
The production photo callable uses the configured default bucket and runtime
identity. Confirm scoped read permissions, App Check and callable invocation
for the actual production project before deployment.

The existing production configuration still references suisakhitest.
The actual production project and signing identity remain unverified.
This checkpoint is source only. No production services or store builds were
deployed. The tailoring tag records the reviewed source snapshot and does
not authorize a live release.
