// Prepare a UAT gateway and care scheduler source package without binding secrets used
// exclusively by other exported functions. The gateway still dispatches the
// original handlers and retains its App Check and service-account settings.
const fs = require("node:fs");
const path = require("node:path");
const root = path.resolve(__dirname, "../..");
const destination = process.argv[2];
if (!destination || !path.isAbsolute(destination) || fs.existsSync(destination)) {
  throw new Error("Provide a new absolute destination directory.");
}
const source = path.join(root, "firebase/functions");
const target = path.join(destination, "functions");
fs.mkdirSync(destination, {recursive: true});
fs.cpSync(source, target, {recursive: true, filter: (entry) => {
  const name = path.basename(entry);
  return !["node_modules", ".git", "test"].includes(name) &&
    !name.startsWith(".env") && !name.endsWith(".log") && !name.includes("runtimeconfig");
}});
fs.renameSync(path.join(target, "index.js"), path.join(target, "uat_gateway_handlers.js"));
fs.writeFileSync(path.join(target, "index.js"),
  'exports.workspaceOperationsV2 = require("./workspace_operations").createWorkspaceOperations(() => require("./uat_gateway_handlers"));\n' +
  'exports.autoRouteGarmentCareOrders = require("./uat_care_scheduler").autoRouteGarmentCareOrders;\n');
fs.symlinkSync(path.join(source, "node_modules"), path.join(target, "node_modules"), "dir");
fs.writeFileSync(path.join(destination, "firebase.json"), JSON.stringify({
  functions: [{source: "functions", codebase: "default",
    ignore: ["node_modules", ".git", "firebase-debug.log", "firebase-debug.*.log"]}],
}, null, 2));
console.log(destination);
