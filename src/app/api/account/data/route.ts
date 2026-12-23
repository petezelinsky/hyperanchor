import { NextResponse } from "next/server";
import { currentUserId, unauthorized } from "@/lib/api";
import { sql } from "@/lib/db";

/**
 * Erases everything the person put in, and keeps the account: every task, goal, suggested step, obstacle and summary of
 * the signed-in user → `{ tasks, goals }`, how many went. Their profile and settings (what the agent remembers among
 * them), sessions, connected apps and today's AI usage stay (erasing doesn't bring the allowance back).
 */
export async function DELETE() {
  const userId = await currentUserId();
  if (!userId) return unauthorized();
  const erased = await sql.begin(async (tx) => {
    const tasks = await tx`delete from tasks where user_id = ${userId}`;
    await tx`delete from goal_steps where user_id = ${userId}`;
    await tx`delete from goal_obstacles where user_id = ${userId}`;
    const goals = await tx`delete from goals where user_id = ${userId}`;
    await tx`delete from ai_summaries where user_id = ${userId}`;
    // What the first agent kept, where there still is any (its letters and lists go with the tasks: db/schema.sql).
    const [first] = await tx`select to_regclass('agent_runs') is not null as there`;
    if (first.there) await tx`delete from agent_runs where user_id = ${userId}`;
    return { tasks: tasks.count, goals: goals.count };
  });
  return NextResponse.json(erased);
}
