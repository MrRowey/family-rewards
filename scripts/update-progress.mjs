import { readFileSync, openSync, writeFileSync, fsyncSync, fchmodSync, closeSync, renameSync, existsSync } from "node:fs";
import { join } from "node:path";
const [root, requested, version] = process.argv.slice(2);
const directory = join(root, "update-channel/status");
const target = join(directory, "status.json");
const status = JSON.parse(readFileSync(target, "utf8"));
const phase = requested === "reconcile" ? (existsSync(join(root, ".update-in-progress")) ? "recovery-required" : status.phase) : requested;
if (!["idle", "backup", "migration", "starting", "healthy", "rollback-running", "rollback-ready", "recovery-required"].includes(phase)) throw new Error("Invalid phase");
if (requested === "reconcile" && !existsSync(join(root, ".update-in-progress"))) process.exit(0);
if (phase === "healthy") {
  if (!/^\d{2}\.\d{1,2}\.\d+(?:-rc\.\d+)?$/.test(version)) throw new Error("Invalid version");
  status.installed = version;
  status.available = null;
}
status.phase = phase;
const temp = target + "." + process.pid;
const fd = openSync(temp, "wx", 0o644);
try { writeFileSync(fd, JSON.stringify(status)); fchmodSync(fd, 0o644); fsyncSync(fd); } finally { closeSync(fd); }
renameSync(temp, target);
const dir = openSync(directory, "r");
try { fsyncSync(dir); } finally { closeSync(dir); }
