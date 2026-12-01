import { readFile, writeFile } from "node:fs/promises";
import { hostStatusSchema, matchesApproval } from "./update-status";

export async function readHostStatus() {
  const directory = process.env.LHV_UPDATE_STATUS_DIR;
  if (!directory) return null;
  try {
    const raw = await readFile(directory + "/status.json", "utf8");
    if (raw.length > 40000) return null;
    return hostStatusSchema.parse(JSON.parse(raw));
  } catch {
    return null;
  }
}

export async function requestHostUpdate(checksum: string) {
  const directory = process.env.LHV_UPDATE_REQUEST_DIR;
  const status = await readHostStatus();
  if (!directory || status?.phase !== "idle" || !status.available || !matchesApproval(status.available.checksum, checksum)) return false;
  await writeFile(directory + "/approval.json", JSON.stringify({ checksum, requestedAt: new Date().toISOString() }), { flag: "wx", mode: 0o600 });
  return true;
}
