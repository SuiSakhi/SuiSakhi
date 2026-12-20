const { initializeApp, getApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret, defineString } = require("firebase-functions/params");
const { createFlow, FlowError } = require("./flow");

initializeApp();
const authKey = defineSecret("MSG91_AUTH_KEY");
const hmacKey = defineSecret("OTP_PLAN_B_HMAC_KEY");
const template = defineString("MSG91_OTP_TEMPLATE_ID");
const runtimeAccount = "otp-plan-b-uat@suisakhi-uat.iam.gserviceaccount.com";
const options = { region: "us-central1", serviceAccount: runtimeAccount, enforceAppCheck: true,
  secrets: [authKey, hmacKey], maxInstances: 5, timeoutSeconds: 30 };

function requireUat() {
  if (getApp().options.projectId !== "suisakhi-uat")
    throw new HttpsError("failed-precondition", "This prototype is UAT only.");
}
async function msg91(path, params, method) {
  const url = new URL("https://control.msg91.com/api/v5/otp" + path);
  for (const [key, value] of Object.entries(params)) url.searchParams.set(key, value);
  const response = await fetch(url, { method, headers: { authkey: authKey.value() },
    signal: AbortSignal.timeout(10000), redirect: "error" });
  if (!response.ok) throw new Error("Provider unavailable");
  return await response.json();
}
function flow() {
  return createFlow({ db: getFirestore(), auth: getAuth(), secret: hmacKey.value(),
    provider: {
      async send(phone) {
        const result = await msg91("", { template_id: template.value(),
          mobile: phone.slice(1), otp_length: "6", otp_expiry: "5" }, "POST");
        if (result.type !== "success") throw new Error("Send failed");
      },
      async verify(phone, otp) {
        const result = await msg91("/verify", { mobile: phone.slice(1), otp }, "GET");
        if (result.type === "success") return true;
        if (result.type === "error" && /otp (not match|expired|invalid)|invalid otp/i.test(result.message || ""))
          return false;
        throw new Error("Verification unavailable");
      }
    } });
}
async function handle(fn) {
  requireUat();
  try { return await fn(); }
  catch (e) {
    if (e instanceof FlowError) throw new HttpsError(e.code, e.message, e.details);
    throw new HttpsError("unavailable", "Verification unavailable. Try again later.");
  }
}
exports.otpPlanBStart = onCall(options, req => handle(() =>
  flow().start(req.data?.phone, req.rawRequest.ip || req.rawRequest.socket?.remoteAddress)));
exports.otpPlanBVerify = onCall(options, req => handle(() =>
  flow().verify(req.data?.challengeId, req.data?.otp)));

// Remove expired encrypted challenges and hashed rate-limit records.
exports.otpPlanBCleanup = onSchedule({ schedule: "every 24 hours",
  region: "us-central1", serviceAccount: runtimeAccount, timeoutSeconds: 120 }, async () => {
  requireUat();
  const db = getFirestore(), cutoff = Date.now();
  for (const name of ["otpPlanBChallenges", "otpPlanBLimits"]) {
    for (let page = 0; page < 10; page++) {
      const snap = await db.collection(name).where("expiresMs", "<=", cutoff).limit(400).get();
      if (snap.empty) break;
      const batch = db.batch();
      snap.docs.forEach(doc => batch.delete(doc.ref));
      await batch.commit();
    }
  }
});
