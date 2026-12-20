const admin = require("firebase-admin");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {MAX_PHOTO_BYTES, parseOrderPhotoPath, isLinkedOrderPhoto,
  photoAccessAccountIds, makeOrderPhotoPreview} = require("./order_photo_preview");

admin.initializeApp();
const db = admin.firestore();

async function isRoutingStaff(auth) {
  const [adminDoc, supportDoc] = await Promise.all([
    db.doc("config/admin").get(), db.doc("config/support").get(),
  ]);
  const admins = adminDoc.get("adminUids");
  const supportUids = supportDoc.get("supportUids");
  const supportPhones = supportDoc.get("supportPhones");
  return (Array.isArray(admins) && admins.includes(auth.uid)) ||
    (Array.isArray(supportUids) && supportUids.includes(auth.uid)) ||
    (typeof auth.token.phone_number === "string" && Array.isArray(supportPhones) &&
      supportPhones.includes(auth.token.phone_number));
}

exports.getTailoringOrderPhotoPreview = onCall({
  region: "us-central1",
  enforceAppCheck: true,
  invoker: "private", preserveExternalChanges: true,
  serviceAccount: "workspace-ops-staging@suisakhi-uat-staging.iam.gserviceaccount.com",
  memory: "512MiB",
  timeoutSeconds: 60,
  maxInstances: 3,
  concurrency: 4,
}, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Sign in required.");
  const project = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT;
  if (project !== "suisakhi-uat-staging") throw new HttpsError("failed-precondition", "UAT only.");
  const photo = parseOrderPhotoPath(request.data && request.data.storagePath);
  if (!photo) throw new HttpsError("invalid-argument", "Invalid order photo.");
  const snapshot = await db.collection("orders").doc(photo.orderId).get();
  const order = snapshot.data();
  if (!snapshot.exists || !isLinkedOrderPhoto(order, photo)) {
    throw new HttpsError("permission-denied", "This photo is not linked to the order.");
  }
  // The client cannot select a Storage object outside the order's linked fields.
  let authorized = photo.kind === "order_pickup_photos" &&
    [order.customerId, order.customerUid].includes(request.auth.uid);
  const phone = request.auth.token.phone_number;
  if (!authorized && typeof phone === "string") {
    const accounts = await Promise.all(photoAccessAccountIds(order, photo.kind)
        .map((id) => db.collection("accounts").doc(id).get()));
    authorized = accounts.some((account) => account.exists && account.get("mobileE164") === phone);
  }
  if (!authorized && !await isRoutingStaff(request.auth)) {
    throw new HttpsError("permission-denied", "This order photo is unavailable to this account.");
  }

  const bucket = admin.storage().bucket("suisakhi-uat-staging.firebasestorage.app");
  const file = bucket.file(photo.path);
  let metadata;
  try {
    [metadata] = await file.getMetadata();
  } catch (error) {
    if (error.code === 404) throw new HttpsError("not-found", "The saved photo could not be found.");
    console.error("Order photo metadata unavailable", {orderId: photo.orderId, code: error.code});
    throw new HttpsError("unavailable", "The saved photo could not be accessed.");
  }
  const size = Number(metadata.size || 0);
  if (!String(metadata.contentType || "").toLowerCase().startsWith("image/") ||
      !Number.isSafeInteger(size) || size <= 0 || size > MAX_PHOTO_BYTES) {
    throw new HttpsError("failed-precondition", "The saved photo is invalid.");
  }
  try {
    const [bytes] = await file.download({validation: "crc32c"});
    const preview = await makeOrderPhotoPreview(bytes);
    return {contentType: "image/jpeg", base64: preview.toString("base64")};
  } catch (error) {
    console.error("Order photo preview failed", {orderId: photo.orderId, code: error.code || "decode"});
    throw new HttpsError("failed-precondition", "The saved photo could not be displayed.");
  }
});
