import { readFileSync, openSync, closeSync, fstatSync, constants, unlinkSync, writeFileSync, renameSync } from "node:fs";
import { resolve, join } from "node:path";
import { spawnSync } from "node:child_process";
import { validateManifest } from "./release-manifest.mjs";

const [installation, backup, manifestPath, trustedChecksum] = process.argv.slice(2);
if (!trustedChecksum || !process.stdin.isTTY) throw new Error("Interactive host administrator required");
const root = resolve(installation);
// Serialize consumers before reading or changing approval state.
if (process.env.LHV_CONSUMER_LOCK !== "held") {
  const result = spawnSync("flock", ["-n", join(root, ".consumer.lock"), "env", "LHV_CONSUMER_LOCK=held", process.execPath, ...process.argv.slice(1)], { stdio: "inherit" });
  process.exit(result.status ?? 1);
}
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
function publish(phase, installed = status.installed) {
  const temp = statusPath + "." + process.pid;
  writeFileSync(temp, JSON.stringify({ ...status, installed, phase, available: phase === "healthy" ? null : status.available }), { mode: 0o644, flag: "wx" });
  renameSync(temp, statusPath);
}
// The updater owns phase transitions after interactive approval.
const result = spawnSync("bash", [new URL("./update-host.sh", import.meta.url).pathname, root, resolve(backup), resolve(manifestPath), trustedChecksum], { stdio: "inherit" });
if (result.status !== 0) { process.exitCode = 1; }
else { publish("healthy", manifest.version); unlinkSync(approvalPath); }
