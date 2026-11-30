import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
const docker = (...args) => execFileSync("docker", args, {encoding:"utf8"}).trim();
const records = [];
for (const [service, name] of Object.entries({postgres:"family_rewards_db",app:"family_rewards_app",uploads_permissions:""})) {
  const ids = docker("compose","--env-file",".env","-f","compose.release.yml","ps","-a","-q",service).split(/\s+/).filter(Boolean);
  if (ids.length !== 1) throw new Error("Expected one container for " + service);
  const ID = docker("inspect","--format","{{.Image}}",ids[0]);
  if (!/^sha256:[a-f0-9]{64}$/.test(ID)) throw new Error("Invalid full image ID");
  records.push({service,ID});
}
writeFileSync(process.argv[2],JSON.stringify(records,null,2)+"\n",{flag:"wx",mode:0o600});
