const test = require("node:test");
const assert = require("node:assert/strict");
const {HttpsError} = require("firebase-functions/v2/https");
const {
  dispatchPartnerAvailability,
  OPERATIONS,
} = require("../partner_availability_v2");

test("production workspace gateway requires production, auth, and an allowlisted payload", async () => {
  const dispatch = (request, project = "suisakhi-prod") =>
    dispatchPartnerAvailability(request, () => ({}), project);
  await assert.rejects(dispatch({}, "suisakhi-uat"), {code: "failed-precondition"});
  await assert.rejects(dispatch({}), {code: "unauthenticated"});
  await assert.rejects(dispatch({auth: {uid: "u"}, data: {
    operation: "arbitrary", payload: {},
  }}), {code: "invalid-argument"});
  await assert.rejects(dispatch({auth: {uid: "u"}, data: {
    operation: "setTailorAvailability", payload: [],
  }}), {code: "invalid-argument"});
});

test("forwards verified identity to allowlisted workspace handlers", async () => {
  const auth = {uid: "partner-uid", token: {phone_number: "+919850799272"}};
  const app = {appId: "verified-app"};
  const request = {auth, app, rawRequest: {}, data: {
    operation: "setTailorAvailability", payload: {available: true},
  }};
  const handlers = {setTailorAvailability: {run: async (data, context) => {
    assert.deepEqual(data, {available: true});
    assert.equal(context.auth, auth);
    assert.equal(context.app, app);
    throw new HttpsError("permission-denied", "Own profile only");
  }}};
  await assert.rejects(
    dispatchPartnerAvailability(request, () => handlers, "suisakhi-prod"),
    {code: "permission-denied", message: "Own profile only"},
  );
  assert.deepEqual([...OPERATIONS].sort(), [
    "getMeasurementPartnerAssignments",
    "listHelpdeskOrders",
    "setQuickCarePartnerAvailability",
    "setTailorAvailability",
    "updateGarmentCareDeliveryPartnerAvailability",
  ].sort());
});

test("production client routes all gateway operations through the gateway", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const dart = fs.readFileSync(
    path.join(__dirname, "../../../lib/services/workspace_callable.dart"),
    "utf8",
  );
  const block = dart.match(/_productionWorkspaceOperations = <String>\{([\s\S]*?)\};/);
  assert.ok(block);
  const client = [...block[1].matchAll(/'([A-Za-z0-9]+)'/g)]
    .map((match) => match[1]).sort();
  assert.deepEqual(client, [...OPERATIONS].sort());
});

test("every production gateway operation resolves to an existing callable", () => {
  process.env.FIREBASE_CONFIG ||= JSON.stringify({
    projectId: "suisakhi-prod",
    storageBucket: "suisakhi-prod.firebasestorage.app",
  });
  const handlers = require("../index");
  for (const name of OPERATIONS) {
    assert.equal(typeof handlers[name]?.run, "function", name);
  }
});
