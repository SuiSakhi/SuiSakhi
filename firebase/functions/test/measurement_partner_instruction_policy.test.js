const test = require("node:test");
const assert = require("node:assert/strict");
const {
  isAssignedMeasurementPartner,
  isMeasurementPartnerInstructionAudioPath,
} = require("../measurement_partner_instruction_policy");

const assignment = {
  assignmentVersion: "v1",
  orderModuleType: "coreTailoring",
  assignmentStatus: "finalized",
  status: "measurementPending",
  measurementPartnerAccountId: "account-1",
  measurementPartnerProfileId: "profile-1",
};

test("only the current assigned Measurement Partner profile matches", () => {
  assert.equal(isAssignedMeasurementPartner(assignment, "account-1", "profile-1"), true);
  assert.equal(isAssignedMeasurementPartner(assignment, "account-2", "profile-1"), false);
  assert.equal(isAssignedMeasurementPartner(assignment, "account-1", "profile-2"), false);
  assert.equal(isAssignedMeasurementPartner({...assignment, status: "cancelled"}, "account-1", "profile-1"), false);
  assert.equal(isAssignedMeasurementPartner({...assignment, assignmentStatus: "offered"}, "account-1", "profile-1"), false);
});

test("measurement voice playback is restricted to the exact order and instruction path", () => {
  const validPath = "order_measurement_partner_instruction_media/customer-1/orders/order-1/instruction_0123456789abcdef.m4a";
  assert.equal(isMeasurementPartnerInstructionAudioPath("customer-1", "order-1", "0123456789abcdef", validPath), true);
  assert.equal(isMeasurementPartnerInstructionAudioPath("customer-2", "order-1", "0123456789abcdef", validPath), false);
  assert.equal(isMeasurementPartnerInstructionAudioPath("customer-1", "order-2", "0123456789abcdef", validPath), false);
  assert.equal(isMeasurementPartnerInstructionAudioPath("customer-1", "order-1", "fedcba9876543210", validPath), false);
  assert.equal(isMeasurementPartnerInstructionAudioPath("customer-1", "order-1", "../private", validPath), false);
});
