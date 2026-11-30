import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
const [inventory, directory] = process.argv.slice(2);
const records = JSON.parse(readFileSync(inventory,"utf8"));
const compose = JSON.parse(execFileSync("docker",["compose","--env-file",".env","-f","compose.recovery.yml","config","--format","json"],{cwd:directory,encoding:"utf8"}));
for (const [service, config] of Object.entries(compose.services)) {
  const expected = records.filter(record => record.Container === "family_rewards_" + ({postgres:"db",app:"app",uploads_permissions:"uploads_permissions"}[service]));
  if (expected.length !== 1) throw new Error("Missing image inventory for " + service);
  const id = execFileSync("docker",["image","inspect","--format","{{.Id}}",config.image],{encoding:"utf8"}).trim();
  const captured = expected[0].ID;
  if (typeof captured !== "string" || !/^sha256:[a-f0-9]{64}$/.test(captured) || captured !== id) throw new Error("Exact image identity unavailable or mismatched: " + service);
}
