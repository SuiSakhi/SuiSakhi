const assert = require("node:assert/strict");
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const { createFlow } = require("../flow");
async function main() {
  if (!/^127\.0\.0\.1:\d+$|^localhost:\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST || ""))
    throw new Error("Local Firestore emulator required");
  const app = initializeApp({ projectId: "demo-otp-plan-b" });
  const db = getFirestore(app);
  if (!/^127\.0\.0\.1:\d+$|^localhost:\d+$/.test(process.env.FIREBASE_AUTH_EMULATOR_HOST || ""))
    throw new Error("Local Auth emulator required");
  const auth = getAuth(app);
  const existing = await auth.createUser({ phoneNumber: "+919000000001" });
  let sends = 0;
  const provider = {
    async send() { sends++; },
    async verify(_phone, otp) { return otp === "123456"; }
  };
  const flow = createFlow({ db, auth, provider, secret: "b".repeat(64) });
  const requests = await Promise.allSettled([
    flow.start("+919000000001", "local"), flow.start("+919000000001", "local")
  ]);
  assert.equal(requests.filter(r => r.status === "fulfilled").length, 1);
  assert.equal(sends, 1);
  const challenge = requests.find(r => r.status === "fulfilled").value.challengeId;
  await assert.rejects(flow.verify(challenge, "000000"), e => e.code === "invalid-argument");
  const token = (await flow.verify(challenge, "123456")).token;
  const response = await fetch("http://" + process.env.FIREBASE_AUTH_EMULATOR_HOST +
    "/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=demo", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ token, returnSecureToken: true })
    });
  assert.equal(response.status, 200);
  const signedIn = await response.json();
  const claims = JSON.parse(Buffer.from(signedIn.idToken.split(".")[1], "base64url"));
  assert.equal(claims.sub, existing.uid);
  assert.equal(claims.phone_number, "+919000000001");
  assert.equal(claims.firebase.sign_in_provider, "custom");
  await assert.rejects(flow.verify(challenge, "123456"), e => e.code === "failed-precondition");
  await db.terminate();
  await deleteApp(app);
  console.log("Firestore emulator integration passed");
}
main().catch(e => { console.error(e); process.exitCode = 1; });
