const sharp = require("sharp");

const MAX_PHOTO_BYTES = 10 * 1024 * 1024;
const MAX_PREVIEW_BYTES = 5 * 1024 * 1024;

function parseOrderPhotoPath(value) {
  if (typeof value !== "string") return null;
  const match = /^(measurement_note_photos|order_pickup_photos)\/([A-Za-z0-9_-]{1,128})\/([A-Za-z0-9_-]{1,128})\/([A-Za-z0-9_-]+\.(?:jpg|jpeg|png|heic|webp))$/i.exec(value);
  if (!match) return null;
  return {kind: match[1], orderId: match[2], uploaderUid: match[3], path: value};
}

function isLinkedOrderPhoto(order, photo) {
  if (!order || !photo || !(order.orderModuleType === "coreTailoring" || order.assignmentVersion === "v1")) return false;
  const field = photo.kind === "measurement_note_photos" ? "measurementPartnerNotePhotoPath" :
    photo.kind === "order_pickup_photos" ? "inboundPickupPhotoPath" : null;
  return Boolean(field && order[field] === photo.path);
}

function photoAccessAccountIds(order, kind) {
  const fields = kind === "measurement_note_photos" ?
    ["assignedTailorAccountId", "measurementPartnerAccountId"] :
    ["assignedTailorAccountId", "measurementPartnerAccountId", "inboundPickupPartnerAccountId",
      "outboundHandoverPartnerAccountId", "deliveryPartnerAccountId"];
  return [...new Set(fields.map((field) => order[field])
      .filter((id) => typeof id === "string" && /^[A-Za-z0-9_-]{1,128}$/.test(id)))];
}

async function makeOrderPhotoPreview(bytes) {
  if (!Buffer.isBuffer(bytes) || !bytes.length || bytes.length > MAX_PHOTO_BYTES) {
    throw new Error("Invalid photo size.");
  }
  const image = sharp(bytes, {limitInputPixels: 32000000, failOn: "error"});
  const output = await image.rotate().resize({width: 2400, height: 2400, fit: "inside",
    withoutEnlargement: true}).jpeg({quality: 88}).toBuffer();
  if (output.length > MAX_PREVIEW_BYTES) throw new Error("Photo preview is too large.");
  return output;
}

module.exports = {MAX_PHOTO_BYTES, parseOrderPhotoPath, isLinkedOrderPhoto,
  photoAccessAccountIds, makeOrderPhotoPreview};
