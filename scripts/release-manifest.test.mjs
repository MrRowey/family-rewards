import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { validateManifest } from "./release-manifest.mjs";
const manifest={version:"26.12.0",revision:"a".repeat(40),app:"ghcr.io/mrrowey/family-rewards@sha256:"+"b".repeat(64),migration:"ghcr.io/mrrowey/family-rewards-migrate@sha256:"+"c".repeat(64)};
const hash=s=>createHash("sha256").update(s).digest("hex");
test("approved pinned pair",()=>{const raw=JSON.stringify(manifest);assert.deepEqual(validateManifest(raw,hash(raw)),manifest)});
test("tampered manifest rejected",()=>{const raw=JSON.stringify(manifest);assert.throws(()=>validateManifest(raw+" ",hash(raw)))});
for(const patch of [{version:"latest"},{revision:"main"},{app:"ghcr.io/mrrowey/family-rewards:latest"},{migration:manifest.app},{extra:true}]){
 test("reject "+JSON.stringify(patch),()=>{const raw=JSON.stringify({...manifest,...patch});assert.throws(()=>validateManifest(raw,hash(raw)))});
}
