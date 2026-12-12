function isCurrentTailoringOfferRecipient(order, state, offer, accountId, profileId, now = Date.now()) {
  const activeCandidate = state && state.activeCandidate && typeof state.activeCandidate === "object" ?
    state.activeCandidate : {};
  const expiry = offer && offer.expiresAt;
  const expiresAt = expiry && typeof expiry.toMillis === "function" ? expiry.toMillis() :
    expiry && typeof expiry.toDate === "function" ? expiry.toDate().getTime() : Number(expiry);
  return Boolean(order && order.assignmentStatus === "offered" && state && state.status === "offered" &&
    String(state.currentOfferId || "").trim() && activeCandidate.accountId === accountId &&
    activeCandidate.profileId === profileId && offer && offer.status === "offered" &&
    offer.offerId === state.currentOfferId && offer.targetAccountId === accountId &&
    offer.targetProfileId === profileId && Number.isFinite(expiresAt) && expiresAt > now);
}

function isAssignedTailoringMediaRecipient(order, accountId, profileId) {
  return Boolean(order && ["finalized", "awaiting_customer_decision"].includes(String(order.assignmentStatus || "").trim()) &&
    String(order.assignedTailorAccountId || "").trim() === accountId &&
    String(order.assignedTailorProfileId || "").trim() === profileId);
}

function findTailoringOrderInstructionMedia(order, orderId, storagePath) {
  const customerUid = String(order && (order.customerId || order.customerUid) || "").trim();
  const id = String(orderId || "").trim();
  const path = String(storagePath || "").trim();
  if (!customerUid || !id || !path || path.includes("..")) return null;
  const expectedPrefix = "order_instruction_media/" + customerUid + "/orders/" + id + "/";
  if (!path.startsWith(expectedPrefix)) return null;
  const media = Array.isArray(order && order.instructionMedia) ? order.instructionMedia : [];
  return media.find((item) =>
    item && typeof item === "object" &&
    ["audio", "video"].includes(String(item.kind || "").trim().toLowerCase()) &&
    String(item.storagePath || "").trim() === path) || null;
}

module.exports = {
  findTailoringOrderInstructionMedia,
  isCurrentTailoringOfferRecipient,
  isAssignedTailoringMediaRecipient,
};
