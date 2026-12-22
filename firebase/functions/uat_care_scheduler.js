const {onSchedule} = require("firebase-functions/v2/scheduler");

// UAT only. Keep invoice reconciliation outside this routing sweep.
exports.autoRouteGarmentCareOrders = onSchedule({
  schedule: "every 5 minutes",
  timeZone: "Asia/Kolkata",
  region: "us-central1",
  serviceAccount: "workspace-ops-uat@suisakhi-uat.iam.gserviceaccount.com",
  timeoutSeconds: 540,
  maxInstances: 1,
  preserveExternalChanges: true,
}, async () => {
  const result = await require("./garment_care").runAutomaticGarmentCareRouting({
    skipInvoiceReconciliation: true,
  });
  console.log("Garment Care automatic routing", result);
});
