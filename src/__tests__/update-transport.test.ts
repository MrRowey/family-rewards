import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { mkdtemp, mkdir, writeFile, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { readHostStatus, requestHostUpdate } from "@/lib/update-transport";

describe("update transport", () => {
  let root: string;
  const checksum = "a".repeat(64);
  beforeEach(async () => {
    root = await mkdtemp(join(tmpdir(), "lhv-update-"));
    await mkdir(join(root, "status"));
    await mkdir(join(root, "requests"));
    vi.stubEnv("LHV_UPDATE_STATUS_DIR", join(root, "status"));
    vi.stubEnv("LHV_UPDATE_REQUEST_DIR", join(root, "requests"));
    await writeFile(join(root, "status/status.json"), JSON.stringify({ installed: "26.12.0", available: { version: "27.1.0", checksum, notes: "Test" }, phase: "idle" }));
  });
  afterEach(async () => { vi.unstubAllEnvs(); await rm(root, { recursive: true, force: true }); });
  it("reads validated host status", async () => expect((await readHostStatus())?.installed).toBe("26.12.0"));
  it("rejects stale approval", async () => expect(await requestHostUpdate("b".repeat(64))).toBe(false));
  it("permits only one concurrent approval", async () => {
    const results = await Promise.allSettled([requestHostUpdate(checksum), requestHostUpdate(checksum)]);
    expect(results.filter(r => r.status === "fulfilled" && r.value === true)).toHaveLength(1);
    expect(JSON.parse(await readFile(join(root, "requests/approval.json"), "utf8")).checksum).toBe(checksum);
  });
  it("fails closed on malformed status", async () => {
    await writeFile(join(root, "status/status.json"), "{}");
    expect(await readHostStatus()).toBeNull();
    expect(await requestHostUpdate(checksum)).toBe(false);
  });
});
