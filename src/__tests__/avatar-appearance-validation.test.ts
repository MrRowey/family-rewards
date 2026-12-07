import { describe, expect, it, vi } from "vitest";
vi.mock("@/lib/prisma", () => ({ prisma: {} }));
import { avatarAppearance } from "@/lib/domain/avatar-appearance";
import { avatarSavePayload } from "@/lib/avatar-save-payload";
import { z } from "zod";
import { avatarOptions } from "@/lib/avatar-catalog";

describe("theme-specific avatar configuration", () => {
  it("accepts the catalog defaults for each supported theme", () => {
    for (const theme of ["sprouts", "bottts", "botttsNeutral", "critters", "voxelBot", "constellation", "planets", "adventurer", "funEmoji"]) {
      const options = Object.fromEntries(Object.entries(avatarOptions(theme)).filter(([key, spec]) => key.endsWith("Variant") && spec.type === "enum" && spec.values?.length).map(([key, spec]) => [key, [spec.values![0]]]));
      expect(avatarAppearance.safeParse({ theme, config: { options } }).success).toBe(true);
    }
  });
  it("rejects unknown options, invalid variants and malformed colors", () => {
    for (const options of [{ inventedOption: true }, { eyesVariant: ["invented"] }, { backgroundColor: ["not-a-color"] }, { backgroundColor: true }]) {
      expect(avatarAppearance.safeParse({ theme: "bottts", config: { options } }).success).toBe(false);
    }
  });
  it("retains legacy avatar configuration support", () => {
    expect(avatarAppearance.safeParse({ theme: "bottts", config: { baseColor: ["abcdef"], top: ["antenna"], eyes: ["round"] } }).success).toBe(true);
  });
});

describe("workshop save request contract (#82)", () => {
  it("sends an owned non-default variant without an extra childId on PATCH", () => {
    const theme = "bottts";
    const entry = Object.entries(avatarOptions(theme)).find(([key, spec]) => key.endsWith("Variant") && spec.type === "enum" && (spec.values?.length ?? 0) > 1)!;
    const config = { options: { [entry[0]]: [entry[1].values![1]] } };
    const payload = avatarSavePayload(false, "child-1", theme, config);
    expect(avatarAppearance.parse(JSON.parse(JSON.stringify(payload)))).toEqual({ theme, config });
    expect(avatarAppearance.safeParse({ ...payload, childId: "child-1" }).success).toBe(false);
  });
  it("includes the child identifier for first-time POST only", () => {
    const childId = "123e4567-e89b-42d3-a456-426614174000";
    const payload = avatarSavePayload(true, childId, "bottts", { options: {} });
    expect(avatarAppearance.safeExtend({ childId: z.uuid() }).parse(payload)).toEqual({ childId, theme: "bottts", config: { options: {} } });
  });
});
