import test from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, readFile, stat, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { configuration, prepare } from "./prepare-install.mjs";
const app = "ghcr.io/mrrowey/family-rewards@sha256:" + "a".repeat(64);
const migration = "ghcr.io/mrrowey/family-rewards-migrate@sha256:" + "b".repeat(64);
test("rejects tags and wrong repositories", () => {
  assert.throws(() => configuration("latest", migration));
  assert.throws(() => configuration(app, app));
  assert.throws(() => configuration(app + "\nX=1", migration));
});
test("generates unique credentials and preserves digests", () => {
  const first = configuration(app, migration);
  assert.notEqual(first, configuration(app, migration));
  assert.match(first, /POSTGRES_PASSWORD=[a-f0-9]{64}\n/);
  assert.match(first, /JWT_SECRET=[a-f0-9]{96}\n/);
  assert.ok(first.includes("APP_IMAGE=" + app));
});
test("prepares private files and refuses existing directory", async () => {
  const root = await mkdtemp(join(tmpdir(), "lhv-install-"));
  try {
    const dest = join(root, "new");
    await prepare(dest, app, migration);
    const env = await readFile(join(dest, ".env"), "utf8");
    assert.equal((await stat(join(dest, ".env"))).mode & 0o777, 0o600);
    await assert.rejects(prepare(dest, app, migration));
    assert.equal(await readFile(join(dest, ".env"), "utf8"), env);
  } finally { await rm(root, { recursive: true, force: true }); }
});
