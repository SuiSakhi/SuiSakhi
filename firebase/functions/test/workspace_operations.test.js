const test = require("node:test");
const assert = require("node:assert/strict");
const {HttpsError} = require("firebase-functions/v2/https");
const {dispatchWorkspaceOperation, OPERATIONS} = require("../workspace_operations");

test("workspace operations require UAT, authentication and an allowed operation", async () => {
  const dispatch = (request, project = "suisakhi-uat") =>
    dispatchWorkspaceOperation(request, () => ({}), project);
  await assert.rejects(dispatch({}, "suisakhi-prod"), {code: "failed-precondition"});
  await assert.rejects(dispatch({}), {code: "unauthenticated"});
  await assert.rejects(dispatch({auth: {uid: "u"}, data: {
    operation: "arbitrary", payload: {},
  }}), {code: "invalid-argument"});
  await assert.rejects(dispatch({auth: {uid: "u"}, data: {
    operation: "setTailorAvailability", payload: [],
  }}), {code: "invalid-argument"});
});

test("forwards verified identity and preserves handler permission errors", async () => {
  const auth = {uid: "u", token: {phone_number: "+919999999999"}};
  const request = {auth, data: {operation: "setTailorAvailability", payload: {available: true}}};
  const handlers = {setTailorAvailability: {run: async (data, context) => {
    assert.equal(context.auth, auth);
    assert.equal(data.available, true);
    throw new HttpsError("permission-denied", "Own profile only");
  }}};
  await assert.rejects(dispatchWorkspaceOperation(request, () => handlers, "suisakhi-uat"),
    {code: "permission-denied", message: "Own profile only"});
});

test("each allowed operation is an existing callable", () => {
  process.env.FIREBASE_CONFIG ||= JSON.stringify({
    projectId: "suisakhi-uat", storageBucket: "suisakhi-uat.firebasestorage.app",
  });
  const handlers = require("../index");
  for (const name of OPERATIONS) assert.equal(typeof handlers[name]?.run, "function", name);
});

test("Flutter and server workspace operation lists match", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const dart = fs.readFileSync(path.join(__dirname, "../../../lib/services/workspace_callable.dart"), "utf8");
  const list = dart.match(/static const _operations = <String>\{([\s\S]*?)\};/);
  assert.ok(list);
  const client = [...list[1].matchAll(/'([A-Za-z0-9]+)'/g)].map((match) => match[1]).sort();
  assert.deepEqual(client, [...OPERATIONS].sort());
});

test("initializes the default Admin app when a named app already exists", () => {
  const {execFileSync} = require("node:child_process");
  const cwd = require("node:path").resolve(__dirname, "..");
  const script = `
    const admin = require("firebase-admin");
    admin.initializeApp({projectId: "suisakhi-uat", storageBucket: "suisakhi-uat.firebasestorage.app"}, "other");
    require("./index");
    if (admin.app().name !== "[DEFAULT]") process.exit(1);
  `;
  execFileSync(process.execPath, ["-e", script], {cwd, env: {
    ...process.env,
    FIREBASE_CONFIG: JSON.stringify({projectId: "suisakhi-uat", storageBucket: "suisakhi-uat.firebasestorage.app"}),
  }});
});

test("every order lifecycle callable is routed through the UAT gateway", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const root = path.resolve(__dirname, "../../..");
  const dart = fs.readFileSync(path.join(root, "lib/services/order_lifecycle_service.dart"), "utf8");
  const index = fs.readFileSync(path.join(root, "firebase/functions/index.js"), "utf8");
  const exported = new Set([...index.matchAll(/exports\.([A-Za-z0-9]+)\s*=/g)].map(m => m[1]));
  const referenced = [...dart.matchAll(/['"]([A-Za-z][A-Za-z0-9]+)['"]/g)]
      .map(m => m[1]).filter(name => exported.has(name));
  assert.ok(referenced.length > 30);
  for (const name of referenced) assert.ok(OPERATIONS.has(name), `Missing UAT route for ${name}`);
});

test("explicit workspace calls have matching UAT routes", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const lib = path.resolve(__dirname, "../../../lib");
  for (const file of fs.readdirSync(lib, {recursive: true})) {
    if (!file.endsWith(".dart")) continue;
    const source = fs.readFileSync(path.join(lib, file), "utf8");
    for (const match of source.matchAll(/WorkspaceCallable\.call\(\s*['"]([A-Za-z0-9]+)['"]/g)) {
      assert.ok(OPERATIONS.has(match[1]), `Missing UAT route ${match[1]} in ${file}`);
    }
  }
});
