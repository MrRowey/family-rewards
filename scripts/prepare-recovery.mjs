import { randomBytes } from "node:crypto";
import { mkdir, readFile, writeFile, realpath } from "node:fs/promises";
import { resolve, dirname, basename } from "node:path";
import { pathToFileURL } from "node:url";
import { verify } from "./backup-manifest.mjs";
import { validateImages } from "./prepare-install.mjs";

export function recoveryConfig(raw, port = 3300) {
  if (!Number.isInteger(port) || port < 1024 || port > 65535 || port === 3000) throw new Error("Choose a separate recovery port");
  const allowed = new Set(["COMPOSE_PROJECT_NAME", "POSTGRES_USER", "POSTGRES_DB", "POSTGRES_PASSWORD", "JWT_SECRET", "APP_IMAGE", "MIGRATION_IMAGE", "COOKIE_SECURE"]);
  const values = new Map();
  for (const line of raw.split(/\r?\n/)) {
    if (!line.trim() || line.startsWith("#")) continue;
    const match = /^([A-Z_]+)=([a-zA-Z0-9_./:@-]+)$/.exec(line);
    if (!match || !allowed.has(match[1]) || values.has(match[1])) throw new Error("Unsupported backup configuration");
    values.set(match[1], match[2]);
  }
  validateImages(values.get("APP_IMAGE"), values.get("MIGRATION_IMAGE"));
  if (!/^[a-f0-9]{64}$/.test(values.get("POSTGRES_PASSWORD") ?? "") || !/^[a-f0-9]{96}$/.test(values.get("JWT_SECRET") ?? "")) throw new Error("Unsupported credential format");
  for (const key of ["POSTGRES_USER", "POSTGRES_DB"]) if (values.has(key) && !/^[a-zA-Z_][a-zA-Z0-9_]{0,62}$/.test(values.get(key))) throw new Error("Unsupported database identifier");
  values.set("COMPOSE_PROJECT_NAME", "lhv_recovery_" + randomBytes(12).toString("hex"));
  values.set("JWT_SECRET", randomBytes(48).toString("hex"));
  values.set("COOKIE_SECURE", "false");
  values.set("RECOVERY_PORT", String(port));
  return [...values].map(([key, value]) => key + "=" + value).join("\n") + "\n";
}
export async function prepareRecovery(backup, destination, port = 3300) {
  const source = await realpath(backup);
  const target = resolve(await realpath(dirname(resolve(destination))), basename(resolve(destination)));
  if (target === source || target.startsWith(source + "/")) throw new Error("Recovery directory must be outside backup");
  await verify(source);
  const env = recoveryConfig(await readFile(resolve(source, "install.env"), "utf8"), port);
  const compose = await readFile(new URL("../compose.recovery.yml", import.meta.url));
  await mkdir(target, { mode: 0o700 });
  await writeFile(resolve(target, ".env"), env, { flag: "wx", mode: 0o600 });
  await writeFile(resolve(target, "compose.recovery.yml"), compose, { flag: "wx", mode: 0o600 });
  return target;
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    if (![4,5].includes(process.argv.length)) throw new Error("Usage: node scripts/prepare-recovery.mjs BACKUP NEW_DIRECTORY [PORT]");
    console.log("Recovery configuration prepared: " + await prepareRecovery(process.argv[2], process.argv[3], Number(process.argv[4] ?? 3300)));
  } catch (error) { console.error(error.message); process.exitCode = 1; }
}
