import { writeFileSync } from "node:fs";
import { validateManifest } from "./release-manifest.mjs";
const [url, checksum, destination] = process.argv.slice(2);
const parsed = new URL(url);
if (parsed.origin !== "https://github.com" || !/^\/MrRowey\/family-rewards\/releases\/download\/[^/]+\/release-manifest\.json$/.test(parsed.pathname) || parsed.search || parsed.hash) throw new Error("Unexpected release URL");
const response = await fetch(parsed, { signal: AbortSignal.timeout(30000) });
if (!response.ok || !response.body) throw new Error("Release download failed");
const reader = response.body.getReader();
let length = 0;
const chunks = [];
for (;;) {
  const { done, value } = await reader.read();
  if (done) break;
  length += value.length;
  if (length > 16384) { await reader.cancel(); throw new Error("Manifest too large"); }
  chunks.push(value);
}
const raw = Buffer.concat(chunks);
validateManifest(raw, checksum);
writeFileSync(destination, raw, { flag: "wx", mode: 0o600 });
