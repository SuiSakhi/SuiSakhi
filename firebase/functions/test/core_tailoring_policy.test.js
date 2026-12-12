const test = require("node:test");
const assert = require("node:assert/strict");
const {
  canBeginTailoringStitching,
  canReopenTailoringMeasurement,
  canSubmitTailoringInstruction,
  calculateCoreTailoringCancellation,
  isActiveCoreTailoringOrder,
  isMaterialPickedUp,
  measurementPartnerCanCollectInboundPickup,
} =
  require("../core_tailoring_policy");

test("order-linked instructions are writable only before stitching starts", () => {
  for (const status of ["pending", "atTailor"]) {
    assert.equal(canSubmitTailoringInstruction(status), true, status);
  }
  for (const status of ["cancelled", "inStitching", "qcPending", "qcPassed", "readyForPickup", "outForDelivery", "delivered"]) {
    assert.equal(canSubmitTailoringInstruction(status), false, status);
  }
});

test("unacknowledged Customer instruction updates block stitching", () => {
  assert.equal(canBeginTailoringStitching(0), true);
  assert.equal(canBeginTailoringStitching(null), true);
  assert.equal(canBeginTailoringStitching(1), false);
});

test("measurement may be reopened before stitching starts only", () => {
  assert.equal(canReopenTailoringMeasurement("pending"), true);
  assert.equal(canReopenTailoringMeasurement("atTailor"), true);
  for (const status of ["inStitching", "qcPending", "qcPassed", "readyForPickup", "outForDelivery", "delivered"]) {
    assert.equal(canReopenTailoringMeasurement(status), false, status);
  }
});

test("combined measurement partner must accept measurement before collection", () => {
  const assignedMeasurementPartner = {
    measurementPartnerAccountId: "account-1",
    measurementPartnerProfileId: "profile-1",
    measurementStatus: "awaiting_appointment",
  };
  assert.equal(
    measurementPartnerCanCollectInboundPickup(
      assignedMeasurementPartner,
      "measurementPartner",
      "account-1",
      "profile-1",
    ),
    false,
  );
  assert.equal(
    measurementPartnerCanCollectInboundPickup(
      {...assignedMeasurementPartner, measurementPartnerAcceptedAt: "2026-12-06T12:00:00Z"},
      "measurementPartner",
      "account-1",
      "profile-1",
    ),
    true,
  );
  assert.equal(
    measurementPartnerCanCollectInboundPickup(
      assignedMeasurementPartner,
      "deliveryPartner",
      "account-1",
      "delivery-profile",
    ),
    false,
  );
  assert.equal(
    measurementPartnerCanCollectInboundPickup(
      {...assignedMeasurementPartner, measurementStatus: "appointment_scheduled"},
      "deliveryPartner",
      "account-1",
      "delivery-profile",
    ),
    true,
  );
  assert.equal(
    measurementPartnerCanCollectInboundPickup(
      assignedMeasurementPartner,
      "deliveryPartner",
      "different-account",
      "profile-1",
    ),
    true,
  );
});

test("pre-pickup cancellation has no fee and refunds the full amount paid", () => {
  const result = calculateCoreTailoringCancellation({
    status: "pending",
    assignmentStatus: "finalized",
    inboundPickupStatus: "assigned",
    paymentStatus: "advancePaid",
    price: 1200,
    amountPaid: 600,
  });
  assert.equal(result.materialPickedUp, false);
  assert.equal(result.feePercent, 0);
  assert.equal(result.fee, 0);
  assert.equal(result.refundDue, 600);
});

test("post-pickup cancellation charges 10% of the full approved order value", () => {
  const result = calculateCoreTailoringCancellation({
    status: "pending",
    inboundPickupStatus: "collectedFromCustomer",
    paymentStatus: "advancePaid",
    price: 1200,
    amountPaid: 600,
  });
  assert.equal(result.materialPickedUp, true);
  assert.equal(result.fee, 120);
  assert.equal(result.refundDue, 480);
});

test("fully paid post-pickup cancellation computes refund from paid amount", () => {
  const result = calculateCoreTailoringCancellation({
    status: "atTailor",
    paymentStatus: "fullyPaid",
    price: 1200,
    amountPaid: 1200,
  });
  assert.equal(result.materialPickedUp, true);
  assert.equal(result.fee, 120);
  assert.equal(result.refundDue, 1080);
});

test("legacy picked-up and at-tailor order states count as physical custody", () => {
  assert.equal(isMaterialPickedUp({status: "pickedUp"}), true);
  assert.equal(isMaterialPickedUp({status: "atTailor"}), true);
});

test("pickup not yet collected has no fee even after advance payment", () => {
  const result = calculateCoreTailoringCancellation({
    status: "pending",
    inboundPickupStatus: "awaiting_assignment",
    paymentStatus: "advancePaid",
    price: 1000,
    amountPaid: 500,
  });
  assert.equal(result.fee, 0);
  assert.equal(result.refundDue, 500);
  assert.equal(result.feeOutstanding, 0);
});

test("configured fee remains bounded and falls back to 10 when invalid", () => {
  const order = {status: "atTailor", paymentStatus: "advancePaid", price: 1000, amountPaid: 500};
  assert.equal(calculateCoreTailoringCancellation(order, 15).fee, 150);
  assert.equal(calculateCoreTailoringCancellation(order, 150).fee, 500);
  assert.equal(calculateCoreTailoringCancellation(order, "bad").fee, 100);
});

test("a partial payment caps the cancellation fee and never creates a balance due", () => {
  const result = calculateCoreTailoringCancellation({
    status: "atTailor",
    paymentStatus: "advancePaid",
    price: 1200,
    amountPaid: 50,
  });
  assert.equal(result.requestedFee, 120);
  assert.equal(result.fee, 50);
  assert.equal(result.feeCappedAtPaidAmount, true);
  assert.equal(result.refundDue, 0);
  assert.equal(result.feeOutstanding, 0);
});

test("cancelled or unfinalized orders are not active partner assignments", () => {
  assert.equal(isActiveCoreTailoringOrder({assignmentStatus: "finalized", status: "pending"}), true);
  assert.equal(isActiveCoreTailoringOrder({assignmentStatus: "finalized", status: "cancelled"}), false);
  assert.equal(isActiveCoreTailoringOrder({assignmentStatus: "cancelled", status: "cancelled"}), false);
  assert.equal(isActiveCoreTailoringOrder({assignmentStatus: "offered", status: "pending"}), false);
});
