# UAT workspace regression

The UAT Flutter client routes the listed customer, Partner and Admin operations through `workspaceOperationsV2`. The server enforces Firebase App Check and a signed-in Firebase user, then calls the existing operation with its original authorization checks. The route is restricted to the `suisakhi-uat` project. Other projects retain their existing call paths.

Cloud Run invocation IAM is disabled for this UAT endpoint because the organization restricts public IAM members. Firebase App Check and authentication remain enforced in the callable. After deployment, verify the service retains this setting and an unauthenticated request returns 401. The Firebase CLI may report an artifact cleanup policy warning after a successful function update. No cleanup policy was changed during this work.

The existing tailoring order, availability, media access and deadline handlers were deployed to UAT. The order creation handler retains its configured retry policy. Its Firestore triggers are in asia-south1 and the existing functions run in us-central1.

## Verification

Flutter analysis and 213 Flutter tests passed. The Functions suite passed 111 tests, including the allowlist consistency test. The Firestore and Storage emulator suite passed 43 tests, and three additional workspace integration tests passed. The emulator suites use demo projects and fixtures. Run them serially because they share Firestore fixtures.

The UAT endpoint was active and returned 401 without authentication. The designated admin's Auth user was present in `config/admin.adminUids`. A signed-in, physical-device end-to-end test remains necessary. Install the newly built UAT debug APK and verify Admin Helpdesk and Partner management, each approved Partner's availability switch, Measurement assignments and a customer order through its Partner and Admin stages. Debug builds require the device's registered UAT App Check debug token. Use test orders and sandbox payments only.

The deployment did not modify production. Live payment providers, external AI services and signed-in mobile flows were not verified by these tests.

## December 19 permission repair

The test6 requests reached the workspace function but Firestore returned
PERMISSION_DENIED. The function was using the default Compute service account,
which had only a Cloud Build role in the project policy. The UAT function now
uses workspace-ops-uat@suisakhi-uat.iam.gserviceaccount.com with the
roles/datastore.user project grant. Production was not changed.

Revision workspaceoperationsv2-00006-nax was active and the endpoint returned
401 without authentication. Six focused local tests passed. The project IAM
binding was confirmed. A direct runtime identity probe was unavailable because
the operator lacks service-account token impersonation permission. A signed
mobile availability update and working-hours save still require device
verification. No Firebase users were created or deleted.

## Measurement acceptance and release checks

Home and video measurement acceptance must route through the UAT gateway. The
regression suite checks every order lifecycle callable against the gateway list
and exercises both acceptance paths with the Firestore emulator.

Before a release, run the read-only deployment inventory check for the target
project. UAT uses `node tools/regression/check_callable_deployment.mjs suisakhi-uat gateway`.
For a project using direct calls, run `node tools/regression/check_callable_deployment.mjs PROJECT_ID direct`.
The inventory check verifies endpoint presence. A signed-in device test must
also accept and schedule a measurement request before production release.
