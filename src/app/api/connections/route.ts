import { NextResponse } from "next/server";
import { currentUserId, unauthorized } from "@/lib/api";
import { connectionsOf } from "@/lib/oauth";

/** The apps the person has connected to Hyperanchor (Claude, through the connector), for Settings: `{ connections }`. */
export async function GET() {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  return NextResponse.json({ connections: await connectionsOf(userId) });
}
