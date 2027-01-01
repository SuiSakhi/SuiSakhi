const { getApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret, defineString } = require("firebase-functions/params");
const { createFlow, FlowError } = require("./msg91_otp_flow");

const authKey = defineSecret("MSG91_AUTH_KEY");
const hmacKey = defineSecret("OTP_PLAN_B_HMAC_KEY");
const template = defineString("MSG91_OTP_TEMPLATE_ID", {
  default: "6b25f62baee3b97e550652a2",
});

const callableOptions = {
  region: "us-central1",
  timeoutSeconds: 30,
  memory: "256MiB",
  maxInstances: 5,
  enforceAppCheck: true,
  secrets: [authKey, hmacKey],
};

function requireProduction() {
  if (getApp().options.projectId !== "suisakhi-prod") {
    throw new HttpsError("failed-precondition", "This OTP service is Production only.");
  }
}

async function requestMsg91(path, params, method) {
  const url = new URL(`https://control.msg91.com/api/v5/otp${path}`);
  for (const [key, value] of Object.entries(params)) {
    url.searchParams.set(key, value);
  }
  const response = await fetch(url, {
    method,
    headers: { authkey: authKey.value() },
    signal: AbortSignal.timeout(10_000),
    redirect: "error",
  });
  if (!response.ok) throw new Error("MSG91 request failed");
  return response.json();
}

function createOtpFlow() {
  return createFlow({
    db: getFirestore(),
    auth: getAuth(),
    secret: hmacKey.value(),
    provider: {
      async send(phone) {
        const templateId = template.value().trim();
        if (!templateId) throw new Error("MSG91 template is not configured");
        const result = await requestMsg91("", {
          template_id: templateId,
          mobile: phone.slice(1),
          otp_length: "6",
          otp_expiry: "5",
        }, "POST");
        if (result.type !== "success") throw new Error("MSG91 send failed");
      },
      async verify(phone, otp) {
        const result = await requestMsg91("/verify", {
          mobile: phone.slice(1),
          otp,
        }, "GET");
        if (result.type === "success") return true;
        if (result.type === "error" &&
            /otp (not match|expired|invalid)|invalid otp/i.test(result.message || "")) {
          return false;
        }
        throw new Error("MSG91 verification failed");
      },
    },
  });
}

async function handle(fn) {
  requireProduction();

  try {
    return await fn();
  } catch (error) {
    if (error instanceof FlowError) {
      throw new HttpsError(error.code, error.message);
    }

    console.error("[MSG91 OTP] Unexpected backend failure", {
      name: String(error?.name || "UnknownError"),
      code: String(error?.code || "unknown"),
    });

    throw new HttpsError(
      "unavailable",
      "Verification unavailable. Try again later."
    );
  }
}

exports.otpPlanBStart = onCall(callableOptions, (request) => handle(() =>
  createOtpFlow().start(
    request.data?.phone,
    request.rawRequest.ip || request.rawRequest.socket?.remoteAddress,
  ),
));

exports.otpPlanBVerify = onCall(callableOptions, (request) => handle(() =>
  createOtpFlow().verify(request.data?.challengeId, request.data?.otp),
));

exports.otpPlanBCleanup = onSchedule({
  schedule: "every 24 hours",
  region: "us-central1",
  timeoutSeconds: 120,
  maxInstances: 1,
}, async () => {
  requireProduction();
  const db = getFirestore();
  const cutoff = Date.now();
  for (const collection of ["msg91OtpChallenges", "msg91OtpLimits"]) {
    for (let page = 0; page < 10; page++) {
      const snapshot = await db.collection(collection)
        .where("expiresMs", "<=", cutoff)
        .limit(400)
        .get();
      if (snapshot.empty) break;
      const batch = db.batch();
      snapshot.docs.forEach((document) => batch.delete(document.ref));
      await batch.commit();
    }
  }
});
