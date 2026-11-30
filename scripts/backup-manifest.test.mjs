import test from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, writeFile, rm, unlink, symlink } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { seal, verify } from "./backup-manifest.mjs";
test("rejects incomplete, changed and symlinked backup files", async () => {
  const dir = await mkdtemp(join(tmpdir(), "lhv-manifest-"));
  try {
    await assert.rejects(verify(dir));
    await assert.rejects(seal(dir));
    for (const name of ["database.dump", "uploads.tar", "install.env", "compose.release.yml", "images.json"]) await writeFile(join(dir, name), "fixture");
    await seal(dir);
    await verify(dir);
    await assert.rejects(seal(dir));
    await writeFile(join(dir, "database.dump"), "changed");
    await assert.rejects(verify(dir), /Integrity/);
    await unlink(join(dir, "database.dump"));
    await symlink(join(dir, "uploads.tar"), join(dir, "database.dump"));
    await assert.rejects(verify(dir), /Invalid backup file/);
  } finally { await rm(dir, { recursive: true, force: true }); }
});
