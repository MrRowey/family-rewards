import { createHash } from "node:crypto";
import { createReadStream } from "node:fs";
import { lstat, readFile, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const files = ["database.dump", "uploads.tar", "install.env", "compose.release.yml", "images.json"];
async function fingerprint(directory, name) {
  const path = join(directory, name);
  const info = await lstat(path);
  if (!info.isFile() || info.size === 0) throw new Error("Invalid backup file: " + name);
  const hash = createHash("sha256");
  for await (const chunk of createReadStream(path)) hash.update(chunk);
  return { name, bytes: info.size, sha256: hash.digest("hex") };
}
export async function seal(directory) {
  const entries = await Promise.all(files.map(name => fingerprint(directory, name)));
  const manifest = { format: 1, capturedAt: new Date().toISOString(), files: entries };
  await writeFile(join(directory, "manifest.json"), JSON.stringify(manifest, null, 2) + "\n", { mode: 0o600, flag: "wx" });
  return manifest;
}
export async function verify(directory) {
  const path = join(directory, "manifest.json");
  const info = await lstat(path);
  if (!info.isFile() || info.size > 65536) throw new Error("Invalid manifest");
  const manifest = JSON.parse(await readFile(path, "utf8"));
  if (manifest.format !== 1 || !Number.isFinite(Date.parse(manifest.capturedAt)) || !Array.isArray(manifest.files) || manifest.files.length !== files.length) throw new Error("Invalid manifest");
  for (const name of files) {
    const entries = manifest.files.filter(entry => entry.name === name);
    if (entries.length !== 1) throw new Error("Missing or duplicate entry: " + name);
    const actual = await fingerprint(directory, name);
    if (entries[0].bytes !== actual.bytes || entries[0].sha256 !== actual.sha256) throw new Error("Integrity check failed: " + name);
  }
  return manifest;
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    const [command, directory] = process.argv.slice(2);
    if (!directory || !["seal", "verify"].includes(command)) throw new Error("Usage: node backup-manifest.mjs seal|verify DIRECTORY");
    await (command === "seal" ? seal(directory) : verify(directory));
    console.log("Backup " + command + " successful");
  } catch (error) { console.error(error.message); process.exitCode = 1; }
}
