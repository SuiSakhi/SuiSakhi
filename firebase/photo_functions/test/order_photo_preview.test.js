const test = require("node:test");
const assert = require("node:assert/strict");
const sharp = require("sharp");
const {parseOrderPhotoPath, isLinkedOrderPhoto, photoAccessAccountIds,
  makeOrderPhotoPreview, MAX_PHOTO_BYTES} = require("../order_photo_preview");

const notePath = "measurement_note_photos/order-1/uid-1/123.jpg";
const pickupPath = "order_pickup_photos/order-1/uid-2/456.png";
const order = {orderModuleType: "coreTailoring", measurementPartnerNotePhotoPath: notePath,
  inboundPickupPhotoPath: pickupPath, assignedTailorAccountId: "tailor-1",
  measurementPartnerAccountId: "measure-1", inboundPickupPartnerAccountId: "pickup-1"};

test("only canonical order photo paths are accepted", () => {
  assert.equal(parseOrderPhotoPath(notePath).orderId, "order-1");
  assert.equal(parseOrderPhotoPath(pickupPath).kind, "order_pickup_photos");
  for (const path of ["", "../secret", notePath + "/extra", notePath.replace("123.jpg", "../x.jpg"),
    notePath.replace(".jpg", ".pdf"), "gs://bucket/" + notePath]) {
    assert.equal(parseOrderPhotoPath(path), null);
  }
});

test("each photo must be linked to its exact order field", () => {
  assert.equal(isLinkedOrderPhoto(order, parseOrderPhotoPath(notePath)), true);
  assert.equal(isLinkedOrderPhoto(order, parseOrderPhotoPath(pickupPath)), true);
  assert.equal(isLinkedOrderPhoto(order, parseOrderPhotoPath(notePath.replace("123", "999"))), false);
  assert.equal(isLinkedOrderPhoto({...order, orderModuleType: "quickFix"}, parseOrderPhotoPath(notePath)), false);
  assert.deepEqual(photoAccessAccountIds(order, "measurement_note_photos"), ["tailor-1", "measure-1"]);
  assert.deepEqual(photoAccessAccountIds(order, "order_pickup_photos"), ["tailor-1", "measure-1", "pickup-1"]);
});

test("preview decodes images and bounds output dimensions and input size", async () => {
  const input = await sharp({create: {width: 2500, height: 100, channels: 3, background: "white"}}).png().toBuffer();
  const output = await makeOrderPhotoPreview(input);
  const metadata = await sharp(output).metadata();
  assert.equal(metadata.format, "jpeg");
  assert.equal(metadata.width, 2400);
  await assert.rejects(makeOrderPhotoPreview(Buffer.alloc(0)));
  await assert.rejects(makeOrderPhotoPreview(Buffer.alloc(MAX_PHOTO_BYTES + 1)));
  await assert.rejects(makeOrderPhotoPreview(Buffer.from("not an image")));
});
