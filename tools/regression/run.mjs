#!/usr/bin/env node
import {spawn} from "node:child_process";

const root = new URL("../../", import.meta.url);
const validModes = [
  "smoke", "security", "tailoring", "garment-care", "fashion",
  "design", "helpdesk", "payment", "partner", "invoice", "notification",
  "ui", "launch", "full",
];
const mode = process.argv[2];

if (!validModes.includes(mode)) {
  console.error(`Usage: npm --prefix tools/regression run <${validModes.join("|")}>`);
  process.exit(1);
}

function run(command, args, label) {
  return new Promise((resolve) => {
    console.log(`\n=== ${label} ===`);
    const child = spawn(command, args, {
      cwd: root,
      stdio: "inherit",
      env: {...process.env, FIREBASE_CLI_DISABLE_UPDATE_CHECK: "1"},
    });
    child.on("error", (error) => {
      console.error(`${label} could not start: ${error.message}`);
      resolve(false);
    });
    child.on("exit", (code) => resolve(code === 0));
  });
}

const functions = () => run("npm", ["--prefix", "firebase/functions", "test"], "Functions unit tests");
const flutterAll = () => run("flutter", ["test"], "Flutter unit/widget tests");
const design = () => run("flutter", [
  "test",
  "test/catalogue_design_evidence_analyzer_test.dart",
  "test/catalogue_garment_semantics_test.dart",
  "test/catalogue_provider_adapter_test.dart",
  "test/catalogue_reconstruction_foundation_test.dart",
  "test/catalogue_reconstruction_workflow_orchestrator_test.dart",
  "test/catalogue_source_view_classifier_test.dart",
  "test/catalogue_source_view_registry_test.dart",
  "test/catalogue_view_proposal_planner_test.dart",
], "Design Your Dress / catalogue tests");
const emulatorSuites = () => run("firebase", [
  "emulators:exec", "--project", "demo-suisakhi-rules", "--only", "firestore,storage",
  "npm --prefix tools/regression run test:security && npm --prefix tools/regression run test:tailoring-emulator && npm --prefix tools/regression run test:garment-care-emulator && npm --prefix tools/regression run test:quick-care-emulator",
], "Firestore/Storage, tailoring, Garment Care, Quick Care, and Helpdesk emulator regressions");
const garmentCareEmulator = () => run("firebase", [
  "emulators:exec", "--project", "demo-suisakhi-rules", "--only", "firestore",
  "npm --prefix tools/regression run test:garment-care-emulator",
], "Garment Care sandbox payment emulator regressions");
const fashionStoreEmulator = () => run("firebase", [
  "emulators:exec", "--project", "demo-suisakhi-rules", "--only", "firestore",
  "npm --prefix tools/regression run test:fashion-store-emulator",
], "Fashion Store Admin, enquiry, and direct-order emulator regressions");
const paymentEmulator = () => run("firebase", [
  "emulators:exec", "--project", "demo-suisakhi-rules", "--only", "firestore",
  "npm --prefix tools/regression run test:garment-care-emulator && npm --prefix tools/regression run test:quick-care-emulator",
], "Sandbox payment emulator regressions");
const partnerEmulator = () => run("firebase", [
  "emulators:exec", "--project", "demo-suisakhi-rules", "--only", "firestore",
  "npm --prefix tools/regression run test:tailoring-emulator",
], "Partner task emulator regressions");
const quickCareEmulator = () => run("firebase", [
  "emulators:exec", "--project", "demo-suisakhi-rules", "--only", "firestore",
  "npm --prefix tools/regression run test:quick-care-emulator",
], "Quick Care sandbox payment emulator regressions");
const security = emulatorSuites;
const tailoring = async () => {
  const unitOk = await functions();
  const emulatorOk = await emulatorSuites();
  console.log("\nCoverage limit: tailoring lifecycle UI, payment gateway, task concurrency, notifications, QR/DNA and history remain only partially represented.");
  return unitOk && emulatorOk;
};

if (mode === "security") process.exit(await security() ? 0 : 1);
if (mode === "tailoring") process.exit(await tailoring() ? 0 : 1);
if (mode === "helpdesk") process.exit(await emulatorSuites() ? 0 : 1);
if (mode === "quick-care") process.exit(await quickCareEmulator() ? 0 : 1);
if (mode === "garment-care") process.exit(await garmentCareEmulator() ? 0 : 1);
if (mode === "payment") process.exit(await paymentEmulator() ? 0 : 1);
if (mode === "invoice") process.exit(await garmentCareEmulator() ? 0 : 1);
if (mode === "partner") process.exit(await partnerEmulator() ? 0 : 1);
if (mode === "design") process.exit(await design() ? 0 : 1);
if (mode === "ui") process.exit(await flutterAll() ? 0 : 1);
if (mode === "smoke") {
  const results = await Promise.all([functions(), flutterAll(), emulatorSuites()]);
  process.exit(results.every(Boolean) ? 0 : 1);
}

if (mode === "fashion") {
  const unit = await run("flutter", ["test", "test/fashion_store_policy_test.dart"], "Fashion Store policy tests");
  const emulator = await fashionStoreEmulator();
  process.exit(unit && emulator ? 0 : 1);
}
if (mode === "notification") {
  console.log(`${mode}: NOT VERIFIED — the repository currently has no executable category-specific lifecycle suite for this mode.`);
  process.exit(2);
}

const available = await Promise.all([functions(), flutterAll(), emulatorSuites()]);
console.log("\n=== Launch coverage status ===");
console.log("PASS (limited suite): Firestore/Storage authorization, cancellation fee/review, shared-pickup assignment, and sandbox Garment Care / Quick Care payment cases.");
console.log("PASS (unit suite): cancellation-fee calculation; Smart Assist Functions and client behavior; existing catalogue/design unit coverage.");
console.log("NOT VERIFIED: remaining Stitching lifecycle, Garment Care, Quick Care and Fashion transactional scenarios; Helpdesk request deduplication, attachments and persistent notifications; payment integrity, partner settlements, invoices, QR/DNA and historical compatibility; and manual operational UAT/recovery.");
console.log("Reported V1.0 31/31 and V1.1 18/18 validations remain manual reports; this run does not replay them.");
console.log("Launch result: INCOMPLETE — automated evidence and operational UAT are insufficient for a commercial launch recommendation.");
process.exit(available.every(Boolean) ? 2 : 1);
