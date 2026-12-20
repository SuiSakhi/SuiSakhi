const { test } = require("node:test");
const assert = require("node:assert/strict");
const { createFlow } = require("../flow");
class MemoryDb {
  constructor() { this.docs = new Map(); this.queue = Promise.resolve(); }
  collection(name) { return { doc: id => name + "/" + id }; }
  runTransaction(fn) {
    const task = this.queue.then(async () => {
      const changes = new Map();
      const tx = {
        get: async ref => {
          const value = changes.has(ref) ? changes.get(ref) : this.docs.get(ref);
          return { exists: value !== undefined, data: () => structuredClone(value) };
        },
        set: (ref, value) => { changes.set(ref, structuredClone(value)); }
      };
      const result = await fn(tx);
      for (const [ref, value] of changes) this.docs.set(ref, value);
      return result;
    });
    this.queue = task.catch(() => {});
    return task;
  }
}
function setup() {
  const db = new MemoryDb(), users = new Map();
  let time = 1700000000000, sends = 0, failSend = false;
  const auth = {
    async getUserByPhoneNumber(p) {
      if (!users.has(p)) throw Object.assign(new Error(), { code: "auth/user-not-found" });
      return users.get(p);
    },
    async createUser({ phoneNumber }) {
      const user = { uid: "uid-" + users.size, phoneNumber };
      users.set(phoneNumber, user); return user;
    },
    async createCustomToken(uid) { return "token-for-" + uid; }
  };
  const provider = {
    async send() { sends++; if (failSend) throw new Error(); },
    async verify(_p, code) { return code === "123456"; }
  };
  const flow = createFlow({ db, auth, provider, secret: "a".repeat(64), now: () => time });
  return { flow, db, users, auth, provider, advance: n => { time += n; },
    failSend: () => { failSend = true; }, sends: () => sends };
}
const phone = "+919999990001", ip = "test-ip";
const rejectsCode = (promise, code) => assert.rejects(promise, e => e.code === code);
test("valid OTP signs in once and reuses the existing UID", async () => {
  const s = setup(), first = await s.flow.start(phone, ip);
  assert.equal(first.retryAfterSeconds, 180);
  assert.equal((await s.flow.verify(first.challengeId, "123456")).token, "token-for-uid-0");
  await rejectsCode(s.flow.verify(first.challengeId, "123456"), "failed-precondition");
  s.advance(180000);
  const second = await s.flow.start(phone, ip);
  assert.equal((await s.flow.verify(second.challengeId, "123456")).token, "token-for-uid-0");
  assert.equal(s.users.size, 1);
});
test("cooldown and concurrent sends prevent duplicate requests", async () => {
  const s = setup();
  const results = await Promise.allSettled([s.flow.start(phone, ip), s.flow.start(phone, ip)]);
  assert.equal(results.filter(r => r.status === "fulfilled").length, 1);
  assert.equal(s.sends(), 1);
  await rejectsCode(s.flow.start(phone, ip), "resource-exhausted");
});
test("wrong codes lock after five attempts", async () => {
  const s = setup(), c = await s.flow.start(phone, ip);
  for (let i = 0; i < 5; i++) await rejectsCode(s.flow.verify(c.challengeId, "000000"), "invalid-argument");
  await rejectsCode(s.flow.verify(c.challengeId, "123456"), "failed-precondition");
});
test("expired and superseded challenges are rejected", async () => {
  const s = setup(), first = await s.flow.start(phone, ip);
  s.advance(180000);
  await s.flow.start(phone, ip);
  await rejectsCode(s.flow.verify(first.challengeId, "123456"), "failed-precondition");
  s.advance(300001);
  await rejectsCode(s.flow.verify(first.challengeId, "123456"), "failed-precondition");
});
test("provider failure never issues a challenge and retains cooldown", async () => {
  const s = setup(); s.failSend();
  await rejectsCode(s.flow.start(phone, ip), "unavailable");
  await rejectsCode(s.flow.start(phone, ip), "resource-exhausted");
  const c = [...s.db.docs].find(([k]) => k.startsWith("otpPlanBChallenges/"))[1];
  assert.equal(c.encryptedPhone, null);
});
test("disabled accounts cannot receive tokens", async () => {
  const s = setup();
  s.users.set(phone, { uid: "disabled", disabled: true });
  const c = await s.flow.start(phone, ip);
  await rejectsCode(s.flow.verify(c.challengeId, "123456"), "permission-denied");
});
test("validation and rate limits fail closed", async () => {
  const s = setup();
  await rejectsCode(s.flow.start("123", ip), "invalid-argument");
  await rejectsCode(s.flow.start(phone, ""), "unavailable");
  await rejectsCode(s.flow.verify("bad", "123456"), "invalid-argument");
  for (let i = 0; i < 6; i++) { await s.flow.start(phone, ip); s.advance(180000); }
  // The shared IP limit still protects SMS spend.
  for (let i = 0; i < 9; i++) { await s.flow.start(phone, ip); s.advance(180000); }
  const sameWindow = setup();
  for (let i = 0; i < 15; i++) {
    await sameWindow.flow.start("+919850" + String(100000 + i), ip);
  }
  await assert.rejects(sameWindow.flow.start(phone, ip), e =>
    e.code === "resource-exhausted" && e.details.retryAfterSeconds === 900);
});

test("provider outages do not consume invalid-code attempts", async () => {
  const s = setup(), c = await s.flow.start(phone, ip);
  s.provider.verify = async () => { throw new Error("provider offline"); };
  for (let i = 0; i < 6; i++) await rejectsCode(s.flow.verify(c.challengeId, "000000"), "unavailable");
  s.provider.verify = async () => true;
  assert.equal((await s.flow.verify(c.challengeId, "123456")).token, "token-for-uid-0");
});
