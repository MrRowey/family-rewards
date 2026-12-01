import { readFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { validateImages } from "./prepare-install.mjs";
export function validateManifest(raw, expected) {
  if (!/^[a-f0-9]{64}$/.test(expected) || createHash("sha256").update(raw).digest("hex") !== expected) throw new Error("Manifest checksum mismatch");
  const m = JSON.parse(raw);
  if (!m || Object.keys(m).sort().join(",") !== "app,migration,revision,version" ||
      !/^\d{2}\.(0[1-9]|1[0-2])\.\d+(-rc\.[1-9]\d*)?$/.test(m.version) ||
      !/^[a-f0-9]{40}$/.test(m.revision) || typeof m.app !== "string" || typeof m.migration !== "string") throw new Error("Invalid release manifest");
  validateImages(m.app,m.migration);
  return m;
}
if (process.argv.length === 4) {
  try {
    const m = validateManifest(await readFile(process.argv[2]), process.argv[3]);
    console.log([m.app,m.migration,m.version,m.revision].join("\n"));
  } catch (e) { console.error(e.message); process.exitCode=1; }
}
