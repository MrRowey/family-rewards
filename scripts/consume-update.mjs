import { readFileSync, openSync, closeSync, fstatSync, constants, unlinkSync } from "node:fs";
import { resolve, join } from "node:path";
import { spawnSync } from "node:child_process";
import { validateManifest } from "./release-manifest.mjs";

const locked = process.argv[2] === "--locked";
const [installation, backup, manifestPath, trustedChecksum] = process.argv.slice(locked ? 3 : 2);
if (!trustedChecksum || !process.stdin.isTTY) throw new Error("Interactive host administrator required");
const root = resolve(installation);
// Invoked only by the host wrapper; updater independently serializes execution.
if (!locked || fstatSync(7).ino !== fstatSync(openSync(join(root, ".consumer.lock"), constants.O_RDONLY | constants.O_NOFOLLOW)).ino || spawnSync("flock", ["-n", "7"], { stdio: ["ignore", "ignore", "ignore", "ignore", "ignore", "ignore", "ignore", 7] }).status !== 0) throw new Error("Use consume-update.sh with inherited lock");
const manifest = validateManifest(readFileSync(manifestPath), trustedChecksum);
const statusPath = join(root, "update-channel/status/status.json");
const status = JSON.parse(readFileSync(statusPath, "utf8"));
if (status.phase !== "idle" || status.available?.checksum !== trustedChecksum || status.available?.version !== manifest.version) throw new Error("Release not staged");
const approvalPath = join(root, "update-channel/requests/approval.json");
const fd = openSync(approvalPath, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
let approval;
try {
  const stat = fstatSync(fd);
  if (!stat.isFile() || stat.size > 1024 || stat.uid !== 65532) throw new Error("Invalid approval file");
  approval = JSON.parse(readFileSync(fd, "utf8"));
} finally { closeSync(fd); }
if (approval.checksum !== trustedChecksum || Object.keys(approval).sort().join(",") !== "checksum,requestedAt") throw new Error("Approval mismatch");
// The updater owns phase transitions after interactive approval.
const result = spawnSync("bash", [new URL("./update-host.sh", import.meta.url).pathname, root, resolve(backup), resolve(manifestPath), trustedChecksum], { stdio: "inherit" });
if (result.status !== 0) { process.exitCode = 1; }
else { unlinkSync(approvalPath); }
