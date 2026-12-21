-- The whole schema, idempotent: run it in the Supabase SQL editor or with `npm run db:migrate`.
-- The app also applies the newer statements itself on first use (src/lib/db.ts), so a deploy never waits on this.

create table if not exists tasks (
  id          uuid primary key,
  user_id     text not null,
  date        date not null,
  title       text not null check (char_length(title) between 1 and 500),
  description text not null default '' check (char_length(description) <= 5000),
  done        boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Manual order within a day (drag and drop). Null until a task is moved: it then sorts by creation time.
alter table tasks add column if not exists "position" double precision;

create index if not exists tasks_user_date_idx on tasks (user_id, date);

-- How big a task is: 0 to 5 (XS, S, M, L, XL, XXL), null when nobody has said. And who said so: 'me' (the person picked
-- it) or 'ai' (Claude's guess, from the title). A size the person picked is never replaced by a guess.
alter table tasks add column if not exists size smallint check (size between 0 and 5);
alter table tasks add column if not exists size_by text check (size_by in ('ai', 'me'));

-- A big task in parts: its parts, in order ([{ id, title, size, done }]; null for a task in one piece), and the parts
-- Claude offers for it once ([{ title, size }]), until they are taken or waved away. On the task itself, as JSON, so every
-- client still shows one task. The task is done when its last part is (src/lib/parts.ts).
alter table tasks add column if not exists parts jsonb;
alter table tasks add column if not exists split jsonb;

alter table tasks enable row level security;

-- Everyone who has signed in: Google account ID (as in tasks.user_id), profile, first and latest visit.
create table if not exists users (
  id           text primary key,
  email        text not null default '',
  name         text not null default '',
  image        text,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);

alter table users enable row level security;

-- Once an account's own daily AI allowance. No longer read: the allowance is 15,000 tokens a day for every account
-- (src/lib/allowance.ts). The column stays so older deployments keep working.
alter table users add column if not exists ai_daily_tokens integer;

-- The name the person gave themselves in Settings → Account, shown instead of the one from Google or Apple (which
-- keeps being refreshed in name). Null until they change it.
alter table users add column if not exists chosen_name text;

-- Turning text into tasks (voice): how many requests each person made on a day (UTC), and how much text. The daily
-- allowance is counted here; the words themselves are never stored.
create table if not exists ai_usage (
  user_id  text not null,
  day      date not null,
  requests integer not null default 0,
  chars    integer not null default 0,
  primary key (user_id, day)
);

alter table ai_usage enable row level security;

-- What the sorting cost in tokens (input, cached input included, and output): the account menu's Usage shows the sum.
alter table ai_usage add column if not exists input_tokens bigint not null default 0;
alter table ai_usage add column if not exists output_tokens bigint not null default 0;

-- Size guesses are counted apart from the allowance: how many titles Claude sized that day, and what it cost in tokens.
alter table ai_usage add column if not exists sized integer not null default 0;
alter table ai_usage add column if not exists sized_tokens bigint not null default 0;

-- So are Claude's looks ahead at goals for obstacles (the Roadmap): how many goals it looked at, and the tokens.
alter table ai_usage add column if not exists looked integer not null default 0;
alter table ai_usage add column if not exists looked_tokens bigint not null default 0;

-- And what Speak sends again with every phrase (the same instructions and what was said before): the first phrase of a
-- talk counts against the allowance whole, each later one only with its own words, and the rest of it here.
alter table ai_usage add column if not exists repeated_tokens bigint not null default 0;

-- AI summaries (Analytics): what was written about a period, so it can be read again on any device and kept as history,
-- and how many of the period's tasks were done when it was written: the next one for the same period waits until that
-- many more are done. Deleting one empties it (summary null) but keeps that count, so deleting never gets round the wait.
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

-- Deleting an account ends every session and app token issued until then, on every device: the moment is kept here
-- (one line per person), and sign-ins made before it no longer count.
create table if not exists revocations (
  user_id text primary key,
  before  timestamptz not null
);

alter table revocations enable row level security;

-- One-off jobs on the data (a reset of the day's AI tokens, …): each is done once, and its key is kept here.
create table if not exists maintenance (
  key     text primary key,
  done_at timestamptz not null default now()
);

alter table maintenance enable row level security;

-- Goals: what a person wants to reach. A deadline is soft or absent: `due` with `due_kind` 'month' reads "around
-- March", 'year' "sometime in 2027", 'day' the day itself. `ai` asks for a few small steps each week (goal_steps);
-- `planned_week` is the week they were last written for, so a week is planned once. A reached goal keeps its history.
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

-- A task can be a step towards a goal: done, it counts in the goal's week. No foreign key: a task written offline may
-- reach the server before its goal does, and deleting a goal only lets its tasks go (the API clears the link).
alter table tasks add column if not exists goal_id uuid;

create index if not exists tasks_goal_idx on tasks (user_id, goal_id) where goal_id is not null;

-- The steps the AI suggested for a goal, each for a day of the week it was asked in: shown in Tasks until the person
-- adds one (it becomes a task, kept in task_id) or waves it away. Old ones are cleared when a new week is planned.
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

-- The obstacles Claude sees on the way to a goal, each on the day it is likely to start: what it is, why it comes then,
-- and one thing to do about it (the Roadmap shows them on the line). A goal is looked at again when its words or date
-- change (`looked_for` is a fingerprint of them), and once a month while it is open (`looked_at`); a new look replaces
-- the goal's obstacles.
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

alter table goals add column if not exists looked_for text;
alter table goals add column if not exists looked_at timestamptz;

-- The agent (the Agent page): whether it goes through the day every morning, on from the first time the person asks it
-- to, and what it should know about them (up to 300 characters, read with every task).
alter table users add column if not exists agent_auto boolean not null default false;
alter table users add column if not exists agent_notes text not null default '' check (char_length(agent_notes) <= 300);

-- The agent's mornings, one a day per person: when it began and finished (`ended_at` is null until then), how many of
-- the day's tasks it went through and started, and what that cost in tokens. `working_at` is set while a request is
-- going through the tasks (`claim` says which one), and again with each task it keeps; a morning that stopped half way
-- (no `ended_at`, nobody working) can be run again, and goes on with the tasks still left.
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

alter table agent_runs add column if not exists claim uuid;

-- What the agent made for a task, one per task, gone with the task: a question for the person ('ask', with their answer
-- once they give it), a letter, parts, things to ask on a call, a prompt for Claude when the task needs the web, or
-- nothing it can do ('none'). The result itself is JSON (`body`): { text } for a letter or the web, { parts: [{ title,
-- size }] } for parts, { items } for a call. `versions` and `redo` keep earlier results for Undo and Redo after a change;
-- `ticks` are the call's questions already asked (by their words); `opened_at` when the web prompt went to Claude.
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

-- One request about an item at a time (an answer, a change, a task given to the agent): `working_at` is set while one
-- calls Claude for it, and `claim` says which; what it made is kept only while the item is still its own.
alter table agent_items add column if not exists working_at timestamptz;
alter table agent_items add column if not exists claim uuid;

-- Apps a person connects to Hyperanchor through the connector (/mcp), such as Claude. OAuth 2.1: an app registers
-- itself (dynamic client registration) with a name and the addresses it may send the person back to; the person signs
-- in and says yes on /oauth/authorize; the app trades the one-time code for an access token (a signed hour-long JWT,
-- never stored) and a refresh token (stored as a hash only).
-- ip_hash: an HMAC of the address that registered it, only to limit registrations from one address.
create table if not exists oauth_clients (
  id            text primary key,
  name          text not null check (char_length(name) between 1 and 100),
  redirect_uris text[] not null,
  ip_hash       text,
  created_at    timestamptz not null default now()
);

alter table oauth_clients enable row level security;

-- A person's yes to an app: it lasts while the app keeps using it, until the person disconnects the app in Settings
-- (revoked_at) or deletes their account.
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

-- The one-time code an app trades for its tokens: a hash of it, good for ten minutes, bound to the PKCE challenge.
-- ticket: the consent page it came from, so one yes gives one code.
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

-- Refresh tokens, as hashes. Each works once: using it gives a new one and marks the old one replaced, so a copy used
-- again later (a stolen one) ends the whole connection.
create table if not exists oauth_refresh (
  hash        text primary key,
  grant_id    uuid not null references oauth_grants (id) on delete cascade,
  expires_at  timestamptz not null,
  replaced_at timestamptz
);

create index if not exists oauth_refresh_grant_idx on oauth_refresh (grant_id);

alter table oauth_refresh enable row level security;
