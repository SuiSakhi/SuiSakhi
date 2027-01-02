const {onCall, HttpsError} = require("firebase-functions/v2/https");

const OPERATIONS = new Set([
  "getMeasurementPartnerAssignments",
  "listHelpdeskOrders",
  "setTailorAvailability",
  "setQuickCarePartnerAvailability",
  "updateGarmentCareDeliveryPartnerAvailability",
]);

async function dispatchPartnerAvailability(request, getHandlers, projectId) {
  if (projectId !== "suisakhi-prod") {
    throw new HttpsError("failed-precondition", "This service is available only in production.");
  }
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const data = request.data;
  if (!data || !OPERATIONS.has(data.operation) || !data.payload ||
      typeof data.payload !== "object" || Array.isArray(data.payload)) {
    throw new HttpsError("invalid-argument", "Invalid production workspace operation.");
  }
  const handler = getHandlers()[data.operation];
  if (!handler || typeof handler.run !== "function") {
    throw new HttpsError("unavailable", "Production workspace operation is unavailable.");
  }
  try {
    return await handler.run(data.payload, {
      auth: request.auth,
      app: request.app,
      rawRequest: request.rawRequest,
    });
  } catch (error) {
    if (error && typeof error.code === "string" &&
        typeof error.httpErrorCode === "object") {
      throw new HttpsError(error.code, error.message, error.details);
    }
    throw error;
  }
}

function createPartnerAvailability(getHandlers) {
  return onCall({
    region: "us-central1",
    timeoutSeconds: 60,
    memory: "256MiB",
    enforceAppCheck: true,
    invoker: "private",
    preserveExternalChanges: true,
  }, (request) => dispatchPartnerAvailability(
    request,
    getHandlers,
    process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT ||
      process.env.GOOGLE_CLOUD_PROJECT ||
      JSON.parse(process.env.FIREBASE_CONFIG || "{}").projectId,
  ));
}

module.exports = {createPartnerAvailability, dispatchPartnerAvailability, OPERATIONS};
