const {test} = require("node:test");
const assert = require("node:assert/strict");
const {isAnyServiceArea, hasAnyDeliveryServiceArea} = require("../service_area_coverage");

test("only an explicit ANY declaration grants unrestricted delivery coverage", () => {
  assert.equal(isAnyServiceArea(["ANY"]), true);
  assert.equal(isAnyServiceArea("[any]"), true);
  assert.equal(isAnyServiceArea(["ANY", "411057"]), false);
  assert.equal(isAnyServiceArea(["999999"]), false);
  const profile = {partnerType: "deliveryPartner", partnerData: {extensions: {
    deliveryPartner: {workshopDetails: {serviceAreaPincodes: ["ANY"]}},
  }}};
  assert.equal(hasAnyDeliveryServiceArea(profile), true);
  assert.equal(hasAnyDeliveryServiceArea({...profile, partnerType: "tailor"}), false);
  assert.equal(hasAnyDeliveryServiceArea({partnerType: "deliveryPartner", partnerData: {
    extensions: {deliveryPartner: {serviceArea: "411057, 411058"}},
  }}), false);
});
