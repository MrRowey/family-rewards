import { readFileSync, writeFileSync, renameSync, existsSync } from "node:fs";
import { validateManifest } from "./release-manifest.mjs";
import { join, dirname } from "node:path";

const [directory, installed, manifestPath, checksum, notesPath] = process.argv.slice(2);
if (!directory || !/^\d{2}\.\d{1,2}\.\d+(?:-rc\.\d+)?$/.test(installed)) throw new Error("Invalid installed version");
if (existsSync(join(dirname(dirname(directory)), ".update-in-progress"))) throw new Error("Recovery required");
const manifest = validateManifest(readFileSync(manifestPath), checksum);
const notes = notesPath ? readFileSync(notesPath, "utf8").slice(0, 8000) : "";
const status = { installed, available: manifest.version === installed ? null : { version: manifest.version, checksum, notes }, phase: "idle" };
const target = join(directory, "status.json");
const temporary = target + "." + process.pid;
writeFileSync(temporary, JSON.stringify(status), { mode: 0o644, flag: "wx" });
renameSync(temporary, target);
