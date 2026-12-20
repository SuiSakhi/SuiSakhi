# UAT security hardening

## Environments

- Live UAT is `suisakhi-uat`.
- The isolated staging project is `suisakhi-uat-staging`. Project IDs cannot be renamed. Switching environments requires the matching app configuration and build.
- Production is outside this change. Do not deploy to or modify `suisakhi-prod` as part of UAT work.

Staging has separate Firebase apps, Firestore, Storage, synthetic profiles, and selected tailoring functions. It has no copied customer data or live messaging/payment credentials. SMS is restricted to a non-service region. This also blocked the attempted phone test sign-in. The staging project is therefore not yet a fully usable phone-login fallback. Catalogue, external integrations, and the complete UAT function inventory have not been replicated.

## Access changes

Phone registry and mobile-account mappings require the matching authenticated phone claim. Account ownership fields cannot be changed by the client. Legacy order changes require an administrator. Subscription reads require a verified matching email or an administrator, and writes require an administrator.

## Verification and recovery

Run the Firestore security and tailoring integration suites against a demo emulator project. Check the live UAT account mappings before deployment. Publish rules with an explicit `--project suisakhi-uat` target. Keep the prior rules revision available for rollback. A rollback restores the prior rules and reopens the access gaps.

Staging test sign-in requires a separate approved solution before using it for device fallback. Keep App Check enforcement changes separate until physical-device verification is available.
