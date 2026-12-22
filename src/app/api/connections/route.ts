import { NextResponse } from "next/server";
import { currentUserId, unauthorized } from "@/lib/api";
import { connectionsOf } from "@/lib/oauth";

/**
 * The apps the person has connected to Hyperanchor through its connector, for Settings: `{ connections }`, each with
 * `claude` true when it is Claude itself (and not Claude Code, say).
 */
export async function GET() {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  return NextResponse.json({ connections: await connectionsOf(userId) });
}
