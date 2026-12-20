# SuiSakhi workspace instructions

## UAT Git synchronization

After completing UAT changes, run relevant tests, review the diff for secrets and
unrelated changes, then commit and push the task changes to `origin/suisakhi-uat`
by default. This is the user's standing preference. Respect any later instruction
to keep changes local. Fetch and check divergence first. Never force-push or
rewrite shared history. Preserve unrelated local changes and report any blockers.
Keep signing keys, credentials, build artifacts and private customer data out of Git.

## Production promotion

Keep shared feature changes and regression tests in the UAT source history.
Record environment-specific settings and release checks in
`docs/uat-production-promotion.md`. Production deployment and production branch
updates require an explicit release instruction. Verify the actual production
project and signing configuration before building or deploying it.
