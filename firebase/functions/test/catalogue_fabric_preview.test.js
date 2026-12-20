const {test} = require("node:test");
const assert = require("node:assert/strict");

process.env.FIREBASE_CONFIG ||= JSON.stringify({
  projectId: "suisakhi-uat", storageBucket: "suisakhi-uat.firebasestorage.app",
});
const {generateCatalogueFabricPreviewsV2: preview} = require("../index");

test("fabric preview requires a signed-in customer", async () => {
  await assert.rejects(preview.run({data: {}}), {
    code: "unauthenticated", message: "Sign in required.",
  });
});

test("fabric preview rejects invalid input before accessing services", async () => {
  await assert.rejects(preview.run({auth: {uid: "test"}, data: {}}), {
    code: "invalid-argument",
  });
  await assert.rejects(preview.run({auth: {uid: "test"}, data: {
    designId: "design", versionId: "version", fabricMimeType: "image/jpeg",
    fabricImageBase64: "a".repeat(7 * 1024 * 1024 + 1),
  }}), {code: "invalid-argument"});
});
