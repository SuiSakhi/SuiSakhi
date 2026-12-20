# Catalogue and Admin release status

For the subsequent UAT preview restoration, see [the restoration audit](uat-catalogue-restoration-audit.md). Production remains outside that restoration.

Source checkpoint `248fb16`. This release remains incomplete.

## Applied

- UAT admin UID was assigned to the existing Auth identity for the approved phone.
- Firestore rules and indexes were deployed to UAT and production.
- Default Firebase Storage buckets were created in `asia-south1` in both projects.
- Vertex AI was enabled and the default App Engine runtime accounts received `roles/aiplatform.user` in both projects.
- Production Firebase Authentication was initialized and phone sign-in enabled. No production user was created or granted admin.
- UAT catalogue processing and reconstruction triggers are active. Catalogue and Helpdesk callable code was deployed, but its invoker policies could not be set.
- The 15 approved published designs and two active classified legacy templates were privately staged in each project. The 55 assets per project were checksum-verified and have no Firebase download tokens. The staging collection is `catalogue_migration_staging`, and the bucket prefix is `migration_staging/catalogue/`. No customer accounts were copied. Five unclassified legacy templates were excluded pending classification.

## Outstanding

- Staged records are not published catalogue entries. Map the source profiles for Coat, Designer Top and the 13 free designs to verified destination designer profiles before publishing. Preserve the paid royalty associations.
- UAT callable IAM changes were rejected by Google Cloud organization policy. The organization administrator must provide a compliant invocation configuration.
- Production catalogue function build remains offline. Automatic approval review rejected granting `roles/cloudbuild.builds.builder` to `563529524313-compute@developer.gserviceaccount.com` at project scope because it grants persistent broader access. Explicit approval for that exact production IAM change is needed. A bucket-scoped Object Viewer grant was made during diagnosis.
- Smart Assist requires an environment-specific `ANTHROPIC_API_KEY` in Secret Manager. It is absent from both target projects. The dev function references a secret version that no longer exists in Secret Manager.
- The full Storage rules contain documented cross-service lookup-limit blockers for order and customer-fabric paths. Automatic review rejected a catalogue-only rules release because it would replace the entire Storage ruleset and deny other paths. No Storage rules were deployed. Repair and test the complete rules before release.
- Automatic review rejected creating an unverified production admin identity. After the approved admin signs in through production authentication, assign the verified UID to `config/admin.adminUids`.
- Remaining dev functions and external integrations have not been fully deployed. Live end-to-end testing is pending.

## Local changes and checks

The Flutter admin role lookup now recognizes the configured UID directly. The catalogue source upload rule explicitly rejects overwrites. Emulator tests cover catalogue access and immutable uploads. Flutter analysis passed for the changed Dart file. Earlier catalogue tests passed, including 187 Flutter tests and 106 backend tests. These checks do not establish live release readiness.

The changes and regression tests are local and uncommitted. No application build was distributed.
