// An explicit ANY declaration is separate from a six-digit postal PIN.
function isAnyServiceArea(value) {
  if (Array.isArray(value)) {
    return value.length === 1 && isAnyServiceArea(value[0]);
  }
  return typeof value === "string" && /^(?:ANY|\[ANY\])$/i.test(value.trim());
}

function hasAnyDeliveryServiceArea(profile) {
  if (!profile || profile.partnerType !== "deliveryPartner") return false;
  const extension = profile.partnerData?.extensions?.deliveryPartner;
  if (!extension || typeof extension !== "object") return false;
  return isAnyServiceArea(extension.workshopDetails?.serviceAreaPincodes) ||
    isAnyServiceArea(extension.serviceArea);
}

module.exports = {isAnyServiceArea, hasAnyDeliveryServiceArea};
