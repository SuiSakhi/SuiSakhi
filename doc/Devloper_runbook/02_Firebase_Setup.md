# Firebase Setup

## Commands
```bash
firebase login
firebase projects:list
firebase use --add
firebase use
firebase deploy
```

## Current Project
- Project: suisakhitest
- Alias: default
- This is the Development project for the current checkout. Do not use the default alias to deploy UAT or Production resources.

## UAT and Production
Use [SuiSakhi UAT and Production Setup and Release Runbook](11_UAT_Production_Setup_and_Release.md) to create the separate projects, configure mobile app files, secrets, security, and deployment gates. Always pass the intended project ID explicitly with `--project` for UAT and Production.

## Setup Procedure
1. Login using Google account.
2. Select project `suisakhitest`.
3. Create alias `default`.
4. Verify using `firebase use`.

## Expected Output
```
Active Project: default (suisakhitest)
```
