import { NextResponse, type NextRequest } from "next/server";
import { currentUserId, notFound, unauthorized } from "@/lib/api";
import { disconnect } from "@/lib/oauth";
import { isUuid } from "@/lib/validate";

type Ctx = { params: Promise<{ id: string }> };

/** Disconnects an app: what it was given stops working at once. */
export async function DELETE(_req: NextRequest, { params }: Ctx) {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const { id } = await params;
  if (!isUuid(id) || !(await disconnect(userId, id))) return notFound();
  return new NextResponse(null, { status: 204 });
}
