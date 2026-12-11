import { NextResponse } from "next/server";
import { prisma } from "@/lib/prisma";
import { hash } from "bcryptjs";
import { signParentToken, getParentCookieOptions } from "@/lib/auth";
import { onboardingSchema } from "@/lib/validation/onboarding";

export async function POST(req: Request) {
  if (req.headers.has("x-lhv-native-lan")) {
    return NextResponse.json({ error: "Complete family setup on the Windows host." }, { status: 403 });
  }
  if (process.env.LHV_NATIVE_SETUP_LOCAL_ONLY === "1") {
    const host = req.headers.get("host");
    const origin = req.headers.get("origin");
    const port = process.env.PORT;
    if ((host !== `127.0.0.1:${port}` && host !== `localhost:${port}`) ||
        (origin !== null && origin !== `http://${host}`)) {
      return NextResponse.json({ error: "Complete family setup on the Windows host." }, { status: 403 });
    }
  }
  try {
    const existing = await prisma.familyConfig.findFirst();
    if (existing?.isConfigured || existing?.parentPin) {
      return NextResponse.json({ error: "System is already configured. Sign in from the Family Hub." }, { status: 403 });
    }
    const parsed = onboardingSchema.safeParse(await req.json().catch(() => null));
    if (!parsed.success) return NextResponse.json({ error: "Check your acknowledgement, PIN, children, chores and rewards." }, { status: 400 });
    const { pin, children, chores, rewards } = parsed.data;
    const hashedPin = await hash(pin, 10);
    const token = await signParentToken(hashedPin);
    return await prisma.$transaction(async tx => {
      await tx.$queryRaw`SELECT pg_advisory_xact_lock(7261201)::text`;
      const current = await tx.familyConfig.findFirst();
      if (current?.isConfigured || current?.parentPin) return NextResponse.json({ error: "Setup already completed" }, { status: 409 });
      const data = { parentPin: hashedPin, parentPinLength: pin.length, isConfigured: true };
      if (current) {
        const result = await tx.familyConfig.updateMany({ where: { id: current.id, isConfigured: false, parentPin: null }, data });
        if (result.count !== 1) return NextResponse.json({ error: "Setup already completed" }, { status: 409 });
      } else {
        await tx.familyConfig.create({ data });
      }
      await tx.child.createMany({ data: children.map(child => ({ name: child.name, dob: new Date(child.dob + "T00:00:00Z") })) });
      for (const { subSteps, ...task } of chores) {
        await tx.task.create({ data: { ...task, subSteps: { create: subSteps.map((title, order) => ({ title, order })) } } });
      }
      await tx.reward.createMany({ data: rewards.map(reward => ({ ...reward, currentStock: reward.monthlyStock })) });
      const response = NextResponse.json({ success: true });
      response.cookies.set("parent_session", token, getParentCookieOptions());
      return response;
    }, { timeout: 15000 });
  } catch {
    return NextResponse.json({ error: "Failed to save setup. No partial configuration was saved." }, { status: 500 });
  }
}
