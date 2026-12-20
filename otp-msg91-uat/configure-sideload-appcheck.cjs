#!/usr/bin/env node
// Configure only the SuiSakhi UAT Android app for private APK distribution.
// Requires an authenticated gcloud session and a linked Play Integrity project.
const { execFileSync } = require("node:child_process");

const project = "suisakhi-uat";
const appId = "1:676114589398:android:46a742c6184da1fd044b77";
const sha256 = "16011d80d6d1b20a5deeb022f3aca70adeb253cbcd9968b1436444650085d38d";
const configUrl = `https://firebaseappcheck.googleapis.com/v1/projects/676114589398/apps/${appId}/playIntegrityConfig`;
const shaUrl = `https://firebase.googleapis.com/v1beta1/projects/${project}/androidApps/${appId}/sha`;

async function main() {
  const token = execFileSync("gcloud", ["auth", "print-access-token"], {
    encoding: "utf8", stdio: ["ignore", "pipe", "pipe"]
  }).trim();
  async function request(url, method = "GET", body) {
    const response = await fetch(url, {
      method, headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", "x-goog-user-project": project },
      ...(body ? { body: JSON.stringify(body) } : {})
    });
    const result = await response.json();
    if (!response.ok) throw new Error(`Google API ${response.status}: ${result.error?.status || "request failed"}`);
    return result;
  }
  const [config, fingerprints] = await Promise.all([request(configUrl), request(shaUrl)]);
  const registered = (fingerprints.certificates || []).some(c =>
    c.certType === "SHA_256" && c.shaHash.replace(/:/g, "").toLowerCase() === sha256);
  console.log("Current UAT App Check settings", JSON.stringify({
    appIntegrity: config.appIntegrity, deviceIntegrity: config.deviceIntegrity,
    accountDetails: config.accountDetails, apkCertificateRegistered: registered
  }));
  if (!registered) throw new Error("APK signing SHA-256 is not registered for the UAT Android app.");
  if (!process.argv.includes("--apply")) {
    console.log("Read-only check complete. Use --apply to configure sideloaded UAT APKs.");
    return;
  }
  const desired = {
    name: config.name,
    appIntegrity: { allowUnrecognizedVersion: true },
    deviceIntegrity: { minDeviceRecognitionLevel: "MEETS_DEVICE_INTEGRITY" },
    accountDetails: { requireLicensed: false }
  };
  const updated = await request(configUrl + "?updateMask=appIntegrity,deviceIntegrity,accountDetails", "PATCH", desired);
  console.log("Updated UAT App Check settings", JSON.stringify({
    appIntegrity: updated.appIntegrity, deviceIntegrity: updated.deviceIntegrity,
    accountDetails: updated.accountDetails
  }));
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
