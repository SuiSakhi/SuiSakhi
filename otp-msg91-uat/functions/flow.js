const crypto = require("node:crypto");

class FlowError extends Error {
  constructor(code, message, details) { super(message); this.code = code; this.details = details; }
}
const fail = (code, message, details) => { throw new FlowError(code, message, details); };
const SECOND = 1000;
const COOLDOWN = 180 * SECOND;
const LIFETIME = 300 * SECOND;
const WINDOW = 4 * 60 * 60 * SECOND;
const IP_WINDOW = 15 * 60 * SECOND;

function createFlow({ db, auth, provider, secret, now = Date.now }) {
  if (!/^[a-f0-9]{64}$/i.test(secret)) throw new Error("Invalid HMAC secret configuration");
  const key = Buffer.from(secret, "hex");
  const encKey = crypto.createHmac("sha256", key).update("otp-plan-b-encryption-v1").digest();
  const hash = (label, value) => crypto.createHmac("sha256", key)
    .update(label + ":" + value).digest("hex");
  function encrypt(value) {
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv("aes-256-gcm", encKey, iv);
    const data = Buffer.concat([cipher.update(value, "utf8"), cipher.final()]);
    return Buffer.concat([iv, cipher.getAuthTag(), data]).toString("base64");
  }
  function decrypt(value) {
    const b = Buffer.from(value, "base64");
    const decipher = crypto.createDecipheriv("aes-256-gcm", encKey, b.subarray(0, 12));
    decipher.setAuthTag(b.subarray(12, 28));
    return Buffer.concat([decipher.update(b.subarray(28)), decipher.final()]).toString("utf8");
  }
  const limits = db.collection("otpPlanBLimits");
  const challenges = db.collection("otpPlanBChallenges");
  const data = snap => snap.exists ? snap.data() : {};
  function windowCount(old, time, duration) {
    return old.until > time ? { count: old.count || 0, until: old.until }
      : { count: 0, until: time + duration };
  }
  async function start(phone, ip) {
    if (typeof phone !== "string" || !/^\+91[6-9]\d{9}$/.test(phone))
      fail("invalid-argument", "Enter a valid Indian mobile number.");
    if (!ip) fail("unavailable", "Unable to verify request.");
    const time = now(), id = crypto.randomBytes(32).toString("base64url");
    const phoneHash = hash("phone", phone);
    const p = limits.doc("p_" + phoneHash);
    const i = limits.doc("i_" + hash("ip", ip));
    const day = new Date(time).toISOString().slice(0, 10);
    const g = limits.doc("g_" + day);
    const c = challenges.doc(id);
    await db.runTransaction(async tx => {
      const [ps, is, gs] = await Promise.all([tx.get(p), tx.get(i), tx.get(g)]);
      const pd = data(ps);
      const ic = windowCount(data(is), time, IP_WINDOW);
      const gd = data(gs);
      const dayEnd = Date.parse(day + "T00:00:00Z") + 86400000;
      const blockedUntil = Math.max(
        pd.next > time ? pd.next : 0,
        ic.count >= 15 ? ic.until : 0,
        (gd.count || 0) >= 100 ? dayEnd : 0
      );
      if (blockedUntil > time)
        fail("resource-exhausted", "Request limit reached. Please wait before trying again.",
          { retryAfterSeconds: Math.ceil((blockedUntil - time) / SECOND) });
      // UAT permits repeated successful testing. Retain the per-phone resend
      // cooldown and shared IP/day limits to protect SMS delivery and spend.
      tx.set(p, { next: time + COOLDOWN, latest: id, expiresMs: time + WINDOW });
      tx.set(i, { count: ic.count + 1, until: ic.until, expiresMs: ic.until });
      tx.set(g, { count: (gd.count || 0) + 1, expiresMs: time + 2 * 86400000 });
      tx.set(c, { phoneHash, encryptedPhone: encrypt(phone), status: "pending",
        attempts: 0, expiresMs: time + LIFETIME });
    });
    try {
      await provider.send(phone);
    } catch (_) {
      await db.runTransaction(async tx => {
        const snap = await tx.get(c);
        if (snap.exists) tx.set(c, { ...data(snap), status: "failed", encryptedPhone: null });
      });
      fail("unavailable", "SMS could not be requested. Please wait before retrying.");
    }
    await db.runTransaction(async tx => {
      const snap = await tx.get(c);
      if (!snap.exists || data(snap).status !== "pending")
        fail("unavailable", "Please request a new code.");
      tx.set(c, { ...data(snap), status: "sent" });
    });
    return { challengeId: id, retryAfterSeconds: COOLDOWN / SECOND };
  }
  async function verify(id, otp) {
    if (typeof id !== "string" || !/^[A-Za-z0-9_-]{43}$/.test(id) ||
        typeof otp !== "string" || !/^\d{6}$/.test(otp))
      fail("invalid-argument", "Enter the six-digit code.");
    const c = challenges.doc(id), lock = crypto.randomBytes(16).toString("hex");
    const phone = await db.runTransaction(async tx => {
      const cs = await tx.get(c), d = data(cs), time = now();
      if (!cs.exists || !d.encryptedPhone || d.expiresMs <= time ||
          d.attempts >= 5 || !(d.status === "sent" ||
          (d.status === "verifying" && d.lockUntil <= time)))
        fail("failed-precondition", "Code expired or unavailable. Request a new code.");
      const ps = await tx.get(limits.doc("p_" + d.phoneHash));
      if (data(ps).latest !== id) fail("failed-precondition", "Request a new code.");
      tx.set(c, { ...d, status: "verifying", lock, lockUntil: time + 30000,
        attempts: d.attempts + 1 });
      return decrypt(d.encryptedPhone);
    });
    let valid;
    try { valid = await provider.verify(phone, otp); }
    catch (_) { valid = null; }
    await db.runTransaction(async tx => {
      const cs = await tx.get(c), d = data(cs);
      if (!cs.exists || d.lock !== lock || d.expiresMs <= now())
        fail("failed-precondition", "Code expired or unavailable.");
      const ps = await tx.get(limits.doc("p_" + d.phoneHash));
      if (data(ps).latest !== id) fail("failed-precondition", "Request a new code.");
      // A provider outage is not an invalid code attempt.
      const attempts = valid === null ? Math.max(0, d.attempts - 1) : d.attempts;
      tx.set(c, { ...d, attempts, lock: null, lockUntil: null,
        status: valid === true ? "consumed" : attempts >= 5 ? "locked" : "sent",
        encryptedPhone: valid === true || attempts >= 5 ? null : d.encryptedPhone });
    });
    if (valid === null) fail("unavailable", "Verification unavailable. Try again later.");
    if (!valid) fail("invalid-argument", "Code is invalid or expired.");
    let user;
    try { user = await auth.getUserByPhoneNumber(phone); }
    catch (e) {
      if (e.code !== "auth/user-not-found") throw e;
      try { user = await auth.createUser({ phoneNumber: phone }); }
      catch (race) {
        if (race.code !== "auth/phone-number-already-exists") throw race;
        user = await auth.getUserByPhoneNumber(phone);
      }
    }
    if (user.disabled) fail("permission-denied", "This account is disabled.");
    return { token: await auth.createCustomToken(user.uid) };
  }
  return { start, verify };
}
module.exports = { createFlow, FlowError };
