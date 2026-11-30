import test from "node:test";
import assert from "node:assert/strict";
import { recoveryConfig, prepareRecovery } from "./prepare-recovery.mjs";
import { configuration } from "./prepare-install.mjs";
import { seal } from "./backup-manifest.mjs";
import { mkdtemp, mkdir, writeFile, readFile, rm } from "node:fs/promises";
import { join } from "node:path";
import { tmpdir } from "node:os";
const env = configuration("ghcr.io/mrrowey/family-rewards@sha256:" + "a".repeat(64), "ghcr.io/mrrowey/family-rewards-migrate@sha256:" + "b".repeat(64));
test("isolates project and sessions, rejects unsupported configuration", () => {
  const a = recoveryConfig(env), b = recoveryConfig(env);
  assert.match(a, /COMPOSE_PROJECT_NAME=lhv_recovery_[a-f0-9]{24}/);
  assert.notEqual(a,b);
  assert.ok(!a.includes(env.match(/JWT_SECRET=.*/)[0]));
  assert.throws(() => recoveryConfig(env,3000));
  assert.throws(() => recoveryConfig(env + "COMPOSE_FILE=other.yml\n"));
});
test("requires sealed backup and new destination", async () => {
  const root = await mkdtemp(join(tmpdir(),"lhv-recovery-"));
  try {
    const backup = join(root,"backup"), dest = join(root,"recovery");
    await mkdir(backup);
    await assert.rejects(prepareRecovery(backup,dest));
    for (const name of ["database.dump","uploads.tar","compose.release.yml","images.json"]) await writeFile(join(backup,name),"fixture");
    await writeFile(join(backup,"install.env"),env);
    await seal(backup);
    await prepareRecovery(backup,dest);
    await assert.rejects(prepareRecovery(backup,dest));
    await assert.rejects(prepareRecovery(backup,join(backup,"nested")));
    const compose = await readFile(join(dest,"compose.recovery.yml"),"utf8");
    assert.ok(!compose.includes("container_name:"));
    assert.match(compose,/127\.0\.0\.1:/);
    assert.ok(!compose.includes("external:"));
  } finally { await rm(root,{recursive:true,force:true}); }
});
