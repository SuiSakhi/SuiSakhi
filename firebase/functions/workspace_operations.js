const {onCall, HttpsError} = require("firebase-functions/v2/https");

// Only these existing authenticated operations may be dispatched in UAT.
const OPERATIONS = new Set([
  "acceptGarmentCarePickup",
  "acceptQuickCareJob",
  "acknowledgeTailoringOrderInstruction",
  "adjustOrderCancellationFee",
  "advanceGarmentCareServiceJob",
  "advanceProductionDeliveryOrder",
  "advanceProductionTailorOrderStatus",
  "assignAdminMeasurementPartner",
  "assignAdminOutboundHandoverPartner",
  "assignGarmentCarePickup",
  "assignGarmentCareReturnPartner",
  "assignGarmentCareServiceJob",
  "assignInboundPickupPartner",
  "assignQuickCarePartner",
  "assignTailorInboundPickupPartner",
  "assignTailorOutboundHandoverPartner",
  "attachQuickCareEvidence",
  "cancelCoreTailoringOrder",
  "cancelHelpdeskQuickCareOrder",
  "cancelQuickCareOrder",
  "completeSandboxGarmentCarePayment",
  "completeSandboxGarmentCarePaymentBatch",
  "completeSandboxOrderAdvance",
  "completeSandboxOrderBalance",
  "completeSandboxQuickCarePayment",
  "confirmCustomerFabricShortfall",
  "confirmGarmentCareCustomerDelivery",
  "confirmTailorProductionTask",
  "createCustomerSupportTicket",
  "createBulkOrderRequest",
  "createGarmentCareOrder",
  "declineAcceptedTailorOrder",
  "deletePartnerGarmentCareCompletionTemplate",
  "ensureCustomerOrderTrackingId",
  "ensureGarmentCareSubOrderNumbers",
  "getAdminGarmentCarePricing",
  "getAdminInboundPickupCandidates",
  "getAdminMeasurementPartnerCandidates",
  "getAdminOrderRoutingCandidates",
  "getAdminOrderRoutingQueue",
  "getAdminOutboundHandoverCandidates",
  "getCustomerGarmentCarePricing",
  "getCustomerOrderDeliveryPin",
  "getCustomerOrderPartnerContacts",
  "getGarmentCareCompletionTemplates",
  "getGarmentCareDeliveryCandidates",
  "getGarmentCareDeliveryPaymentDetails",
  "getGarmentCareInspectionContext",
  "getGarmentCareInspectionTemplates",
  "getGarmentCareOrderCustomerDetails",
  "getGarmentCarePartnerCandidates",
  "getGarmentCarePartnerServiceJobDetails",
  "getGarmentCarePickupPartnerDetails",
  "getGarmentCarePickupWorkDetails",
  "getGarmentCareServicePartnerDetails",
  "getGarmentRecordShareLink",
  "getHelpdeskOrderDetails",
  "getMeasurementPartnerAssignments",
  "getMeasurementPartnerTailorInstructions",
  "getMeasurementPartnerTailorInstructionAudioUrl",
  "getMeasurementPartnerCandidates",
  "getMyHelpdeskAccess",
  "getQuickCareAssignmentCandidates",
  "getQuickCarePartnerJobs",
  "getTailorInboundPickupCandidates",
  "getTailorOutboundHandoverCandidates",
  "getTailoringInstructionAudioUrl",
  "getTailoringOrderInstructionMediaUrl",
  "listHelpdeskOrders",
  "lookupGarmentCareOrderTag",
  "lookupTailoringOrderTag",
  "manageBulkQuotation",
  "publishGarmentCareCompletionTemplates",
  "publishGarmentCareInspectionTemplates",
  "publishGarmentCarePricingVersion",
  "recordGarmentCareHandover",
  "recordGarmentCarePaymentAtDelivery",
  "rejectMeasurementPartnerOrder",
  "reportGarmentCareWarrantyIssue",
  "reportOrderWarrantyIssue",
  "requestGarmentCareJobReassignment",
  "requestQuickCareCancellation",
  "resolveOrderWarrantyIssue",
  "resolveTailorWarrantyIssue",
  "respondQuickCareExtraCharge",
  "respondToBulkQuotation",
  "respondToGarmentCareConsent",
  "respondToGarmentCareDeliveryAssignment",
  "respondToGarmentCareItemRevision",
  "respondToTailorOrderOffer",
  "savePartnerGarmentCareCompletionTemplate",
  "saveTailorFabricRequirementReview",
  "saveTailorGarmentRecord",
  "saveTailorMeasurementPlan",
  "saveTailoringOrderInstruction",
  "saveTailorMeasurementPartnerInstruction",
  "scheduleVideoMeasurementAppointment",
  "sendAdminTailorOrderOffer",
  "sendGarmentCarePartnerOrderNote",
  "setMeasurementPartnerAppointment",
  "setQuickCarePartnerAvailability",
  "setTailorAvailability",
  "startQuickCareJob",
  "submitGarmentCareFeedback",
  "submitGarmentCareInspectionQuote",
  "submitMeasurementPartnerMeasurements",
  "submitOrderFeedback",
  "submitQuickCareRating",
  "updateCustomerServiceRequest",
  "updateSpecialOrderLinks",
  "uploadSpecialQuotationPhoto",
  "getSpecialQuotationPhoto",
  "updateGarmentCareDeliveryPartnerAvailability",
  "updateGarmentCarePartnerPreferences",
  "updateGarmentCarePartnerPriority",
  "updateQuickCareJob",
  "updateTailorRoutingPriority",
  "waiveOrderCancellationFee",
]);

async function dispatchWorkspaceOperation(request, getHandlers, projectId) {
  if (projectId !== "suisakhi-uat") {
    throw new HttpsError("failed-precondition", "This service is available only in UAT.");
  }
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const data = request.data;
  if (!data || !OPERATIONS.has(data.operation) ||
      !data.payload || typeof data.payload !== "object" || Array.isArray(data.payload)) {
    throw new HttpsError("invalid-argument", "Invalid workspace operation.");
  }
  const handler = getHandlers()[data.operation];
  if (!handler || typeof handler.run !== "function") {
    throw new HttpsError("unavailable", "Workspace operation is unavailable.");
  }
  try {
    return await handler.run(data.payload, {
      auth: request.auth, app: request.app, rawRequest: request.rawRequest,
    });
  } catch (error) {
    if (error && typeof error.code === "string" && typeof error.httpErrorCode === "object") {
      throw new HttpsError(error.code, error.message, error.details);
    }
    throw error;
  }
}

function getProjectId() {
  const explicit = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || process.env.GOOGLE_CLOUD_PROJECT;
  if (explicit) return explicit;
  try {
    return JSON.parse(process.env.FIREBASE_CONFIG || "{}").projectId;
  } catch (_) {
    return undefined;
  }
}

function createWorkspaceOperations(getHandlers) {
  return onCall({
    region: "us-central1", timeoutSeconds: 180, memory: "256MiB",
    enforceAppCheck: true, invoker: "private", preserveExternalChanges: true,
    serviceAccount: "workspace-ops-uat@suisakhi-uat.iam.gserviceaccount.com",
  }, (request) => dispatchWorkspaceOperation(request, getHandlers,
      getProjectId()));
}

module.exports = {createWorkspaceOperations, dispatchWorkspaceOperation, OPERATIONS};
