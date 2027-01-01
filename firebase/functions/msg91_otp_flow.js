const crypto = require("node:crypto");

class FlowError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code;
  }
}

const fail = (code, message) => { throw new FlowError(code, message); };
const SECOND = 1000;
const COOLDOWN = 180 * SECOND;
const CHALLENGE_LIFETIME = 300 * SECOND;
const PHONE_WINDOW = 4 * 60 * 60 * SECOND;
const IP_WINDOW = 15 * 60 * SECOND;
const DAILY_LIMIT = 100;

function createFlow({ db, auth, provider, secret, now = Date.now }) {
  if (!/^[a-f0-9]{64}$/i.test(secret)) {
    throw new Error("Invalid OTP HMAC secret configuration");
  }
  const key = Buffer.from(secret, "hex");
  const encryptionKey = crypto.createHmac("sha256", key)
    .update("suisakhi-msg91-otp-encryption-v1")
    .digest();
  const hash = (label, value) => crypto.createHmac("sha256", key)
    .update(`${label}:${value}`)
    .digest("hex");

  function encrypt(value) {
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv("aes-256-gcm", encryptionKey, iv);
    const encrypted = Buffer.concat([
      cipher.update(value, "utf8"),
      cipher.final(),
    ]);
    return Buffer.concat([iv, cipher.getAuthTag(), encrypted]).toString("base64");
  }

  function decrypt(value) {
    const encrypted = Buffer.from(value, "base64");
    const decipher = crypto.createDecipheriv(
      "aes-256-gcm",
      encryptionKey,
      encrypted.subarray(0, 12),
    );
    decipher.setAuthTag(encrypted.subarray(12, 28));
    return Buffer.concat([
      decipher.update(encrypted.subarray(28)),
      decipher.final(),
    ]).toString("utf8");
  }

  const limits = db.collection("msg91OtpLimits");
  const challenges = db.collection("msg91OtpChallenges");
  const data = (snapshot) => snapshot.exists ? snapshot.data() : {};

  function windowCount(previous, time, duration) {
    return previous.until > time
      ? { count: previous.count || 0, until: previous.until }
      : { count: 0, until: time + duration };
  }

  async function start(phone, ip) {
    if (typeof phone !== "string" || !/^\+91[6-9]\d{9}$/.test(phone)) {
      fail("invalid-argument", "Enter a valid Indian mobile number.");
    }
    if (typeof ip !== "string" || ip.length === 0 || ip.length > 128) {
      fail("unavailable", "Unable to verify this request.");
    }

    const time = now();
    const challengeId = crypto.randomBytes(32).toString("base64url");
    const phoneHash = hash("phone", phone);
    const phoneLimit = limits.doc(`p_${phoneHash}`);
    const ipLimit = limits.doc(`i_${hash("ip", ip)}`);
    const day = new Date(time).toISOString().slice(0, 10);
    const globalLimit = limits.doc(`g_${day}`);
    const challenge = challenges.doc(challengeId);

    await db.runTransaction(async (transaction) => {
      const [phoneSnapshot, ipSnapshot, globalSnapshot] = await Promise.all([
        transaction.get(phoneLimit),
        transaction.get(ipLimit),
        transaction.get(globalLimit),
      ]);
      const previousPhone = data(phoneSnapshot);
      const phoneWindow = windowCount(previousPhone, time, PHONE_WINDOW);
      const ipWindow = windowCount(data(ipSnapshot), time, IP_WINDOW);
      const previousGlobal = data(globalSnapshot);

      if (previousPhone.next > time || phoneWindow.count >= 5 ||
          ipWindow.count >= 15 || (previousGlobal.count || 0) >= DAILY_LIMIT) {
        fail("resource-exhausted", "Request limit reached. Please wait before trying again.");
      }

      transaction.set(phoneLimit, {
        count: phoneWindow.count + 1,
        until: phoneWindow.until,
        next: time + COOLDOWN,
        latest: challengeId,
        expiresMs: phoneWindow.until,
      });
      transaction.set(ipLimit, {
        count: ipWindow.count + 1,
        until: ipWindow.until,
        expiresMs: ipWindow.until,
      });
      transaction.set(globalLimit, {
        count: (previousGlobal.count || 0) + 1,
        expiresMs: time + 2 * 24 * 60 * 60 * SECOND,
      });
      transaction.set(challenge, {
        phoneHash,
        encryptedPhone: encrypt(phone),
        status: "pending",
        attempts: 0,
        expiresMs: time + CHALLENGE_LIFETIME,
      });
    });

    try {
      await provider.send(phone);
    } catch (_) {
      await db.runTransaction(async (transaction) => {
        const snapshot = await transaction.get(challenge);
        if (snapshot.exists) {
          transaction.set(challenge, {
            ...data(snapshot),
            status: "failed",
            encryptedPhone: null,
          });
        }
      });
      fail("unavailable", "SMS could not be requested. Please wait before retrying.");
    }

    await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(challenge);
      if (!snapshot.exists || data(snapshot).status !== "pending") {
        fail("unavailable", "Please request a new code.");
      }
      transaction.set(challenge, { ...data(snapshot), status: "sent" });
    });

    return { challengeId, retryAfterSeconds: COOLDOWN / SECOND };
  }

  async function verify(challengeId, otp) {
    if (typeof challengeId !== "string" ||
        !/^[A-Za-z0-9_-]{43}$/.test(challengeId) ||
        typeof otp !== "string" || !/^\d{6}$/.test(otp)) {
      fail("invalid-argument", "Enter the six-digit code.");
    }

    const challenge = challenges.doc(challengeId);
    const lock = crypto.randomBytes(16).toString("hex");
    const phone = await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(challenge);
      const record = data(snapshot);
      const time = now();
      if (!snapshot.exists || !record.encryptedPhone ||
          record.expiresMs <= time || record.attempts >= 5 ||
          !(record.status === "sent" ||
            (record.status === "verifying" && record.lockUntil <= time))) {
        fail("failed-precondition", "Code expired or unavailable. Request a new code.");
      }
      const phoneSnapshot = await transaction.get(
        limits.doc(`p_${record.phoneHash}`),
      );
      if (data(phoneSnapshot).latest !== challengeId) {
        fail("failed-precondition", "Request a new code.");
      }
      transaction.set(challenge, {
        ...record,
        status: "verifying",
        lock,
        lockUntil: time + 30 * SECOND,
        attempts: record.attempts + 1,
      });
      return decrypt(record.encryptedPhone);
    });

    let valid;
    try {
      valid = await provider.verify(phone, otp);
    } catch (_) {
      valid = null;
    }

    await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(challenge);
      const record = data(snapshot);
      if (!snapshot.exists || record.lock !== lock || record.expiresMs <= now()) {
        fail("failed-precondition", "Code expired or unavailable.");
      }
      const phoneSnapshot = await transaction.get(
        limits.doc(`p_${record.phoneHash}`),
      );
      if (data(phoneSnapshot).latest !== challengeId) {
        fail("failed-precondition", "Request a new code.");
      }
      const exhausted = record.attempts >= 5;
      transaction.set(challenge, {
        ...record,
        lock: null,
        lockUntil: null,
        status: valid === true ? "consumed" : exhausted ? "locked" : "sent",
        encryptedPhone: valid === true || exhausted ? null : record.encryptedPhone,
      });
    });

    if (valid === null) {
      fail("unavailable", "Verification unavailable. Try again later.");
    }
    if (!valid) {
      fail("invalid-argument", "Code is invalid or expired.");
    }

    let user;
    try {
      user = await auth.getUserByPhoneNumber(phone);
    } catch (error) {
      if (error.code !== "auth/user-not-found") throw error;
      try {
        user = await auth.createUser({ phoneNumber: phone });
      } catch (race) {
        if (race.code !== "auth/phone-number-already-exists") throw race;
        user = await auth.getUserByPhoneNumber(phone);
      }
    }
    if (user.disabled) {
      fail("permission-denied", "This account is disabled.");
    }
    return { token: await auth.createCustomToken(user.uid) };
  }

  return { start, verify };
}

module.exports = { createFlow, FlowError };
