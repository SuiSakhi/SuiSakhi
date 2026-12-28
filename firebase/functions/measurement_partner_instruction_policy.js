function isAssignedMeasurementPartner(order, accountId, profileId) {
  return Boolean(order && order.assignmentVersion === "v1" &&
    order.orderModuleType === "coreTailoring" &&
    order.assignmentStatus === "finalized" && order.status !== "cancelled" &&
    String(order.measurementPartnerAccountId || "") === String(accountId || "") &&
    String(order.measurementPartnerProfileId || "") === String(profileId || ""));
}

function isMeasurementPartnerInstructionAudioPath(customerUid, orderId, instructionId, path) {
  if (!customerUid || !orderId || !/^[A-Za-z0-9_-]{16,64}$/.test(String(instructionId || ""))) {
    return false;
  }
  return path === `order_measurement_partner_instruction_media/${customerUid}/orders/${orderId}/instruction_${instructionId}.m4a`;
}

module.exports = {isAssignedMeasurementPartner, isMeasurementPartnerInstructionAudioPath};
