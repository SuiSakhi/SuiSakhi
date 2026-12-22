#!/usr/bin/env bash
set -euo pipefail

# Firebase may restore the cloudfunctions.net target during deployment.
# Use the authenticated Cloud Run URL for this UAT scheduler.
project=suisakhi-uat
region=us-central1
job=firebase-schedule-autoRouteGarmentCareOrders-us-central1
account=workspace-ops-uat@suisakhi-uat.iam.gserviceaccount.com
url=$(gcloud run services describe autoroutegarmentcareorders \
  --project "$project" --region "$region" --format='value(status.url)')
case "$url" in
  https://*.run.app) ;;
  *) echo "Unexpected UAT Cloud Run URL" >&2; exit 1 ;;
esac
gcloud scheduler jobs update http "$job" --project "$project" --location "$region" \
  --uri "$url" --oidc-service-account-email "$account" --oidc-token-audience "$url" \
  --format='value(name)'
