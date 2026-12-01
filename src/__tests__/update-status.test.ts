import { describe, expect, it } from "vitest";
import { hostStatusSchema, matchesApproval } from "@/lib/update-status";

describe("host update status", () => {
  const status = { installed: "26.12.0", available: { version: "27.1.0", checksum: "a".repeat(64), notes: "Fixes" }, phase: "idle" };
  it("accepts bounded status", () => expect(hostStatusSchema.safeParse(status).success).toBe(true));
  it("rejects arbitrary commands", () => expect(hostStatusSchema.safeParse({ ...status, command: "docker" }).success).toBe(false));
  it("rejects invalid digests", () => expect(hostStatusSchema.safeParse({ ...status, available: { ...status.available, checksum: "latest" } }).success).toBe(false));
  it("binds approval to exact digest", () => {
    expect(matchesApproval("a".repeat(64), "a".repeat(64))).toBe(true);
    expect(matchesApproval("a".repeat(64), "b".repeat(64))).toBe(false);
    expect(matchesApproval("a", "a")).toBe(false);
  });
});
