const admin = require("firebase-admin");

function readRuntimeConfig(environment = process.env) {
  let runtimeConfig = {};
  try {
    runtimeConfig = JSON.parse(environment.FIREBASE_CONFIG || "{}");
  } catch (_) {
    runtimeConfig = {};
  }
  return runtimeConfig;
}

function resolveDefaultStorageBucketName({
  appOptions = {},
  runtimeConfig = {},
  environment = process.env,
} = {}) {
  const projectId = appOptions.projectId || runtimeConfig.projectId ||
    environment.GCLOUD_PROJECT || environment.GCP_PROJECT;
  const bucketName = appOptions.storageBucket || runtimeConfig.storageBucket ||
    environment.FIREBASE_STORAGE_BUCKET ||
    (projectId ? `${projectId}.firebasestorage.app` : "");
  if (!bucketName) {
    throw new Error("Firebase Storage bucket is not configured for this project.");
  }
  return bucketName;
}

function getConfiguredStorageBucketName(environment = process.env) {
  return resolveDefaultStorageBucketName({
    runtimeConfig: readRuntimeConfig(environment),
    environment,
  });
}

function getDefaultStorageBucket() {
  const appOptions = admin.app().options || {};
  const runtimeConfig = readRuntimeConfig();
  const bucketName = resolveDefaultStorageBucketName({
    appOptions,
    runtimeConfig,
  });
  return admin.storage().bucket(bucketName);
}

module.exports = {
  getConfiguredStorageBucketName,
  getDefaultStorageBucket,
  resolveDefaultStorageBucketName,
};
