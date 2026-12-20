"use strict";

const {spawnSync} = require("node:child_process");
const path = require("node:path");
const test = require("node:test");
const assert = require("node:assert/strict");

const {resolveDefaultStorageBucketName} = require("../storage_bucket");

test("UAT project configuration resolves to the UAT Storage bucket", () => {
  assert.equal(
    resolveDefaultStorageBucketName({
      runtimeConfig: {projectId: "suisakhi-uat"},
      environment: {},
    }),
    "suisakhi-uat.firebasestorage.app",
  );
});

test("configured Storage buckets take precedence over project-derived names", () => {
  assert.equal(
    resolveDefaultStorageBucketName({
      appOptions: {projectId: "suisakhi-uat", storageBucket: "uat-custom-bucket"},
      runtimeConfig: {projectId: "suisakhitest", storageBucket: "dev-bucket"},
      environment: {FIREBASE_STORAGE_BUCKET: "environment-bucket"},
    }),
    "uat-custom-bucket",
  );
});

test("catalogue trigger and worker both bind to the active Firebase project", () => {
  const script = [
    'const {TARGET_BUCKET} = require("./catalogue_processor/firebase_worker");',
    'const {EXPECTED_BUCKET} = require("./catalogue_processor/worker_orchestrator");',
    'process.stdout.write(`${TARGET_BUCKET}|${EXPECTED_BUCKET}`);',
  ].join("\n");
  const result = spawnSync(process.execPath, ["-e", script], {
    cwd: path.resolve(__dirname, ".."),
    encoding: "utf8",
    env: {
      ...process.env,
      FIREBASE_CONFIG: JSON.stringify({projectId: "suisakhi-uat"}),
      FIREBASE_STORAGE_BUCKET: "",
      GCLOUD_PROJECT: "",
      GCP_PROJECT: "",
    },
  });

  assert.equal(result.status, 0, result.stderr);
  assert.equal(
    result.stdout,
    "suisakhi-uat.firebasestorage.app|suisakhi-uat.firebasestorage.app",
  );
});

test("bucket resolution fails closed when no project or bucket is configured", () => {
  assert.throws(
    () => resolveDefaultStorageBucketName({environment: {}}),
    /Firebase Storage bucket is not configured for this project/,
  );
});
