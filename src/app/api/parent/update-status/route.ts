import { NextResponse } from "next/server";
import { cookies } from "next/headers";
import { verifyParentToken } from "@/lib/auth";

export async function GET() {
  try {
    await verifyParentToken((await cookies()).get("parent_session")?.value ?? "");
  } catch {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }
  const version = process.env.LHV_RELEASE_VERSION;
  return NextResponse.json({
    version: version && /^\d{2}\.\d{1,2}\.\d+(?:-rc\.\d+)?$/.test(version) ? version : null,
    mode: "host-managed",
  }, { headers: { "Cache-Control": "no-store" } });
}
