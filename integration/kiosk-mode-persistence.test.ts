import { randomUUID } from "node:crypto";
import { afterAll, expect, it, vi } from "vitest";
import { GET as readChildren } from "@/app/api/children/route";
import { PATCH as saveMode } from "@/app/api/parent/children/kiosk-mode/route";
import { resolveKioskMode, type KioskPreference } from "@/lib/kiosk-age-mode";
import { signKioskChildSession } from "@/lib/kiosk-session";
import { prisma } from "@/lib/prisma";

const session = vi.hoisted(() => ({ token: undefined as string | undefined }));
vi.mock("next/headers", () => ({
 cookies: async () => ({ get: (name: string) => name === "kiosk_child_session" && session.token ? { value: session.token } : undefined }),
}));
const ids: string[] = [];
async function createChild(age: number) {
 const dob = new Date();
 dob.setFullYear(dob.getFullYear() - age);
 dob.setMonth(dob.getMonth() - 1);
 const child = await prisma.child.create({ data: { name: "Mode test " + randomUUID(), dob } });
 ids.push(child.id);
 return child;
}
async function profile(id: string) {
 session.token = await signKioskChildSession(id);
 const response = await readChildren();
 expect(response.status).toBe(200);
 const children = await response.json() as {id:string; ageYears:number; kioskMode:KioskPreference}[];
 const selected = children.find(child => child.id === id);
 expect(selected).toBeDefined();
 return selected!;
}
async function change(id: string, kioskMode: KioskPreference) {
 const response = await saveMode(new Request("http://localhost/api/parent/children/kiosk-mode", {
 method:"PATCH", headers:{"Content-Type":"application/json"}, body:JSON.stringify({childId:id,kioskMode}),
 }));
 expect(response.status).toBe(200);
 expect(await response.json()).toEqual({success:true,kioskMode});
}
afterAll(async () => {
 for (const id of ids) {
 await prisma.auditLog.deleteMany({where:{action:"UPDATED_KIOSK_MODE",details:{contains:id}}});
 }
 await prisma.child.deleteMany({where:{id:{in:ids}}});
 await prisma.$disconnect();
});
it("persists overrides in PostgreSQL, returns them on fresh profile reads, isolates children and restores Auto", async () => {
 const junior = await createChild(6);
 const explorer = await createChild(10);
 const teen = await createChild(14);
 for (const [id,mode] of [[junior.id,"JUNIOR"],[explorer.id,"EXPLORER"],[teen.id,"TEEN"]] as const) {
 const p = await profile(id);
 expect(p.kioskMode).toBe("AUTO");
 expect(resolveKioskMode(p.ageYears,p.kioskMode)).toBe(mode);
 }
 for (const mode of ["TEEN","EXPLORER","JUNIOR","AUTO"] as const) {
 await change(junior.id,mode);
 expect((await prisma.child.findUniqueOrThrow({where:{id:junior.id}})).kioskMode).toBe(mode);
 await prisma.$disconnect();
 const other = await profile(explorer.id);
 expect(other.kioskMode).toBe("AUTO");
 expect(resolveKioskMode(other.ageYears,other.kioskMode)).toBe("EXPLORER");
 const p = await profile(junior.id);
 expect(p.kioskMode).toBe(mode);
 expect(resolveKioskMode(p.ageYears,p.kioskMode)).toBe(mode === "AUTO" ? "JUNIOR" : mode);
 }
 expect((await profile(teen.id)).kioskMode).toBe("AUTO");
 expect(await prisma.auditLog.count({where:{action:"UPDATED_KIOSK_MODE",details:{contains:junior.id}}})).toBe(4);
});
