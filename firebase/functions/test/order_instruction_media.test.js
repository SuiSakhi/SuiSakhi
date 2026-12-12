const test = require("node:test");
const assert = require("node:assert/strict");
const {
  findTailoringOrderInstructionMedia,
  isCurrentTailoringOfferRecipient,
  isAssignedTailoringMediaRecipient,
} = require("../order_instruction_media");

const order = {
  customerUid: "customer-1",
  instructionMedia: [
    {kind: "audio", storagePath: "order_instruction_media/customer-1/orders/order-1/audio.m4a"},
    {kind: "video", storagePath: "order_instruction_media/customer-1/orders/order-1/video.mp4"},
  ],
};

test("initial order voice and video paths are linked to their tailoring order", () => {
  assert.equal(findTailoringOrderInstructionMedia(order, "order-1", order.instructionMedia[0].storagePath).kind, "audio");
  assert.equal(findTailoringOrderInstructionMedia(order, "order-1", order.instructionMedia[1].storagePath).kind, "video");
});

test("media from another customer or order cannot be signed", () => {
  assert.equal(findTailoringOrderInstructionMedia(order, "order-2", order.instructionMedia[0].storagePath), null);
  assert.equal(findTailoringOrderInstructionMedia(order, "order-1", "order_instruction_media/customer-2/orders/order-1/audio.m4a"), null);
  assert.equal(findTailoringOrderInstructionMedia(order, "order-1", "order_instruction_media/customer-1/orders/order-1/../private.m4a"), null);
});

test("arbitrary unlisted or unsupported media cannot be signed", () => {
  assert.equal(findTailoringOrderInstructionMedia(order, "order-1", "order_instruction_media/customer-1/orders/order-1/other.mp4"), null);
  assert.equal(findTailoringOrderInstructionMedia({
    ...order,
    instructionMedia: [{kind: "document", storagePath: "order_instruction_media/customer-1/orders/order-1/file.pdf"}],
  }, "order-1", "order_instruction_media/customer-1/orders/order-1/file.pdf"), null);
});


test("only the current offered Tailor can read media before acceptance", () => {
  const order = {assignmentStatus: "offered"};
  const state = {
    status: "offered",
    currentOfferId: "order-1_2",
    activeCandidate: {accountId: "account-1", profileId: "profile-1"},
  };
  const offer = {
    status: "offered",
    offerId: "order-1_2",
    targetAccountId: "account-1",
    targetProfileId: "profile-1",
    expiresAt: Date.now() + 60_000,
  };
  assert.equal(isCurrentTailoringOfferRecipient(order, state, offer, "account-1", "profile-1"), true);
  assert.equal(isCurrentTailoringOfferRecipient(order, state, offer, "account-2", "profile-2"), false);
  assert.equal(isCurrentTailoringOfferRecipient(order, {...state, status: "searching"}, offer, "account-1", "profile-1"), false);
  assert.equal(isCurrentTailoringOfferRecipient({...order, assignmentStatus: "finalized"}, state, offer, "account-1", "profile-1"), false);
  assert.equal(isCurrentTailoringOfferRecipient(order, state, {...offer, expiresAt: Date.now() - 1}, "account-1", "profile-1"), false);
  assert.equal(isCurrentTailoringOfferRecipient(order, state, {...offer, targetProfileId: "profile-2"}, "account-1", "profile-1"), false);
});

test("only the assigned Tailor can read media after acceptance", () => {
  const order = {
    assignmentStatus: "awaiting_customer_decision",
    assignedTailorAccountId: "account-1",
    assignedTailorProfileId: "profile-1",
  };
  assert.equal(isAssignedTailoringMediaRecipient(order, "account-1", "profile-1"), true);
  assert.equal(isAssignedTailoringMediaRecipient(order, "account-2", "profile-2"), false);
  assert.equal(isAssignedTailoringMediaRecipient({...order, assignmentStatus: "offered"}, "account-1", "profile-1"), false);
});
