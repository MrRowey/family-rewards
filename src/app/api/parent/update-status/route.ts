import { NextResponse } from "next/server";
import { cookies } from "next/headers";
import { verifyParentToken } from "@/lib/auth";
import { readHostStatus, requestHostUpdate } from "@/lib/update-transport";

async function authorized() {
  try {
    await verifyParentToken((await cookies()).get("parent_session")?.value ?? "");
    return true;
  } catch { return false; }
}

export async function GET() {
  if (!await authorized()) return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  return NextResponse.json({ status: await readHostStatus() }, { headers: { "Cache-Control": "no-store" } });
}

export async function POST(request: Request) {
  if (!await authorized()) return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  if (request.headers.get("sec-fetch-site") !== "same-origin" || !request.headers.get("content-type")?.startsWith("application/json")) {
    return NextResponse.json({ error: "Same-origin JSON required" }, { status: 403 });
  }
  try {
    const body = await request.json();
    if (body?.confirm !== true || typeof body.checksum !== "string" || !/^[a-f0-9]{64}$/.test(body.checksum)) {
      return NextResponse.json({ error: "Explicit release approval required" }, { status: 400 });
    }
    if (await requestHostUpdate(body.checksum)) return NextResponse.json({ requested: true }, { status: 202 });
  } catch { /* No filesystem details exposed. */ }
  return NextResponse.json({ error: "Update unavailable or already requested" }, { status: 409 });
}
