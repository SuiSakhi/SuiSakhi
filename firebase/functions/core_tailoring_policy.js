const MONEY_PRECISION = 100;

function money(amount) {
  const value = Number(amount);
  if (!Number.isFinite(value)) return 0;
  return Math.round((value + Number.EPSILON) * MONEY_PRECISION) / MONEY_PRECISION;
}

function isMaterialPickedUp(order) {
  const pickupStatus = String(order.inboundPickupStatus || "");
  const orderStatus = String(order.status || "");
  return ["collectedFromCustomer", "receivedAtTailor"].includes(pickupStatus) ||
    ["pickedUp", "atTailor"].includes(orderStatus);
}

function isActiveCoreTailoringOrder(order) {
  const source = order && typeof order === "object" ? order : {};
  return source.assignmentStatus === "finalized" && source.status !== "cancelled";
}

function canReopenTailoringMeasurement(orderStatus) {
  return !["inStitching", "qcPending", "qcPassed", "readyForPickup", "outForDelivery", "delivered"]
    .includes(String(orderStatus || ""));
}

function canSubmitTailoringInstruction(orderStatus) {
  return !["cancelled", "inStitching", "qcPending", "qcPassed", "readyForPickup", "outForDelivery", "delivered"]
    .includes(String(orderStatus || ""));
}

function canBeginTailoringStitching(pendingCustomerInstructionCount) {
  return Number(pendingCustomerInstructionCount || 0) <= 0;
}

function measurementPartnerCanCollectInboundPickup(order, partnerType, accountId, profileId) {
  const source = order && typeof order === "object" ? order : {};
  // A dual-role account can accept the measurement task in its Measurement
  // workspace and collect in its Delivery workspace. Key the prerequisite to
  // the shared account so switching profiles cannot bypass that acceptance.
  const isAssignedMeasurementPartner =
    String(source.measurementPartnerAccountId || "") === String(accountId || "");
  if (!isAssignedMeasurementPartner) return true;

  const acceptedStatuses = ["accepted", "appointment_scheduled", "partner_completed", "completed"];
  return Boolean(source.measurementPartnerAcceptedAt) ||
    acceptedStatuses.includes(String(source.measurementStatus || ""));
}

/**
 * Calculates the approved tailoring cancellation amounts without performing
 * any payment or refund side effect. The 10% fee applies only after physical
 * material pickup and before the caller permits stitching-stage cancellation.
 */
function calculateCoreTailoringCancellation(order, configuredPercent = 10) {
  const source = order && typeof order === "object" ? order : {};
  const total = Math.max(0, Number(source.price) || 0);
  const paid = source.paymentStatus === "fullyPaid" ? total :
    Math.max(0, Number(source.amountPaid) || 0);
  const configured = Number(configuredPercent);
  const policyPercent = Number.isFinite(configured) ?
    Math.max(0, Math.min(100, configured)) : 10;
  const materialPickedUp = isMaterialPickedUp(source);
  const feePercent = materialPickedUp ? policyPercent : 0;
  const requestedFee = money(total * feePercent / 100);
  // The approved policy permits recovery only from money already collected;
  // any higher recovery would be a separate financial policy decision.
  const fee = Math.min(paid, requestedFee);
  const refundDue = money(Math.max(0, paid - fee));
  const feeOutstanding = 0;
  const feeCappedAtPaidAmount = requestedFee > paid;
  return {materialPickedUp, total, paid, feePercent, fee, requestedFee, feeCappedAtPaidAmount, refundDue, feeOutstanding};
}

module.exports = {
  calculateCoreTailoringCancellation,
  canBeginTailoringStitching,
  canReopenTailoringMeasurement,
  canSubmitTailoringInstruction,
  isActiveCoreTailoringOrder,
  isMaterialPickedUp,
  measurementPartnerCanCollectInboundPickup,
};
