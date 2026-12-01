import { z } from "zod";
import { timingSafeEqual } from "node:crypto";

const version = z.string().regex(/^\d{2}\.\d{1,2}\.\d+(?:-rc\.\d+)?$/);
export const hostStatusSchema = z.object({
  installed: version,
  available: z.object({
    version,
    checksum: z.string().regex(/^[a-f0-9]{64}$/),
    notes: z.string().max(8000),
  }).strict().nullable(),
  phase: z.enum(["idle", "backup", "migration", "starting", "healthy", "rollback-running", "rollback-ready", "recovery-required"]),
}).strict();

export function matchesApproval(expected: string, supplied: string) {
  return /^[a-f0-9]{64}$/.test(expected) && /^[a-f0-9]{64}$/.test(supplied)
    && timingSafeEqual(Buffer.from(expected, "hex"), Buffer.from(supplied, "hex"));
}
