import postgres from "postgres";

const globalForSql = globalThis as unknown as { sql?: postgres.Sql; schemaReady?: Promise<void> | null };

// Tuned for Vercel serverless + Supabase transaction pooler (port 6543):
// - `prepare: false`: transaction-mode poolers don't support named prepared statements.
// - `max: 1`: one connection per function instance; the pooler does the pooling.
// - `idle_timeout`: release idle connections so frozen instances don't hold pooler slots.
export const sql =
  globalForSql.sql ??
  postgres(process.env.DATABASE_URL ?? "", { prepare: false, max: 1, idle_timeout: 20, connect_timeout: 10, onnotice: () => {} });

if (process.env.NODE_ENV !== "production") globalForSql.sql = sql;

// What newer code needs from db/schema.sql. Each change runs only when it's missing, so a cold start that finds the
// schema current takes no table locks.
const UPGRADES = `
do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'tasks' and column_name = 'position') then
    alter table tasks add column if not exists "position" double precision;
  end if;
  if to_regclass('users') is null then
    create table if not exists users (
      id           text primary key,
      email        text not null default '',
      name         text not null default '',
      image        text,
      created_at   timestamptz not null default now(),
      last_seen_at timestamptz not null default now()
    );
    alter table users enable row level security;
  end if;
  if to_regclass('ai_usage') is null then
    create table if not exists ai_usage (
      user_id  text not null,
      day      date not null,
      requests integer not null default 0,
      chars    integer not null default 0,
      primary key (user_id, day)
    );
    alter table ai_usage enable row level security;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'ai_usage' and column_name = 'input_tokens') then
    alter table ai_usage add column if not exists input_tokens bigint not null default 0;
    alter table ai_usage add column if not exists output_tokens bigint not null default 0;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'users' and column_name = 'ai_daily_tokens') then
    alter table users add column if not exists ai_daily_tokens integer;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'users' and column_name = 'chosen_name') then
    alter table users add column if not exists chosen_name text;
  end if;
  if to_regclass('ai_summaries') is null then
    create table if not exists ai_summaries (
      id         uuid primary key,
      user_id    text not null,
      period     text not null check (period in ('day', 'week', 'month', 'year')),
      start_date date not null,
      end_date   date not null,
      label      text not null default '',
      done_count integer not null default 0,
      summary    jsonb,
      tokens     integer not null default 0,
      created_at timestamptz not null default now(),
      deleted_at timestamptz
    );
    create index if not exists ai_summaries_user_idx on ai_summaries (user_id, created_at desc);
    alter table ai_summaries enable row level security;
  end if;
  if to_regclass('revocations') is null then
    create table if not exists revocations (
      user_id text primary key,
      before  timestamptz not null
    );
    alter table revocations enable row level security;
  end if;
  -- One-off jobs on the data, each done once, by whichever server gets here first: its key is kept in \`maintenance\`.
  if to_regclass('maintenance') is null then
    create table if not exists maintenance (
      key     text primary key,
      done_at timestamptz not null default now()
    );
    alter table maintenance enable row level security;
  end if;
  -- Goals, the steps the AI suggests for them, and the link from a task to its goal.
  if to_regclass('goals') is null then
    create table if not exists goals (
      id           uuid primary key,
      user_id      text not null,
      title        text not null check (char_length(title) between 1 and 140),
      description  text not null default '' check (char_length(description) <= 500),
      due          date,
      due_kind     text check (due_kind in ('day', 'month', 'year')),
      ai           boolean not null default false,
      planned_week date,
      reached_at   timestamptz,
      created_at   timestamptz not null default now(),
      updated_at   timestamptz not null default now()
    );
    create index if not exists goals_user_idx on goals (user_id, created_at);
    alter table goals enable row level security;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'tasks' and column_name = 'goal_id') then
    alter table tasks add column if not exists goal_id uuid;
    create index if not exists tasks_goal_idx on tasks (user_id, goal_id) where goal_id is not null;
  end if;
  if to_regclass('goal_steps') is null then
    create table if not exists goal_steps (
      id         uuid primary key,
      user_id    text not null,
      goal_id    uuid not null,
      title      text not null check (char_length(title) between 1 and 200),
      day        date not null,
      minutes    integer not null default 0,
      state      text not null default 'new' check (state in ('new', 'added', 'dismissed')),
      task_id    uuid,
      created_at timestamptz not null default now()
    );
    create index if not exists goal_steps_user_idx on goal_steps (user_id, day);
    alter table goal_steps enable row level security;
  end if;
  -- How big a task is (0 to 5, XS to XXL) and who said so: the person ('me') or Claude's guess ('ai').
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'tasks' and column_name = 'size') then
    alter table tasks add column if not exists size smallint check (size between 0 and 5);
    alter table tasks add column if not exists size_by text check (size_by in ('ai', 'me'));
  end if;
  -- A big task's parts, and the parts Claude offers for it once (both JSON, on the task itself).
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'tasks' and column_name = 'split') then
    alter table tasks add column if not exists parts jsonb;
    alter table tasks add column if not exists split jsonb;
  end if;
  -- Size guesses have their own count for the day, apart from the allowance.
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'ai_usage' and column_name = 'sized') then
    alter table ai_usage add column if not exists sized integer not null default 0;
    alter table ai_usage add column if not exists sized_tokens bigint not null default 0;
  end if;
  -- The obstacles Claude sees on the way to a goal (the Roadmap), what each goal's last look was for (its words and
  -- date, as a fingerprint) and when, and what the looks cost on the day: apart from the allowance, like size guesses.
  if to_regclass('goal_obstacles') is null then
    create table if not exists goal_obstacles (
      id         uuid primary key,
      user_id    text not null,
      goal_id    uuid not null,
      day        date not null,
      title      text not null check (char_length(title) between 1 and 120),
      why        text not null default '' check (char_length(why) <= 300),
      step       text not null default '' check (char_length(step) <= 200),
      created_at timestamptz not null default now()
    );
    create index if not exists goal_obstacles_user_idx on goal_obstacles (user_id, goal_id);
    alter table goal_obstacles enable row level security;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'goals' and column_name = 'looked_for') then
    alter table goals add column if not exists looked_for text;
    alter table goals add column if not exists looked_at timestamptz;
  end if;
  -- An obstacle the person took off their Roadmap ("not an obstacle") stays here, marked: the next look is told, and
  -- doesn't bring it back.
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'goal_obstacles' and column_name = 'removed_at') then
    alter table goal_obstacles add column if not exists removed_at timestamptz;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'ai_usage' and column_name = 'looked') then
    alter table ai_usage add column if not exists looked integer not null default 0;
    alter table ai_usage add column if not exists looked_tokens bigint not null default 0;
  end if;
  -- What Speak sends again with every phrase is counted apart from the allowance, too.
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'ai_usage' and column_name = 'repeated_tokens') then
    alter table ai_usage add column if not exists repeated_tokens bigint not null default 0;
  end if;
  -- The agent: its settings, its mornings and what it made for each task (see db/schema.sql).
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'users' and column_name = 'agent_notes') then
    alter table users add column if not exists agent_auto boolean not null default false;
    alter table users add column if not exists agent_notes text not null default '' check (char_length(agent_notes) <= 300);
  end if;
  if to_regclass('agent_runs') is null then
    create table if not exists agent_runs (
      user_id    text not null,
      day        date not null,
      started_at timestamptz not null default now(),
      working_at timestamptz,
      ended_at   timestamptz,
      seen       integer not null default 0,
      started    integer not null default 0,
      tokens     integer not null default 0,
      primary key (user_id, day)
    );
    alter table agent_runs enable row level security;
  end if;
  if to_regclass('agent_items') is null then
    create table if not exists agent_items (
      task_id    uuid primary key references tasks (id) on delete cascade,
      user_id    text not null,
      kind       text not null check (kind in ('ask', 'letter', 'parts', 'questions', 'web', 'none')),
      question   text check (char_length(question) <= 300),
      body       jsonb not null default '{}',
      versions   jsonb not null default '[]',
      redo       jsonb not null default '[]',
      answer     text check (char_length(answer) <= 500),
      ticks      jsonb not null default '[]',
      opened_at  timestamptz,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );
    create index if not exists agent_items_user_idx on agent_items (user_id);
    alter table agent_items enable row level security;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'agent_runs' and column_name = 'claim') then
    alter table agent_runs add column if not exists claim uuid;
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = current_schema() and table_name = 'agent_items' and column_name = 'claim') then
    alter table agent_items add column if not exists working_at timestamptz;
    alter table agent_items add column if not exists claim uuid;
  end if;
  -- Apps connected through the connector (OAuth): see db/schema.sql.
  if to_regclass('oauth_refresh') is null then
    create table if not exists oauth_clients (
      id            text primary key,
      name          text not null check (char_length(name) between 1 and 100),
      redirect_uris text[] not null,
      ip_hash       text,
      created_at    timestamptz not null default now()
    );
    alter table oauth_clients enable row level security;
    create table if not exists oauth_grants (
      id         uuid primary key,
      user_id    text not null,
      client_id  text not null references oauth_clients (id) on delete cascade,
      scope      text not null,
      resource   text not null,
      created_at timestamptz not null default now(),
      used_at    timestamptz,
      revoked_at timestamptz
    );
    create index if not exists oauth_grants_user_idx on oauth_grants (user_id);
    alter table oauth_grants enable row level security;
    create table if not exists oauth_codes (
      hash         text primary key,
      client_id    text not null references oauth_clients (id) on delete cascade,
      user_id      text not null,
      redirect_uri text not null,
      challenge    text not null,
      scope        text not null,
      resource     text not null,
      expires_at   timestamptz not null,
      used_at      timestamptz,
      grant_id     uuid,
      ticket       text not null unique
    );
    alter table oauth_codes enable row level security;
    create table if not exists oauth_refresh (
      hash        text primary key,
      grant_id    uuid not null references oauth_grants (id) on delete cascade,
      expires_at  timestamptz not null,
      replaced_at timestamptz
    );
    create index if not exists oauth_refresh_grant_idx on oauth_refresh (grant_id);
    alter table oauth_refresh enable row level security;
  end if;
  -- Nov 14, 2026, with the allowance going up to 15,000: everyone's tokens for the day start again from zero.
  if not exists (select 1 from maintenance where key = 'ai-usage-reset-2026-11-14') then
    insert into maintenance (key) values ('ai-usage-reset-2026-11-14') on conflict (key) do nothing;
    if found then
      delete from ai_usage where day = current_date;
    end if;
  end if;
end $$;
`;

/** Brings the database up to what the code expects, once per server instance; a failure is retried on the next call. */
export function ensureSchema(): Promise<void> {
  globalForSql.schemaReady ??= sql.unsafe(UPGRADES).then(
    () => undefined,
    (e) => {
      globalForSql.schemaReady = null;
      console.error("Schema upgrade failed", e);
    },
  );
  return globalForSql.schemaReady;
}
