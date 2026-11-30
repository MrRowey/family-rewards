import { randomBytes } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

export function validateImages(app, migration) {
  if (!/^ghcr\.io\/mrrowey\/family-rewards@sha256:[a-f0-9]{64}$/.test(app) ||
      !/^ghcr\.io\/mrrowey\/family-rewards-migrate@sha256:[a-f0-9]{64}$/.test(migration)) {
    throw new Error("Provide both verified release image digest references.");
  }
}
export function configuration(app, migration) {
  validateImages(app, migration);
  return [
    "COMPOSE_PROJECT_NAME=little_heroes_village",
    "POSTGRES_PASSWORD=" + randomBytes(32).toString("hex"),
    "JWT_SECRET=" + randomBytes(48).toString("hex"),
    "APP_IMAGE=" + app,
    "MIGRATION_IMAGE=" + migration,
    "COOKIE_SECURE=false",
    ""
  ].join("\n");
}
export async function prepare(directory, app, migration) {
  if (!directory) throw new Error("Specify a new installation directory.");
  const env = configuration(app, migration);
  const compose = await readFile(new URL("../compose.release.yml", import.meta.url));
  const destination = resolve(directory);
  await mkdir(destination, { mode: 0o700 });
  await writeFile(resolve(destination, ".env"), env, { flag: "wx", mode: 0o600 });
  await writeFile(resolve(destination, "compose.release.yml"), compose, { flag: "wx", mode: 0o600 });
  return destination;
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    if (process.platform !== "linux" || !["x64", "arm64"].includes(process.arch)) throw new Error("64-bit Linux required.");
    if (process.argv.length !== 5) throw new Error("Usage: node scripts/prepare-install.mjs NEW_DIRECTORY APP_IMAGE MIGRATION_IMAGE");
    const directory = await prepare(...process.argv.slice(2));
    console.log("Configuration prepared in " + directory + ". Follow installation documentation before starting Docker.");
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
